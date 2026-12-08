import 'package:flutter/services.dart';

import '../models/ranging_measurement.dart';

/// Thin Dart wrapper around the native Kotlin MethodChannel + EventChannel.
class RttPlatformChannel {
  static const MethodChannel _method =
      MethodChannel('com.research.wifirtt/methods');
  static const EventChannel _events =
      EventChannel('com.research.wifirtt/events');

  Stream<Map<Object?, Object?>> get events =>
      _events.receiveBroadcastStream().map(
            (event) => (event as Map<Object?, Object?>),
          );

  Future<RttCapabilities> getCapabilities() async {
    final res = await _method.invokeMethod<Map<Object?, Object?>>(
      'getCapabilities',
    );
    return RttCapabilities.fromMap(res ?? const {});
  }

  Future<List<ScannedResponder>> scanResponders({
    required String ssidPrefix,
  }) async {
    final res = await _method.invokeMethod<Map<Object?, Object?>>(
      'scanResponders',
      {'ssidPrefix': ssidPrefix},
    );
    final rawList = (res?['responders'] as List<Object?>?) ?? const [];
    return rawList
        .whereType<Map<Object?, Object?>>()
        .map(ScannedResponder.fromMap)
        .toList();
  }

  Future<void> startRanging({
    required int intervalMs,
    required String ssidPrefix,
  }) async {
    await _method.invokeMethod<bool>('startRanging', {
      'intervalMs': intervalMs,
      'ssidPrefix': ssidPrefix,
    });
  }

  Future<void> stopRanging() async {
    await _method.invokeMethod<bool>('stopRanging');
  }

  Future<void> updateConfig({
    required int intervalMs,
    required String ssidPrefix,
  }) async {
    await _method.invokeMethod<bool>('updateConfig', {
      'intervalMs': intervalMs,
      'ssidPrefix': ssidPrefix,
    });
  }
}
