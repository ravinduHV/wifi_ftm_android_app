import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/ranging_measurement.dart';

/// Records raw RTT ranging results and 2D position estimates to two CSV files
/// inside the app documents directory and supports sharing via share_plus.
class CsvLogger {
  static const String _rawHeader =
      'timestamp,label,ground_truth_x,ground_truth_y,bssid,anchor_name,status,'
      'distance_mm,std_dev_mm,rssi,num_attempted,num_successful';

  static const String _posHeader =
      'timestamp,est_x,est_y,ground_truth_x,ground_truth_y,error_m';

  File? _rawFile;
  File? _posFile;
  IOSink? _rawSink;
  IOSink? _posSink;

  bool _isRecording = false;
  int _rawRowCount = 0;
  int _posRowCount = 0;

  bool get isRecording => _isRecording;
  int get rawRowCount => _rawRowCount;
  int get posRowCount => _posRowCount;
  String? get rawFilePath => _rawFile?.path;
  String? get posFilePath => _posFile?.path;

  Future<void> startSession() async {
    if (_isRecording) return;

    final dir = await getApplicationDocumentsDirectory();
    final stamp = _fileTimestamp(DateTime.now());

    _rawFile = File('${dir.path}/rtt_raw_$stamp.csv');
    _posFile = File('${dir.path}/rtt_pos_$stamp.csv');

    _rawSink = _rawFile!.openWrite(mode: FileMode.writeOnly);
    _posSink = _posFile!.openWrite(mode: FileMode.writeOnly);

    _rawSink!.writeln(_rawHeader);
    _posSink!.writeln(_posHeader);

    _rawRowCount = 0;
    _posRowCount = 0;
    _isRecording = true;
  }

  Future<void> stopSession() async {
    if (!_isRecording) return;
    _isRecording = false;

    await _rawSink?.flush();
    await _rawSink?.close();
    _rawSink = null;

    await _posSink?.flush();
    await _posSink?.close();
    _posSink = null;
  }

  void logRawMeasurement({
    required RangingMeasurement measurement,
    required String anchorName,
    required String label,
    double? groundTruthX,
    double? groundTruthY,
  }) {
    if (!_isRecording || _rawSink == null) return;

    final ts = measurement.receivedAt.toIso8601String();
    final gtX = groundTruthX?.toStringAsFixed(3) ?? '';
    final gtY = groundTruthY?.toStringAsFixed(3) ?? '';
    final distMm = measurement.distanceMm?.toString() ?? '';
    final stdMm = measurement.distanceStdDevMm?.toString() ?? '';
    final rssi = measurement.rssi?.toString() ?? '';

    _rawSink!.writeln([
      ts,
      _escape(label),
      gtX,
      gtY,
      measurement.bssid,
      _escape(anchorName),
      measurement.status.toString(),
      distMm,
      stdMm,
      rssi,
      measurement.numAttempted.toString(),
      measurement.numSuccessful.toString(),
    ].join(','));
    _rawRowCount++;
  }

  void logPositionEstimate({
    required PositionEstimate estimate,
    double? groundTruthX,
    double? groundTruthY,
  }) {
    if (!_isRecording || _posSink == null) return;

    final ts = estimate.timestamp.toIso8601String();
    String gtX = '';
    String gtY = '';
    String errorM = '';

    if (groundTruthX != null && groundTruthY != null) {
      gtX = groundTruthX.toStringAsFixed(3);
      gtY = groundTruthY.toStringAsFixed(3);
      final dx = estimate.x - groundTruthX;
      final dy = estimate.y - groundTruthY;
      errorM = math.sqrt(dx * dx + dy * dy).toStringAsFixed(4);
    }

    _posSink!.writeln([
      ts,
      estimate.x.toStringAsFixed(4),
      estimate.y.toStringAsFixed(4),
      gtX,
      gtY,
      errorM,
    ].join(','));
    _posRowCount++;
  }

  Future<void> shareLatestFiles() async {
    final files = <XFile>[];
    if (_rawFile != null && await _rawFile!.exists()) {
      files.add(XFile(_rawFile!.path, mimeType: 'text/csv'));
    }
    if (_posFile != null && await _posFile!.exists()) {
      files.add(XFile(_posFile!.path, mimeType: 'text/csv'));
    }
    if (files.isEmpty) return;

    await Share.shareXFiles(
      files,
      subject: 'Wi-Fi RTT Positioning Logs',
    );
  }

  String _escape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  String _fileTimestamp(DateTime dt) {
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}${p2(dt.month)}${p2(dt.day)}_'
        '${p2(dt.hour)}${p2(dt.minute)}${p2(dt.second)}';
  }
}
