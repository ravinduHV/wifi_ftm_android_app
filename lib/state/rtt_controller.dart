import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/anchor.dart';
import '../models/ranging_measurement.dart';
import '../positioning/trilateration.dart';
import '../services/csv_logger.dart';
import '../services/rtt_channel.dart';

class CalibrationState {
  final bool isRunning;
  final String? anchorBssid;
  final double trueDistanceMeters;
  final int targetSamples;
  final List<double> samplesMeters;
  final double? computedOffsetMeters;
  final double? computedStdDevMeters;

  const CalibrationState({
    this.isRunning = false,
    this.anchorBssid,
    this.trueDistanceMeters = 2.0,
    this.targetSamples = 20,
    this.samplesMeters = const [],
    this.computedOffsetMeters,
    this.computedStdDevMeters,
  });

  CalibrationState copyWith({
    bool? isRunning,
    String? anchorBssid,
    double? trueDistanceMeters,
    int? targetSamples,
    List<double>? samplesMeters,
    double? computedOffsetMeters,
    double? computedStdDevMeters,
    bool clearResult = false,
  }) {
    return CalibrationState(
      isRunning: isRunning ?? this.isRunning,
      anchorBssid: anchorBssid ?? this.anchorBssid,
      trueDistanceMeters: trueDistanceMeters ?? this.trueDistanceMeters,
      targetSamples: targetSamples ?? this.targetSamples,
      samplesMeters: samplesMeters ?? this.samplesMeters,
      computedOffsetMeters:
          clearResult ? null : (computedOffsetMeters ?? this.computedOffsetMeters),
      computedStdDevMeters:
          clearResult ? null : (computedStdDevMeters ?? this.computedStdDevMeters),
    );
  }
}

class RttAppState {
  final RttCapabilities capabilities;
  final bool permissionsGranted;
  final List<Anchor> anchors;
  final AppSettings settings;
  final List<ScannedResponder> scannedResponders;
  final Map<String, RangingMeasurement> latestMeasurements;
  final bool isRanging;
  final String? statusMessage;
  final String? lastError;
  final PositionEstimate? positionEstimate;
  final CircleLocalization? circleLocalization;
  final LineLocalization? lineLocalization;
  final List<PositionEstimate> positionTrail;
  final bool isRecording;
  final int rawLogRows;
  final int posLogRows;
  final String groundTruthLabel;
  final double? groundTruthX;
  final double? groundTruthY;
  final CalibrationState calibration;

  const RttAppState({
    this.capabilities = const RttCapabilities(),
    this.permissionsGranted = false,
    this.anchors = const [],
    this.settings = const AppSettings(),
    this.scannedResponders = const [],
    this.latestMeasurements = const {},
    this.isRanging = false,
    this.statusMessage,
    this.lastError,
    this.positionEstimate,
    this.circleLocalization,
    this.lineLocalization,
    this.positionTrail = const [],
    this.isRecording = false,
    this.rawLogRows = 0,
    this.posLogRows = 0,
    this.groundTruthLabel = '',
    this.groundTruthX,
    this.groundTruthY,
    this.calibration = const CalibrationState(),
  });

  RttAppState copyWith({
    RttCapabilities? capabilities,
    bool? permissionsGranted,
    List<Anchor>? anchors,
    AppSettings? settings,
    List<ScannedResponder>? scannedResponders,
    Map<String, RangingMeasurement>? latestMeasurements,
    bool? isRanging,
    String? statusMessage,
    String? lastError,
    bool clearError = false,
    PositionEstimate? positionEstimate,
    bool clearPositionEstimate = false,
    CircleLocalization? circleLocalization,
    bool clearCircleLocalization = false,
    LineLocalization? lineLocalization,
    bool clearLineLocalization = false,
    List<PositionEstimate>? positionTrail,
    bool? isRecording,
    int? rawLogRows,
    int? posLogRows,
    String? groundTruthLabel,
    double? groundTruthX,
    double? groundTruthY,
    bool clearGroundTruthCoords = false,
    CalibrationState? calibration,
  }) {
    return RttAppState(
      capabilities: capabilities ?? this.capabilities,
      permissionsGranted: permissionsGranted ?? this.permissionsGranted,
      anchors: anchors ?? this.anchors,
      settings: settings ?? this.settings,
      scannedResponders: scannedResponders ?? this.scannedResponders,
      latestMeasurements: latestMeasurements ?? this.latestMeasurements,
      isRanging: isRanging ?? this.isRanging,
      statusMessage: statusMessage ?? this.statusMessage,
      lastError: clearError ? null : (lastError ?? this.lastError),
      positionEstimate: clearPositionEstimate
          ? null
          : (positionEstimate ?? this.positionEstimate),
      circleLocalization: clearCircleLocalization
          ? null
          : (circleLocalization ?? this.circleLocalization),
      lineLocalization: clearLineLocalization
          ? null
          : (lineLocalization ?? this.lineLocalization),
      positionTrail: positionTrail ?? this.positionTrail,
      isRecording: isRecording ?? this.isRecording,
      rawLogRows: rawLogRows ?? this.rawLogRows,
      posLogRows: posLogRows ?? this.posLogRows,
      groundTruthLabel: groundTruthLabel ?? this.groundTruthLabel,
      groundTruthX:
          clearGroundTruthCoords ? null : (groundTruthX ?? this.groundTruthX),
      groundTruthY:
          clearGroundTruthCoords ? null : (groundTruthY ?? this.groundTruthY),
      calibration: calibration ?? this.calibration,
    );
  }
}

final rttChannelProvider = Provider<RttPlatformChannel>(
  (ref) => RttPlatformChannel(),
);

final rttControllerProvider =
    StateNotifierProvider<RttController, RttAppState>((ref) {
  final controller = RttController(ref.read(rttChannelProvider));
  ref.onDispose(controller.dispose);
  return controller;
});

class RttController extends StateNotifier<RttAppState> {
  static const String _anchorsPrefsKey = 'ftm_anchors_v1';
  static const String _settingsPrefsKey = 'ftm_settings_v1';
  static const int _maxTrailLength = 40;

  final RttPlatformChannel _channel;
  final CsvLogger _csvLogger = CsvLogger();
  final SimpleKalman2D _kalman = SimpleKalman2D();

  StreamSubscription<Map<Object?, Object?>>? _eventSub;

  RttController(this._channel) : super(const RttAppState()) {
    _init();
  }

  Future<void> _init() async {
    await _loadPersistedData();
    _eventSub = _channel.events.listen(_handleNativeEvent);
    await refreshCapabilities();
    await checkPermissions();
  }

  Future<void> _loadPersistedData() async {
    final prefs = await SharedPreferences.getInstance();

    final anchorsJson = prefs.getString(_anchorsPrefsKey);
    List<Anchor> anchors = const [];
    if (anchorsJson != null && anchorsJson.isNotEmpty) {
      final decoded = jsonDecode(anchorsJson) as List<dynamic>;
      anchors = decoded
          .whereType<Map<String, dynamic>>()
          .map(Anchor.fromJson)
          .toList();
    }

    final settingsJson = prefs.getString(_settingsPrefsKey);
    AppSettings settings = const AppSettings();
    if (settingsJson != null && settingsJson.isNotEmpty) {
      settings = AppSettings.fromJson(
        jsonDecode(settingsJson) as Map<String, dynamic>,
      );
    }

    state = state.copyWith(anchors: anchors, settings: settings);
  }

  Future<void> _saveAnchors(List<Anchor> anchors) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _anchorsPrefsKey,
      jsonEncode(anchors.map((a) => a.toJson()).toList()),
    );
  }

  Future<void> _saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsPrefsKey, jsonEncode(settings.toJson()));
  }

  Future<void> refreshCapabilities() async {
    try {
      final caps = await _channel.getCapabilities();
      state = state.copyWith(capabilities: caps);
    } catch (e) {
      state = state.copyWith(lastError: 'Failed to query RTT capabilities: $e');
    }
  }

  Future<bool> checkPermissions() async {
    final locStatus = await Permission.locationWhenInUse.status;
    final nearbyNeeded = state.capabilities.sdkInt >= 33;
    final nearbyStatus = nearbyNeeded
        ? await Permission.nearbyWifiDevices.status
        : PermissionStatus.granted;
    final granted = locStatus.isGranted && nearbyStatus.isGranted;
    state = state.copyWith(permissionsGranted: granted);
    return granted;
  }

  Future<bool> requestPermissions() async {
    final toRequest = <Permission>[Permission.locationWhenInUse];
    if (state.capabilities.sdkInt >= 33) {
      toRequest.add(Permission.nearbyWifiDevices);
    }
    final results = await toRequest.request();
    final granted = results.values.every((status) => status.isGranted);
    state = state.copyWith(
      permissionsGranted: granted,
      lastError: granted
          ? null
          : 'Location and Nearby Wi-Fi Devices permissions are required for Wi-Fi RTT.',
      clearError: granted,
    );
    await refreshCapabilities();
    return granted;
  }

  Future<void> scanResponders() async {
    if (!state.permissionsGranted) {
      final ok = await requestPermissions();
      if (!ok) return;
    }
    await refreshCapabilities();
    if (!state.capabilities.isLocationEnabled) {
      state = state.copyWith(
        lastError:
            'System Location is turned OFF. Turn on Location Services to scan and range.',
      );
      return;
    }
    try {
      final responders = await _channel.scanResponders(
        ssidPrefix: state.settings.ssidPrefix,
      );
      state = state.copyWith(
        scannedResponders: responders,
        statusMessage: 'Found ${responders.length} 802.11mc responder(s).',
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(lastError: 'Scan failed: $e');
    }
  }

  Future<void> startRanging() async {
    if (!state.permissionsGranted) {
      final ok = await requestPermissions();
      if (!ok) return;
    }
    await refreshCapabilities();
    if (!state.capabilities.hasRttFeature) {
      state = state.copyWith(
        lastError: 'This phone does not report FEATURE_WIFI_RTT hardware support.',
      );
      return;
    }
    if (!state.capabilities.isLocationEnabled) {
      state = state.copyWith(
        lastError: 'System Location is OFF. Enable Location to use Wi-Fi RTT.',
      );
      return;
    }
    if (!state.capabilities.isAvailable) {
      state = state.copyWith(
        lastError: 'WifiRttManager is currently unavailable (check Wi-Fi is ON).',
      );
      return;
    }

    _kalman.reset();
    try {
      await _channel.startRanging(
        intervalMs: state.settings.rangingIntervalMs,
        ssidPrefix: state.settings.ssidPrefix,
      );
      state = state.copyWith(
        isRanging: true,
        statusMessage: 'Ranging active (${state.settings.rangingIntervalMs} ms).',
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(lastError: 'Could not start ranging: $e');
    }
  }

  Future<void> stopRanging() async {
    try {
      await _channel.stopRanging();
    } catch (_) {}
    state = state.copyWith(
      isRanging: false,
      statusMessage: 'Ranging stopped.',
    );
  }

  void _handleNativeEvent(Map<Object?, Object?> event) {
    final type = event['type'] as String? ?? '';
    switch (type) {
      case 'availability':
        state = state.copyWith(
          capabilities: RttCapabilities(
            hasRttFeature: event['hasRttFeature'] as bool? ??
                state.capabilities.hasRttFeature,
            isAvailable: event['isAvailable'] as bool? ?? false,
            isLocationEnabled: event['isLocationEnabled'] as bool? ??
                state.capabilities.isLocationEnabled,
            maxPeers: (event['maxPeers'] as num?)?.toInt() ??
                state.capabilities.maxPeers,
            sdkInt: state.capabilities.sdkInt,
          ),
        );
        break;

      case 'scan':
        final list = (event['responders'] as List<Object?>? ?? const [])
            .whereType<Map<Object?, Object?>>()
            .map(ScannedResponder.fromMap)
            .toList();
        state = state.copyWith(scannedResponders: list);
        break;

      case 'ranging':
        _handleRangingBatch(event);
        break;

      case 'error':
        final msg = event['message'] as String? ?? 'Ranging error';
        final backoffMs = (event['backoffMs'] as num?)?.toInt();
        state = state.copyWith(
          lastError: backoffMs != null
              ? '$msg (backing off to ${backoffMs}ms)'
              : msg,
        );
        break;

      case 'info':
        state = state.copyWith(
          statusMessage: event['message'] as String?,
        );
        break;
    }
  }

  void _handleRangingBatch(Map<Object?, Object?> event) {
    final rawList = (event['results'] as List<Object?>? ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map(RangingMeasurement.fromMap)
        .toList();

    final updatedMap = Map<String, RangingMeasurement>.from(
      state.latestMeasurements,
    );
    final anchorByBssid = {for (final a in state.anchors) a.bssid: a};

    for (final m in rawList) {
      updatedMap[m.bssid] = m;

      if (_csvLogger.isRecording) {
        _csvLogger.logRawMeasurement(
          measurement: m,
          anchorName: anchorByBssid[m.bssid]?.name ?? '',
          label: state.groundTruthLabel,
          groundTruthX: state.groundTruthX,
          groundTruthY: state.groundTruthY,
        );
      }

      // Feed active calibration if this measurement belongs to the target anchor.
      if (state.calibration.isRunning &&
          m.bssid == state.calibration.anchorBssid &&
          m.isSuccess) {
        _recordCalibrationSample(m.distanceMeters!);
      }
    }

    // Compute 2D localization:
    // 1 valid anchor  -> circle
    // 2 valid anchors -> straight line
    // >= 3 anchors    -> 2D point via trilateration
    final observations = prepareObservations(
      anchors: state.anchors,
      latestMeasurements: updatedMap,
      stdDevThresholdMeters: state.settings.stdDevThresholdMeters,
    );

    PositionEstimate? newEst;
    CircleLocalization? newCircle;
    LineLocalization? newLine;
    List<PositionEstimate> newTrail = state.positionTrail;

    if (observations.length >= 3) {
      final solved = TrilaterationSolver.solve(
        observations,
        initialX: state.positionEstimate?.x,
        initialY: state.positionEstimate?.y,
      );

      if (solved != null) {
        double estX = solved.x;
        double estY = solved.y;
        if (state.settings.smoothingEnabled) {
          final smoothed = _kalman.update(estX, estY);
          estX = smoothed.x;
          estY = smoothed.y;
        }

        final estimate = PositionEstimate(
          x: estX,
          y: estY,
          residualRmsMeters: solved.residualRmsMeters,
          anchorCount: solved.anchorCount,
          timestamp: DateTime.now(),
        );
        newEst = estimate;
        newTrail = [...state.positionTrail, estimate];
        if (newTrail.length > _maxTrailLength) {
          newTrail = newTrail.sublist(newTrail.length - _maxTrailLength);
        }

        if (_csvLogger.isRecording) {
          _csvLogger.logPositionEstimate(
            estimate: estimate,
            groundTruthX: state.groundTruthX,
            groundTruthY: state.groundTruthY,
          );
        }
      }
    } else if (observations.length == 2) {
      final line = solveTwoAnchorLine(observations[0], observations[1]);
      if (line != null) {
        newLine = line;
      } else {
        newCircle = solveOneAnchorCircle(observations[0]);
      }
    } else if (observations.length == 1) {
      newCircle = solveOneAnchorCircle(observations[0]);
    }

    state = state.copyWith(
      latestMeasurements: updatedMap,
      positionEstimate: newEst,
      clearPositionEstimate: newEst == null,
      circleLocalization: newCircle,
      clearCircleLocalization: newCircle == null,
      lineLocalization: newLine,
      clearLineLocalization: newLine == null,
      positionTrail: newTrail,
      rawLogRows: _csvLogger.rawRowCount,
      posLogRows: _csvLogger.posRowCount,
      clearError: true,
    );
  }

  /* ------------------------------------------------------------------------ */
  /* Anchors CRUD                                                             */
  /* ------------------------------------------------------------------------ */
  Future<void> upsertAnchor(Anchor anchor) async {
    final normalized = anchor.copyWith(bssid: anchor.bssid);
    final list = List<Anchor>.from(state.anchors);
    final idx = list.indexWhere((a) => a.bssid == normalized.bssid);
    if (idx >= 0) {
      list[idx] = normalized;
    } else {
      list.add(normalized);
    }
    state = state.copyWith(anchors: list);
    await _saveAnchors(list);
  }

  Future<void> deleteAnchor(String bssid) async {
    final key = Anchor.normalizeBssid(bssid);
    final list = state.anchors.where((a) => a.bssid != key).toList();
    state = state.copyWith(anchors: list);
    await _saveAnchors(list);
  }

  /* ------------------------------------------------------------------------ */
  /* Calibration Mode                                                         */
  /* ------------------------------------------------------------------------ */
  void startCalibration({
    required String anchorBssid,
    required double trueDistanceMeters,
    required int targetSamples,
  }) {
    state = state.copyWith(
      calibration: CalibrationState(
        isRunning: true,
        anchorBssid: Anchor.normalizeBssid(anchorBssid),
        trueDistanceMeters: trueDistanceMeters,
        targetSamples: targetSamples,
        samplesMeters: const [],
      ),
    );
  }

  void cancelCalibration() {
    state = state.copyWith(
      calibration: state.calibration.copyWith(isRunning: false),
    );
  }

  void _recordCalibrationSample(double measuredMeters) {
    final cal = state.calibration;
    final samples = [...cal.samplesMeters, measuredMeters];

    if (samples.length < cal.targetSamples) {
      state = state.copyWith(
        calibration: cal.copyWith(samplesMeters: samples),
      );
      return;
    }

    // Compute mean error (measured - true) and sample standard deviation.
    final errors = samples.map((d) => d - cal.trueDistanceMeters).toList();
    final meanErr = errors.reduce((a, b) => a + b) / errors.length;
    double variance = 0.0;
    if (errors.length > 1) {
      for (final e in errors) {
        variance += (e - meanErr) * (e - meanErr);
      }
      variance /= (errors.length - 1);
    }
    final stdDev = math.sqrt(variance);

    // Persist offset to the calibrated anchor.
    final targetBssid = cal.anchorBssid;
    if (targetBssid != null) {
      final idx = state.anchors.indexWhere((a) => a.bssid == targetBssid);
      if (idx >= 0) {
        final updated = state.anchors[idx].copyWith(offsetMeters: meanErr);
        unawaited(upsertAnchor(updated));
      }
    }

    state = state.copyWith(
      calibration: cal.copyWith(
        isRunning: false,
        samplesMeters: samples,
        computedOffsetMeters: meanErr,
        computedStdDevMeters: stdDev,
      ),
      statusMessage:
          'Calibration complete: offset=${meanErr.toStringAsFixed(3)} m, '
          'std=${stdDev.toStringAsFixed(3)} m',
    );
  }

  /* ------------------------------------------------------------------------ */
  /* CSV Recording & Ground Truth                                             */
  /* ------------------------------------------------------------------------ */
  void setGroundTruth({
    required String label,
    double? x,
    double? y,
  }) {
    state = state.copyWith(
      groundTruthLabel: label,
      groundTruthX: x,
      groundTruthY: y,
      clearGroundTruthCoords: x == null || y == null,
    );
  }

  Future<void> toggleRecording() async {
    if (_csvLogger.isRecording) {
      await _csvLogger.stopSession();
      state = state.copyWith(
        isRecording: false,
        statusMessage:
            'CSV saved (${_csvLogger.rawRowCount} raw, ${_csvLogger.posRowCount} pos rows).',
      );
    } else {
      await _csvLogger.startSession();
      state = state.copyWith(
        isRecording: true,
        rawLogRows: 0,
        posLogRows: 0,
        statusMessage: 'CSV recording started.',
      );
    }
  }

  Future<void> shareLogs() async {
    if (_csvLogger.isRecording) {
      await _csvLogger.stopSession();
      state = state.copyWith(isRecording: false);
    }
    await _csvLogger.shareLatestFiles();
  }

  bool get hasShareableLogs =>
      _csvLogger.rawFilePath != null || _csvLogger.posFilePath != null;

  /* ------------------------------------------------------------------------ */
  /* Settings                                                                 */
  /* ------------------------------------------------------------------------ */
  Future<void> updateSettings(AppSettings updated) async {
    if (!updated.smoothingEnabled) {
      _kalman.reset();
    }
    state = state.copyWith(settings: updated);
    await _saveSettings(updated);
    try {
      await _channel.updateConfig(
        intervalMs: updated.rangingIntervalMs,
        ssidPrefix: updated.ssidPrefix,
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    unawaited(_channel.stopRanging());
    unawaited(_csvLogger.stopSession());
    super.dispose();
  }
}
