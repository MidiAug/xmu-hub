import 'package:flutter/material.dart';

/// Luxi (鹭汐) brand glyph — open geometric XMU monogram with soaring coral egret,
/// matching [assets/icon/luxi_icon.svg] and the app / tray icons.
class UserCheckIcon extends StatelessWidget {
  const UserCheckIcon({
    super.key,
    required this.size,
    required this.color,
    this.accentColor = const Color(0xFFEB5240),
  });

  final double size;
  final Color color;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _LuxiBrandPainter(color: color, accentColor: accentColor),
    );
  }
}

class _LuxiBrandPainter extends CustomPainter {
  const _LuxiBrandPainter({required this.color, required this.accentColor});

  final Color color;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 512;
    final sw = 48 * s;

    // Back layer: open M / U semicircular bay
    final uPaint = Paint()
      ..color = color.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final uPath = Path()
      ..moveTo(113 * s, 138 * s)
      ..lineTo(113 * s, 296 * s)
      ..arcToPoint(
        Offset(399 * s, 296 * s),
        radius: Radius.circular(143 * s),
        clockwise: false,
      )
      ..lineTo(399 * s, 138 * s);
    canvas.drawPath(uPath, uPaint);

    // Front layer: open 45-degree crossing X diagonals
    final xPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawLine(Offset(113 * s, 138 * s), Offset(309 * s, 334 * s), xPaint);
    canvas.drawLine(Offset(399 * s, 138 * s), Offset(203 * s, 334 * s), xPaint);

    // Top soaring coral egret silhouette
    final birdPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.translate(256 * s, 116 * s);
    canvas.scale(1.22);
    canvas.translate(-256 * s, -126 * s);
    final bird = Path()
      ..moveTo(184 * s, 102 * s)
      ..cubicTo(210 * s, 103 * s, 232 * s, 115 * s, 248 * s, 133 * s)
      ..cubicTo(266 * s, 111 * s, 292 * s, 98 * s, 326 * s, 94 * s)
      ..cubicTo(304 * s, 109 * s, 289 * s, 126 * s, 278 * s, 145 * s)
      ..cubicTo(288 * s, 145 * s, 298 * s, 147 * s, 308 * s, 152 * s)
      ..cubicTo(288 * s, 157 * s, 268 * s, 158 * s, 249 * s, 155 * s)
      ..cubicTo(231 * s, 142 * s, 208 * s, 121 * s, 184 * s, 102 * s)
      ..close();
    canvas.drawPath(bird, birdPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LuxiBrandPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accentColor != accentColor;
}
