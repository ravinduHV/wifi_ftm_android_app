/// Represents a fixed ESP32-S3 FTM responder anchor at known 2D coordinates.
class Anchor {
  final String bssid;
  final String name;
  final double x;
  final double y;

  /// Per-anchor systematic bias (measured - true) in meters, subtracted during positioning.
  final double offsetMeters;

  const Anchor({
    required this.bssid,
    required this.name,
    required this.x,
    required this.y,
    this.offsetMeters = 0.0,
  });

  static String normalizeBssid(String raw) => raw.trim().toLowerCase();

  Anchor copyWith({
    String? bssid,
    String? name,
    double? x,
    double? y,
    double? offsetMeters,
  }) {
    return Anchor(
      bssid: bssid != null ? normalizeBssid(bssid) : this.bssid,
      name: name ?? this.name,
      x: x ?? this.x,
      y: y ?? this.y,
      offsetMeters: offsetMeters ?? this.offsetMeters,
    );
  }

  Map<String, dynamic> toJson() => {
        'bssid': bssid,
        'name': name,
        'x': x,
        'y': y,
        'offsetMeters': offsetMeters,
      };

  factory Anchor.fromJson(Map<String, dynamic> json) => Anchor(
        bssid: normalizeBssid(json['bssid'] as String? ?? ''),
        name: json['name'] as String? ?? '',
        x: (json['x'] as num?)?.toDouble() ?? 0.0,
        y: (json['y'] as num?)?.toDouble() ?? 0.0,
        offsetMeters: (json['offsetMeters'] as num?)?.toDouble() ?? 0.0,
      );
}
