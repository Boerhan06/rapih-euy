import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Flutter port of `src/BackgroundGraphics.tsx`:
/// Soft Matcha-white diagonal gradient, 28px graph paper grid, and
/// claymorphic white/sage cutout geometric graphics with dual-layer soft shadows.
class BackgroundGraphics extends StatelessWidget {
  const BackgroundGraphics({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: ClipRect(
            child: CustomPaint(
              painter: _BackgroundGraphicsPainter(),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}

class _BackgroundGraphicsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // 1. Soft diagonal gradient: from-[#E3EED4]/50 via-[#F3F7EE] to-[#E3EED4]/40
    final bgRect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFEDF4E5), // blended #E3EED4/50 over white
          Color(0xFFF3F7EE),
          Color(0xFFEFF5E8), // blended #E3EED4/40 over white
        ],
        stops: [0.0, 0.5, 1.0],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, bgPaint);

    // 2. Base Graph Paper Grid (28px x 28px, rgba(55, 85, 52, 0.08) * 0.60)
    final gridPaint = Paint()
      ..color = const Color(0xFF375534).withValues(alpha: 0.05)
      ..strokeWidth = 1.0;

    const double gridStep = 28.0;
    for (double x = 0; x <= size.width; x += gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += gridStep) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // 3. Left-Side Design Graphic Elements (viewBox 0 0 320 1024, xMinYMid meet)
    final leftMaxW = math.min(460.0, size.width * 0.5);
    final leftScale = math.min(leftMaxW / 320.0, size.height / 1024.0);
    final leftDy = (size.height - 1024.0 * leftScale) * 0.5;

    canvas.save();
    canvas.translate(0, leftDy);
    canvas.scale(leftScale, leftScale);
    _paintLeftElements(canvas);
    canvas.restore();

    // 4. Right-Side Design Graphic Elements (viewBox 256 0 320 1024, xMaxYMid meet)
    final rightMaxW = math.min(460.0, size.width * 0.5);
    final rightScale = math.min(rightMaxW / 320.0, size.height / 1024.0);
    final rightDy = (size.height - 1024.0 * rightScale) * 0.5;
    final rightDx = size.width - 576.0 * rightScale;

    canvas.save();
    canvas.translate(rightDx, rightDy);
    canvas.scale(rightScale, rightScale);
    _paintRightElements(canvas);
    canvas.restore();
  }

  void _drawStrokedPathWithShadow(
    Canvas canvas,
    Path path, {
    required double strokeWidth,
    Color color = Colors.white,
    StrokeCap strokeCap = StrokeCap.butt,
    StrokeJoin strokeJoin = StrokeJoin.miter,
    bool clayShadow = false,
  }) {
    final shadow1 = Paint()
      ..color = const Color(0xFF0F2A1D).withValues(alpha: clayShadow ? 0.16 : 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = strokeCap
      ..strokeJoin = strokeJoin
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, clayShadow ? 9.0 : 7.0);

    final shadow2 = Paint()
      ..color = const Color(0xFF375534).withValues(alpha: clayShadow ? 0.10 : 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = strokeCap
      ..strokeJoin = strokeJoin
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, clayShadow ? 3.0 : 2.0);

    canvas.save();
    canvas.translate(clayShadow ? 4.0 : 3.0, clayShadow ? 12.0 : 9.0);
    canvas.drawPath(path, shadow1);
    canvas.restore();

    canvas.save();
    canvas.translate(0.0, clayShadow ? 3.0 : 2.0);
    canvas.drawPath(path, shadow2);
    canvas.restore();

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = strokeCap
      ..strokeJoin = strokeJoin;
    canvas.drawPath(path, strokePaint);
  }

  void _drawFilledPathWithShadow(
    Canvas canvas,
    Path path, {
    required Color color,
    bool subtle = false,
  }) {
    if (subtle) {
      final sPaint = Paint()
        ..color = const Color(0xFF375534).withValues(alpha: 0.12)
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
      canvas.save();
      canvas.translate(2.0, 5.0);
      canvas.drawPath(path, sPaint);
      canvas.restore();
    } else {
      final s1 = Paint()
        ..color = const Color(0xFF0F2A1D).withValues(alpha: 0.16)
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9.0);
      final s2 = Paint()
        ..color = const Color(0xFF375534).withValues(alpha: 0.10)
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);

      canvas.save();
      canvas.translate(4.0, 12.0);
      canvas.drawPath(path, s1);
      canvas.restore();

      canvas.save();
      canvas.translate(0.0, 3.0);
      canvas.drawPath(path, s2);
      canvas.restore();
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  void _paintLeftElements(Canvas canvas) {
    // Middle-Left: Vertical Stack of 4 Cross Marks (X X X X)
    const crossYs = [368.0, 412.0, 456.0, 500.0];
    final crossesPath = Path();
    for (final yPos in crossYs) {
      crossesPath
        ..moveTo(38, yPos - 12)
        ..lineTo(62, yPos + 12)
        ..moveTo(62, yPos - 12)
        ..lineTo(38, yPos + 12);
    }
    _drawStrokedPathWithShadow(
      canvas,
      crossesPath,
      strokeWidth: 5.5,
      strokeCap: StrokeCap.round,
    );

    // Bottom-Left: Concentric 3 Circular Arches (center 0, 930; r=188, 142, 96)
    final archesPath = Path();
    for (final r in const [188.0, 142.0, 96.0]) {
      archesPath.addArc(
        Rect.fromCircle(center: const Offset(0, 930), radius: r),
        -math.pi / 2,
        math.pi / 2,
      );
    }
    _drawStrokedPathWithShadow(
      canvas,
      archesPath,
      strokeWidth: 13,
      clayShadow: true,
    );

    // Bottom-Left: Small Floating Circular Ring (cx=236, cy=960, r=15)
    final smallRingPath = Path()
      ..addOval(Rect.fromCircle(center: const Offset(236, 960), radius: 15));
    _drawStrokedPathWithShadow(
      canvas,
      smallRingPath,
      strokeWidth: 5,
    );
  }

  void _paintRightElements(Canvas canvas) {
    // Top-Right: L-Frame Corner Outline (M 400 0 L 400 180 L 576 180)
    final lFramePath = Path()
      ..moveTo(400, 0)
      ..lineTo(400, 180)
      ..lineTo(576, 180);
    _drawStrokedPathWithShadow(
      canvas,
      lFramePath,
      strokeWidth: 13,
      strokeJoin: StrokeJoin.miter,
      clayShadow: true,
    );

    // Top-Right: Sage Accent Bar (430, 166, 146x34, rx=3, #AEC3B0)
    final topBarPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(430, 166, 146, 34),
          const Radius.circular(3),
        ),
      );
    _drawFilledPathWithShadow(
      canvas,
      topBarPath,
      color: const Color(0xFFAEC3B0),
    );

    // Top-Right: Corner Dot Matrix Cluster
    final topDotsPath = Path();
    const topXs = [374.0, 392.0, 410.0, 428.0, 446.0];
    const topYs = [72.0, 90.0, 108.0, 126.0, 144.0, 162.0, 180.0, 198.0, 216.0];
    for (final x in topXs) {
      for (final y in topYs) {
        if (x < 400 && y > 180) continue;
        topDotsPath.addOval(Rect.fromCircle(center: Offset(x, y), radius: 3.5));
      }
    }
    _drawFilledPathWithShadow(
      canvas,
      topDotsPath,
      color: Colors.white,
      subtle: true,
    );

    // Middle-Right: Solid White Semicircular Disc (cx=576, cy=465, r=76)
    final midDiscPath = Path()
      ..addOval(Rect.fromCircle(center: const Offset(576, 465), radius: 76));
    _drawFilledPathWithShadow(
      canvas,
      midDiscPath,
      color: Colors.white,
    );

    // Bottom-Right: Two Vertical Sage Bar Blocks
    final shortBarPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(354, 935, 36, 75),
          const Radius.circular(3),
        ),
      );
    _drawFilledPathWithShadow(
      canvas,
      shortBarPath,
      color: const Color(0xFFAEC3B0),
    );

    final tallBarPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(408, 870, 34, 140),
          const Radius.circular(3),
        ),
      );
    _drawFilledPathWithShadow(
      canvas,
      tallBarPath,
      color: const Color(0xFF6B9071),
    );

    // Bottom-Right: Dense Dot Matrix Panel (5 columns x 19 rows)
    final botDotsPath = Path();
    const botXs = [506.0, 524.0, 542.0, 560.0, 576.0];
    for (final x in botXs) {
      for (var i = 0; i < 19; i++) {
        final y = 660.0 + i * 19.0;
        botDotsPath.addOval(Rect.fromCircle(center: Offset(x, y), radius: 3.5));
      }
    }
    _drawFilledPathWithShadow(
      canvas,
      botDotsPath,
      color: Colors.white,
      subtle: true,
    );
  }

  @override
  bool shouldRepaint(covariant _BackgroundGraphicsPainter oldDelegate) => false;
}
