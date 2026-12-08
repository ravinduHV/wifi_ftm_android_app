import 'anchor.dart';

/// Mirrors Android RangingResult.STATUS_SUCCESS (0).
const int kRangingStatusSuccess = 0;

/// One ranging result received from Android WifiRttManager.
class RangingMeasurement {
  final String bssid;
  final int status;
  final int? distanceMm;
  final int? distanceStdDevMm;
  final int? rssi;
  final int numAttempted;
  final int numSuccessful;
  final int rangingTimestampMillis;
  final DateTime receivedAt;

  const RangingMeasurement({
    required this.bssid,
    required this.status,
    required this.distanceMm,
    required this.distanceStdDevMm,
    required this.rssi,
    required this.numAttempted,
    required this.numSuccessful,
    required this.rangingTimestampMillis,
    required this.receivedAt,
  });

  bool get isSuccess =>
      status == kRangingStatusSuccess &&
      distanceMm != null &&
      distanceStdDevMm != null;

  double? get distanceMeters =>
      distanceMm != null ? distanceMm! / 1000.0 : null;

  double? get stdDevMeters =>
      distanceStdDevMm != null ? distanceStdDevMm! / 1000.0 : null;

  factory RangingMeasurement.fromMap(Map<Object?, Object?> map) {
    final wallMs = (map['wallTimestampMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    return RangingMeasurement(
      bssid: Anchor.normalizeBssid(map['bssid'] as String? ?? ''),
      status: (map['status'] as num?)?.toInt() ?? -1,
      distanceMm: (map['distanceMm'] as num?)?.toInt(),
      distanceStdDevMm: (map['distanceStdDevMm'] as num?)?.toInt(),
      rssi: (map['rssi'] as num?)?.toInt(),
      numAttempted: (map['numAttemptedMeasurements'] as num?)?.toInt() ?? 0,
      numSuccessful: (map['numSuccessfulMeasurements'] as num?)?.toInt() ?? 0,
      rangingTimestampMillis:
          (map['rangingTimestampMillis'] as num?)?.toInt() ?? 0,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(wallMs),
    );
  }
}

/// Discovered 802.11mc responder from WifiManager scan.
class ScannedResponder {
  final String bssid;
  final String ssid;
  final int rssi;
  final int frequency;
  final bool is80211mcResponder;

  const ScannedResponder({
    required this.bssid,
    required this.ssid,
    required this.rssi,
    required this.frequency,
    required this.is80211mcResponder,
  });

  factory ScannedResponder.fromMap(Map<Object?, Object?> map) {
    return ScannedResponder(
      bssid: Anchor.normalizeBssid(map['bssid'] as String? ?? ''),
      ssid: map['ssid'] as String? ?? '',
      rssi: (map['rssi'] as num?)?.toInt() ?? 0,
      frequency: (map['frequency'] as num?)?.toInt() ?? 0,
      is80211mcResponder: map['is80211mcResponder'] as bool? ?? false,
    );
  }
}

/// Device RTT hardware & runtime status reported by native Kotlin.
class RttCapabilities {
  final bool hasRttFeature;
  final bool isAvailable;
  final bool isLocationEnabled;
  final int maxPeers;
  final int sdkInt;

  const RttCapabilities({
    this.hasRttFeature = false,
    this.isAvailable = false,
    this.isLocationEnabled = false,
    this.maxPeers = 10,
    this.sdkInt = 28,
  });

  factory RttCapabilities.fromMap(Map<Object?, Object?> map) {
    return RttCapabilities(
      hasRttFeature: map['hasRttFeature'] as bool? ?? false,
      isAvailable: map['isAvailable'] as bool? ?? false,
      isLocationEnabled: map['isLocationEnabled'] as bool? ?? false,
      maxPeers: (map['maxPeers'] as num?)?.toInt() ?? 10,
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 28,
    );
  }
}

/// User-configurable app settings (persisted in SharedPreferences).
class AppSettings {
  final int rangingIntervalMs;
  final double stdDevThresholdMeters;
  final String ssidPrefix;
  final bool smoothingEnabled;

  const AppSettings({
    this.rangingIntervalMs = 2000,
    this.stdDevThresholdMeters = 2.5,
    this.ssidPrefix = 'FTM_AP_',
    this.smoothingEnabled = true,
  });

  AppSettings copyWith({
    int? rangingIntervalMs,
    double? stdDevThresholdMeters,
    String? ssidPrefix,
    bool? smoothingEnabled,
  }) {
    return AppSettings(
      rangingIntervalMs: rangingIntervalMs ?? this.rangingIntervalMs,
      stdDevThresholdMeters:
          stdDevThresholdMeters ?? this.stdDevThresholdMeters,
      ssidPrefix: ssidPrefix ?? this.ssidPrefix,
      smoothingEnabled: smoothingEnabled ?? this.smoothingEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'rangingIntervalMs': rangingIntervalMs,
        'stdDevThresholdMeters': stdDevThresholdMeters,
        'ssidPrefix': ssidPrefix,
        'smoothingEnabled': smoothingEnabled,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        rangingIntervalMs: (json['rangingIntervalMs'] as num?)?.toInt() ?? 2000,
        stdDevThresholdMeters:
            (json['stdDevThresholdMeters'] as num?)?.toDouble() ?? 2.5,
        ssidPrefix: json['ssidPrefix'] as String? ?? 'FTM_AP_',
        smoothingEnabled: json['smoothingEnabled'] as bool? ?? true,
      );
}

/// Estimated 2D position output by the trilateration solver (and optional filter).
class PositionEstimate {
  final double x;
  final double y;
  final double residualRmsMeters;
  final int anchorCount;
  final DateTime timestamp;

  const PositionEstimate({
    required this.x,
    required this.y,
    required this.residualRmsMeters,
    required this.anchorCount,
    required this.timestamp,
  });
}
