import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_rtt_positioning/models/anchor.dart';
import 'package:wifi_rtt_positioning/models/ranging_measurement.dart';
import 'package:wifi_rtt_positioning/positioning/trilateration.dart';

double _dist(double x1, double y1, double x2, double y2) {
  final dx = x1 - x2;
  final dy = y1 - y2;
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  group('TrilaterationSolver', () {
    test('returns null when fewer than 3 observations are provided', () {
      const obs = [
        AnchorRangeObservation(
          anchorX: 0,
          anchorY: 0,
          distanceMeters: 2.0,
          stdDevMeters: 0.2,
        ),
        AnchorRangeObservation(
          anchorX: 4,
          anchorY: 0,
          distanceMeters: 2.0,
          stdDevMeters: 0.2,
        ),
      ];
      expect(TrilaterationSolver.solve(obs), isNull);
    });

    test('converges accurately for 3 noiseless anchors', () {
      const trueX = 3.2;
      const trueY = 2.4;
      final obs = [
        AnchorRangeObservation(
          anchorX: 0,
          anchorY: 0,
          distanceMeters: _dist(trueX, trueY, 0, 0),
          stdDevMeters: 0.3,
        ),
        AnchorRangeObservation(
          anchorX: 6,
          anchorY: 0,
          distanceMeters: _dist(trueX, trueY, 6, 0),
          stdDevMeters: 0.3,
        ),
        AnchorRangeObservation(
          anchorX: 0,
          anchorY: 6,
          distanceMeters: _dist(trueX, trueY, 0, 6),
          stdDevMeters: 0.3,
        ),
      ];

      final res = TrilaterationSolver.solve(obs);
      expect(res, isNotNull);
      expect(res!.x, closeTo(trueX, 1e-3));
      expect(res.y, closeTo(trueY, 1e-3));
      expect(res.residualRmsMeters, lessThan(1e-3));
      expect(res.anchorCount, 3);
    });

    test('converges accurately for 4 overdetermined anchors', () {
      const trueX = 4.5;
      const trueY = 3.1;
      final anchors = [
        (0.0, 0.0),
        (10.0, 0.0),
        (10.0, 8.0),
        (0.0, 8.0),
      ];
      final obs = anchors
          .map(
            (a) => AnchorRangeObservation(
              anchorX: a.$1,
              anchorY: a.$2,
              distanceMeters: _dist(trueX, trueY, a.$1, a.$2),
              stdDevMeters: 0.25,
            ),
          )
          .toList();

      final res = TrilaterationSolver.solve(obs);
      expect(res, isNotNull);
      expect(res!.x, closeTo(trueX, 1e-3));
      expect(res.y, closeTo(trueY, 1e-3));
      expect(res.anchorCount, 4);
    });

    test('weights low-stdDev anchors higher than noisy outlier anchor', () {
      const trueX = 5.0;
      const trueY = 4.0;
      final obs = [
        AnchorRangeObservation(
          anchorX: 0,
          anchorY: 0,
          distanceMeters: _dist(trueX, trueY, 0, 0),
          stdDevMeters: 0.1,
        ),
        AnchorRangeObservation(
          anchorX: 10,
          anchorY: 0,
          distanceMeters: _dist(trueX, trueY, 10, 0),
          stdDevMeters: 0.1,
        ),
        AnchorRangeObservation(
          anchorX: 0,
          anchorY: 8,
          distanceMeters: _dist(trueX, trueY, 0, 8),
          stdDevMeters: 0.1,
        ),
        // Corrupted 4th anchor with +2.5 m error but large stdDev (high uncertainty)
        AnchorRangeObservation(
          anchorX: 10,
          anchorY: 8,
          distanceMeters: _dist(trueX, trueY, 10, 8) + 2.5,
          stdDevMeters: 2.0,
        ),
      ];

      final res = TrilaterationSolver.solve(obs);
      expect(res, isNotNull);
      // Because weight is 1/stdDev^2 (100 vs 0.25), estimate stays very close to true (5, 4).
      expect(res!.x, closeTo(trueX, 0.15));
      expect(res.y, closeTo(trueY, 0.15));
    });
  });

  group('prepareObservations', () {
    test('applies calibration offsets and drops failed or noisy results', () {
      final now = DateTime(2026, 12, 8, 12, 0, 0);
      const anchors = [
        Anchor(bssid: 'aa:aa:aa:aa:aa:01', name: 'A1', x: 0, y: 0, offsetMeters: 0.5),
        Anchor(bssid: 'aa:aa:aa:aa:aa:02', name: 'A2', x: 5, y: 0, offsetMeters: 0.0),
        Anchor(bssid: 'aa:aa:aa:aa:aa:03', name: 'A3', x: 0, y: 5, offsetMeters: 0.0),
      ];

      final measurements = {
        'aa:aa:aa:aa:aa:01': RangingMeasurement(
          bssid: 'aa:aa:aa:aa:aa:01',
          status: kRangingStatusSuccess,
          distanceMm: 3500,
          distanceStdDevMm: 400,
          rssi: -55,
          numAttempted: 8,
          numSuccessful: 8,
          rangingTimestampMillis: 1000,
          receivedAt: now,
        ),
        // Exceeds stdDev threshold (3.0 m > 2.0 m) -> dropped
        'aa:aa:aa:aa:aa:02': RangingMeasurement(
          bssid: 'aa:aa:aa:aa:aa:02',
          status: kRangingStatusSuccess,
          distanceMm: 4000,
          distanceStdDevMm: 3000,
          rssi: -70,
          numAttempted: 8,
          numSuccessful: 4,
          rangingTimestampMillis: 1000,
          receivedAt: now,
        ),
        // Failed status -> dropped
        'aa:aa:aa:aa:aa:03': RangingMeasurement(
          bssid: 'aa:aa:aa:aa:aa:03',
          status: 1,
          distanceMm: null,
          distanceStdDevMm: null,
          rssi: null,
          numAttempted: 0,
          numSuccessful: 0,
          rangingTimestampMillis: 0,
          receivedAt: now,
        ),
      };

      final obs = prepareObservations(
        anchors: anchors,
        latestMeasurements: measurements,
        stdDevThresholdMeters: 2.0,
        now: now,
      );

      expect(obs.length, 1);
      expect(obs.first.distanceMeters, closeTo(3.0, 1e-6)); // 3.5 - 0.5 offset
    });
  });

  group('SimpleKalman2D', () {
    test('smooths noisy measurements toward true position', () {
      final kf = SimpleKalman2D(processNoiseQ: 0.05, measurementNoiseR: 1.0);
      final samples = [
        (2.5, 3.5),
        (1.5, 2.5),
        (2.2, 3.1),
        (1.8, 2.9),
        (2.1, 3.0),
        (1.9, 3.0),
      ];
      ({double x, double y}) out = (x: 0, y: 0);
      for (final s in samples) {
        out = kf.update(s.$1, s.$2);
      }
      expect(out.x, closeTo(2.0, 0.25));
      expect(out.y, closeTo(3.0, 0.25));
    });
  });

  group('1-anchor circle and 2-anchor line localization', () {
    test('solveOneAnchorCircle returns circle centered at anchor', () {
      const obs = AnchorRangeObservation(
        anchorX: 1.5,
        anchorY: 2.5,
        distanceMeters: 3.2,
        stdDevMeters: 0.15,
      );
      final circle = solveOneAnchorCircle(obs);
      expect(circle.centerX, 1.5);
      expect(circle.centerY, 2.5);
      expect(circle.radiusMeters, 3.2);
      expect(circle.stdDevMeters, 0.15);
    });

    test('solveTwoAnchorLine computes intersection chord for overlapping circles', () {
      final r = math.sqrt(8.0);
      final a = AnchorRangeObservation(
        anchorX: 0,
        anchorY: 0,
        distanceMeters: r,
        stdDevMeters: 0.1,
      );
      final b = AnchorRangeObservation(
        anchorX: 4,
        anchorY: 0,
        distanceMeters: r,
        stdDevMeters: 0.1,
      );

      final line = solveTwoAnchorLine(a, b);
      expect(line, isNotNull);
      expect(line!.hasIntersections, isTrue);
      expect(line.midX, closeTo(2.0, 1e-6));
      expect(line.midY, closeTo(0.0, 1e-6));
      expect(line.startX, closeTo(2.0, 1e-6));
      expect(line.endX, closeTo(2.0, 1e-6));
      expect(line.startY.abs(), closeTo(2.0, 1e-6));
      expect(line.endY.abs(), closeTo(2.0, 1e-6));
      expect(line.startY, closeTo(-line.endY, 1e-6));
    });

    test('solveTwoAnchorLine returns perpendicular line for non-overlapping circles', () {
      const a = AnchorRangeObservation(
        anchorX: 0,
        anchorY: 0,
        distanceMeters: 1.0,
        stdDevMeters: 0.2,
      );
      const b = AnchorRangeObservation(
        anchorX: 4,
        anchorY: 0,
        distanceMeters: 2.0,
        stdDevMeters: 0.2,
      );

      final line = solveTwoAnchorLine(a, b);
      expect(line, isNotNull);
      expect(line!.hasIntersections, isFalse);
      expect(line.midX, closeTo(1.5, 1e-6));
      expect(line.midY, closeTo(0.0, 1e-6));
      expect(line.startX, closeTo(1.5, 1e-6));
      expect(line.endX, closeTo(1.5, 1e-6));
      expect((line.startY - line.endY).abs(), greaterThan(1.0));
    });

    test('solveTwoAnchorLine returns null for coincident anchors', () {
      const a = AnchorRangeObservation(
        anchorX: 1,
        anchorY: 1,
        distanceMeters: 2.0,
        stdDevMeters: 0.1,
      );
      const b = AnchorRangeObservation(
        anchorX: 1,
        anchorY: 1,
        distanceMeters: 2.5,
        stdDevMeters: 0.1,
      );

      expect(solveTwoAnchorLine(a, b), isNull);
    });
  });
}
