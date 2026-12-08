import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/anchor.dart';
import '../models/ranging_measurement.dart';
import '../positioning/trilateration.dart';
import '../state/rtt_controller.dart';

class MapScreen extends ConsumerWidget {
  const MapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(rttControllerProvider);
    final est = appState.positionEstimate;
    final circle = appState.circleLocalization;
    final line = appState.lineLocalization;

    double? gtError;
    if (est != null &&
        appState.groundTruthX != null &&
        appState.groundTruthY != null) {
      final dx = est.x - appState.groundTruthX!;
      final dy = est.y - appState.groundTruthY!;
      gtError = math.sqrt(dx * dx + dy * dy);
    }

    final String headline;
    final String subtitle;
    if (est != null) {
      headline =
          'Point: (${est.x.toStringAsFixed(2)}, ${est.y.toStringAsFixed(2)}) m';
      subtitle = 'Anchors used: ${est.anchorCount} | '
          'RMS: ${est.residualRmsMeters.toStringAsFixed(2)} m | '
          'Filter: ${appState.settings.smoothingEnabled ? "Kalman" : "Raw"}';
    } else if (line != null) {
      headline =
          'Line: (${line.startX.toStringAsFixed(2)}, ${line.startY.toStringAsFixed(2)}) '
          '- (${line.endX.toStringAsFixed(2)}, ${line.endY.toStringAsFixed(2)}) m';
      subtitle = line.hasIntersections
          ? '2 anchors active | Straight line between circle intersections'
          : '2 anchors active | Estimated straight line (no exact overlap)';
    } else if (circle != null) {
      headline = 'Circle: r = ${circle.radiusMeters.toStringAsFixed(2)} m';
      subtitle =
          '1 anchor active at (${circle.centerX.toStringAsFixed(1)}, ${circle.centerY.toStringAsFixed(1)}) m '
          '| std: ${circle.stdDevMeters.toStringAsFixed(2)} m';
    } else {
      headline = 'Est: Waiting for >= 1 valid anchor';
      subtitle = '1 anchor: circle | 2 anchors: line | >= 3 anchors: point';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('2D Position Map')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (gtError != null)
                      Chip(
                        label: Text('Err: ${gtError.toStringAsFixed(2)} m'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  border: Border.all(color: Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: PositioningMapPainter(
                      anchors: appState.anchors,
                      latestMeasurements: appState.latestMeasurements,
                      estimate: est,
                      circleLocalization: circle,
                      lineLocalization: line,
                      trail: appState.positionTrail,
                      groundTruthX: appState.groundTruthX,
                      groundTruthY: appState.groundTruthY,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PositioningMapPainter extends CustomPainter {
  final List<Anchor> anchors;
  final Map<String, RangingMeasurement> latestMeasurements;
  final PositionEstimate? estimate;
  final CircleLocalization? circleLocalization;
  final LineLocalization? lineLocalization;
  final List<PositionEstimate> trail;
  final double? groundTruthX;
  final double? groundTruthY;

  const PositioningMapPainter({
    required this.anchors,
    required this.latestMeasurements,
    required this.estimate,
    required this.circleLocalization,
    required this.lineLocalization,
    required this.trail,
    required this.groundTruthX,
    required this.groundTruthY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Compute world bounding box in meters (with margin).
    double minX = 0, maxX = 10, minY = 0, maxY = 10;
    final xs = <double>[
      ...anchors.map((a) => a.x),
      if (estimate != null) estimate!.x,
      if (circleLocalization != null) ...[
        circleLocalization!.centerX - circleLocalization!.radiusMeters,
        circleLocalization!.centerX + circleLocalization!.radiusMeters,
      ],
      if (lineLocalization != null) ...[
        lineLocalization!.startX,
        lineLocalization!.endX,
      ],
      if (groundTruthX != null) groundTruthX!,
    ];
    final ys = <double>[
      ...anchors.map((a) => a.y),
      if (estimate != null) estimate!.y,
      if (circleLocalization != null) ...[
        circleLocalization!.centerY - circleLocalization!.radiusMeters,
        circleLocalization!.centerY + circleLocalization!.radiusMeters,
      ],
      if (lineLocalization != null) ...[
        lineLocalization!.startY,
        lineLocalization!.endY,
      ],
      if (groundTruthY != null) groundTruthY!,
    ];

    if (xs.isNotEmpty && ys.isNotEmpty) {
      minX = xs.reduce(math.min) - 1.5;
      maxX = xs.reduce(math.max) + 1.5;
      minY = ys.reduce(math.min) - 1.5;
      maxY = ys.reduce(math.max) + 1.5;
      if ((maxX - minX) < 4.0) {
        final mid = (minX + maxX) / 2;
        minX = mid - 2.0;
        maxX = mid + 2.0;
      }
      if ((maxY - minY) < 4.0) {
        final mid = (minY + maxY) / 2;
        minY = mid - 2.0;
        maxY = mid + 2.0;
      }
    }

    const padding = 28.0;
    final usableW = math.max(1.0, size.width - 2 * padding);
    final usableH = math.max(1.0, size.height - 2 * padding);
    final pixelsPerMeter = math.min(
      usableW / (maxX - minX),
      usableH / (maxY - minY),
    );

    final worldW = (maxX - minX) * pixelsPerMeter;
    final worldH = (maxY - minY) * pixelsPerMeter;
    final originOffsetX = (size.width - worldW) / 2.0;
    final originOffsetY = (size.height - worldH) / 2.0;

    Offset toCanvas(double wx, double wy) {
      final cx = originOffsetX + (wx - minX) * pixelsPerMeter;
      // Flip Y so +Y points up (standard Cartesian floorplan).
      final cy = originOffsetY + (maxY - wy) * pixelsPerMeter;
      return Offset(cx, cy);
    }

    // 1. Draw 1-meter grid
    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.25)
      ..strokeWidth = 1.0;

    for (int gx = minX.floor(); gx <= maxX.ceil(); gx++) {
      final p1 = toCanvas(gx.toDouble(), minY);
      final p2 = toCanvas(gx.toDouble(), maxY);
      canvas.drawLine(p1, p2, gridPaint);
    }
    for (int gy = minY.floor(); gy <= maxY.ceil(); gy++) {
      final p1 = toCanvas(minX, gy.toDouble());
      final p2 = toCanvas(maxX, gy.toDouble());
      canvas.drawLine(p1, p2, gridPaint);
    }

    // 2. Draw faint ranging circles & anchor markers
    final circlePaint = Paint()
      ..color = Colors.indigo.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final anchorPaint = Paint()..color = Colors.indigo;

    for (final anchor in anchors) {
      final pos = toCanvas(anchor.x, anchor.y);
      final m = latestMeasurements[anchor.bssid];
      if (m != null && m.isSuccess) {
        final calDist = math.max(0.05, m.distanceMeters! - anchor.offsetMeters);
        canvas.drawCircle(pos, calDist * pixelsPerMeter, circlePaint);
      }

      canvas.drawRect(
        Rect.fromCenter(center: pos, width: 12, height: 12),
        anchorPaint,
      );
      _drawLabel(
        canvas,
        '${anchor.name.isNotEmpty ? anchor.name : anchor.bssid}\n'
        '(${anchor.x.toStringAsFixed(1)}, ${anchor.y.toStringAsFixed(1)})',
        pos + const Offset(8, -14),
        Colors.indigo.shade900,
      );
    }

    // 3. Draw position trail
    if (trail.length >= 2) {
      final trailPaint = Paint()
        ..color = Colors.teal.withValues(alpha: 0.5)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      final path = Path();
      final first = toCanvas(trail.first.x, trail.first.y);
      path.moveTo(first.dx, first.dy);
      for (int i = 1; i < trail.length; i++) {
        final pt = toCanvas(trail[i].x, trail[i].y);
        path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, trailPaint);
    }

    // 4. Draw optional ground-truth marker
    if (groundTruthX != null && groundTruthY != null) {
      final gtPos = toCanvas(groundTruthX!, groundTruthY!);
      final gtPaint = Paint()
        ..color = Colors.green
        ..strokeWidth = 2.5;
      canvas.drawLine(gtPos + const Offset(-7, -7), gtPos + const Offset(7, 7), gtPaint);
      canvas.drawLine(gtPos + const Offset(-7, 7), gtPos + const Offset(7, -7), gtPaint);
      _drawLabel(canvas, 'GT', gtPos + const Offset(8, 2), Colors.green.shade800);
    }

    // 5. Draw current localization geometry:
    //    - 3+ anchors: red point
    //    - 2 anchors:  red straight line (+ intersection markers)
    //    - 1 anchor:   red circle (+ radius line & label)
    if (estimate != null) {
      final estPos = toCanvas(estimate!.x, estimate!.y);
      canvas.drawCircle(estPos, 8, Paint()..color = Colors.red);
      canvas.drawCircle(
        estPos,
        8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    } else if (lineLocalization != null) {
      final line = lineLocalization!;
      final p1 = toCanvas(line.startX, line.startY);
      final p2 = toCanvas(line.endX, line.endY);
      final linePaint = Paint()
        ..color = Colors.red
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p1, p2, linePaint);

      final dotFill = Paint()..color = Colors.red;
      final dotBorder = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      if (line.hasIntersections) {
        for (final pt in [p1, p2]) {
          canvas.drawCircle(pt, 6, dotFill);
          canvas.drawCircle(pt, 6, dotBorder);
        }
      } else {
        final mid = toCanvas(line.midX, line.midY);
        canvas.drawCircle(mid, 5, dotFill);
        canvas.drawCircle(mid, 5, dotBorder);
      }
    } else if (circleLocalization != null) {
      final circle = circleLocalization!;
      final center = toCanvas(circle.centerX, circle.centerY);
      final radiusPx = circle.radiusMeters * pixelsPerMeter;

      canvas.drawCircle(
        center,
        radiusPx,
        Paint()..color = Colors.red.withValues(alpha: 0.08),
      );
      canvas.drawCircle(
        center,
        radiusPx,
        Paint()
          ..color = Colors.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8,
      );

      final edge = Offset(center.dx + radiusPx, center.dy);
      canvas.drawLine(
        center,
        edge,
        Paint()
          ..color = Colors.red.withValues(alpha: 0.6)
          ..strokeWidth = 1.5,
      );
      _drawLabel(
        canvas,
        'r = ${circle.radiusMeters.toStringAsFixed(2)} m',
        Offset((center.dx + edge.dx) / 2 - 22, center.dy - 16),
        Colors.red.shade800,
      );
    }

    // 6. Scale bar (1 meter)
    final barStart = Offset(16, size.height - 16);
    final barEnd = Offset(16 + pixelsPerMeter, size.height - 16);
    final scalePaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = 2.5;
    canvas.drawLine(barStart, barEnd, scalePaint);
    _drawLabel(canvas, '1.0 m', barStart + const Offset(0, -16), Colors.black87);
  }

  void _drawLabel(Canvas canvas, String text, Offset offset, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant PositioningMapPainter oldDelegate) => true;
}
