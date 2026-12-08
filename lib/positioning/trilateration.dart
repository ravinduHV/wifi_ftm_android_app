import 'dart:math' as math;

import '../models/anchor.dart';
import '../models/ranging_measurement.dart';

/// A single validated, calibration-corrected distance observation to a known anchor.
class AnchorRangeObservation {
  final double anchorX;
  final double anchorY;
  final double distanceMeters;
  final double stdDevMeters;

  const AnchorRangeObservation({
    required this.anchorX,
    required this.anchorY,
    required this.distanceMeters,
    required this.stdDevMeters,
  });
}

/// Output of the 2D weighted Gauss-Newton trilateration solver.
class TrilaterationResult {
  final double x;
  final double y;
  final double residualRmsMeters;
  final int iterations;
  final int anchorCount;

  const TrilaterationResult({
    required this.x,
    required this.y,
    required this.residualRmsMeters,
    required this.iterations,
    required this.anchorCount,
  });
}

/// Filters raw ranging measurements, applies per-anchor calibration offsets,
/// and builds valid [AnchorRangeObservation]s for trilateration.
List<AnchorRangeObservation> prepareObservations({
  required List<Anchor> anchors,
  required Map<String, RangingMeasurement> latestMeasurements,
  required double stdDevThresholdMeters,
  Duration maxAge = const Duration(seconds: 15),
  DateTime? now,
}) {
  final currentTime = now ?? DateTime.now();
  final observations = <AnchorRangeObservation>[];

  for (final anchor in anchors) {
    final m = latestMeasurements[anchor.bssid];
    if (m == null || !m.isSuccess) continue;

    final age = currentTime.difference(m.receivedAt);
    if (age > maxAge) continue;

    final stdDev = m.stdDevMeters!;
    if (stdDev > stdDevThresholdMeters) continue;

    final rawDist = m.distanceMeters!;
    // Subtract per-anchor calibration bias and clamp to small positive range.
    final calibratedDist = math.max(0.05, rawDist - anchor.offsetMeters);

    observations.add(
      AnchorRangeObservation(
        anchorX: anchor.x,
        anchorY: anchor.y,
        distanceMeters: calibratedDist,
        stdDevMeters: stdDev,
      ),
    );
  }
  return observations;
}

/// Weighted nonlinear least squares (Gauss-Newton) 2D trilateration solver.
///
/// Minimizes:  sum_i w_i * ( ||p - a_i|| - d_i )^2
/// where w_i = 1 / max(stdDev_i, minStdDev)^2.
class TrilaterationSolver {
  static const double _minStdDevMeters = 0.05;
  static const double _dampingLambda = 1e-6;

  /// Solves for 2D position (x, y). Returns `null` if fewer than 3 observations
  /// are provided or if the system is degenerate (e.g. collinear anchors with zero rank).
  static TrilaterationResult? solve(
    List<AnchorRangeObservation> observations, {
    double? initialX,
    double? initialY,
    int maxIterations = 30,
    double convergenceTolerance = 1e-5,
  }) {
    if (observations.length < 3) {
      return null;
    }

    // Initialize at weighted centroid of anchors (or supplied prior).
    double x = initialX ?? 0.0;
    double y = initialY ?? 0.0;
    if (initialX == null || initialY == null) {
      double sumW = 0.0;
      double sumX = 0.0;
      double sumY = 0.0;
      for (final obs in observations) {
        final sigma = math.max(obs.stdDevMeters, _minStdDevMeters);
        final w = 1.0 / (sigma * sigma);
        sumW += w;
        sumX += w * obs.anchorX;
        sumY += w * obs.anchorY;
      }
      // Small deterministic offset avoids landing exactly on an anchor at iter 0.
      x = (sumX / sumW) + 1e-3;
      y = (sumY / sumW) - 1e-3;
    }

    int iter = 0;
    for (; iter < maxIterations; iter++) {
      // Normal equations: (J^T W J + lambda I) * delta = J^T W r
      // where r_i = d_i - dist_i  (so step moves toward reducing ||p - a_i|| - d_i)
      double h00 = _dampingLambda;
      double h01 = 0.0;
      double h11 = _dampingLambda;
      double g0 = 0.0;
      double g1 = 0.0;

      for (final obs in observations) {
        final dx = x - obs.anchorX;
        final dy = y - obs.anchorY;
        final dist = math.sqrt(dx * dx + dy * dy);
        final safeDist = dist < 1e-6 ? 1e-6 : dist;

        // Jacobian row of f_i(x, y) = ||p - a_i||: [dx/dist, dy/dist]
        final jx = dx / safeDist;
        final jy = dy / safeDist;

        // Residual: measured distance minus predicted distance
        final residual = obs.distanceMeters - dist;

        final sigma = math.max(obs.stdDevMeters, _minStdDevMeters);
        final w = 1.0 / (sigma * sigma);

        h00 += w * jx * jx;
        h01 += w * jx * jy;
        h11 += w * jy * jy;

        g0 += w * jx * residual;
        g1 += w * jy * residual;
      }

      final det = h00 * h11 - h01 * h01;
      if (det.abs() < 1e-12 || !det.isFinite) {
        return null;
      }

      final stepX = (h11 * g0 - h01 * g1) / det;
      final stepY = (-h01 * g0 + h00 * g1) / det;

      if (!stepX.isFinite || !stepY.isFinite) {
        return null;
      }

      x += stepX;
      y += stepY;

      if (math.sqrt(stepX * stepX + stepY * stepY) < convergenceTolerance) {
        iter++;
        break;
      }
    }

    // Compute unweighted RMS range residual for diagnostics.
    double sumSqErr = 0.0;
    for (final obs in observations) {
      final dx = x - obs.anchorX;
      final dy = y - obs.anchorY;
      final err = math.sqrt(dx * dx + dy * dy) - obs.distanceMeters;
      sumSqErr += err * err;
    }
    final rms = math.sqrt(sumSqErr / observations.length);

    return TrilaterationResult(
      x: x,
      y: y,
      residualRmsMeters: rms,
      iterations: iter,
      anchorCount: observations.length,
    );
  }
}

/// Simple decoupled 2D constant-position Kalman filter for optional smoothing.
class SimpleKalman2D {
  final double processNoiseQ;
  final double measurementNoiseR;

  bool _initialized = false;
  double _x = 0.0;
  double _y = 0.0;
  double _pX = 1.0;
  double _pY = 1.0;

  SimpleKalman2D({
    this.processNoiseQ = 0.15,
    this.measurementNoiseR = 0.8,
  });

  void reset() {
    _initialized = false;
    _pX = 1.0;
    _pY = 1.0;
  }

  ({double x, double y}) update(double measX, double measY) {
    if (!_initialized) {
      _x = measX;
      _y = measY;
      _pX = measurementNoiseR;
      _pY = measurementNoiseR;
      _initialized = true;
      return (x: _x, y: _y);
    }

    // Predict
    _pX += processNoiseQ;
    _pY += processNoiseQ;

    // Update
    final kX = _pX / (_pX + measurementNoiseR);
    final kY = _pY / (_pY + measurementNoiseR);

    _x += kX * (measX - _x);
    _y += kY * (measY - _y);

    _pX = (1.0 - kX) * _pX;
    _pY = (1.0 - kY) * _pY;

    return (x: _x, y: _y);
  }
}
