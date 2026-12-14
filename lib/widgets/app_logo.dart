import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// Canonical DocScanner v2 BrandMark ported verbatim from `sys-design/src/kit/Brand.tsx`.
/// Base `#1C1917` rounded square (`rx = 9.5/30`), 4 white rounded L-brackets (`stroke = 1.6/30`),
/// and centered horizontal Terracotta scan bar (`#C1502E`, `x = 8/30, y = 14.2/30, w = 14/30, h = 1.6/30`).
class BrandMark extends StatelessWidget {
  final double size;
  final bool withTile;
  final double scanProgress;
  final double contentScale;

  static const double restScanProgress = 0.5;

  const BrandMark({
    super.key,
    this.size = 30,
    this.withTile = true,
    this.scanProgress = restScanProgress,
    this.contentScale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: AppLogoMarkPainter(
        withTile: withTile,
        scanProgress: scanProgress,
        contentScale: contentScale,
      ),
    );
  }
}

/// Backward-compatible alias used by splash screen and launcher icon renderer.
class AppLogoMark extends BrandMark {
  static const double restScanProgress = BrandMark.restScanProgress;

  const AppLogoMark({
    super.key,
    required super.size,
    super.withTile = true,
    super.scanProgress = restScanProgress,
    super.contentScale = 1.0,
  });
}

class AppLogoMarkPainter extends CustomPainter {
  final bool withTile;
  final double scanProgress;
  final double contentScale;

  const AppLogoMarkPainter({
    this.withTile = true,
    this.scanProgress = BrandMark.restScanProgress,
    this.contentScale = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final unit = s / 30.0;

    if (withTile) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(9.5 * unit),
        ),
        Paint()..color = AppColors.ink,
      );
    }

    if (contentScale != 1.0) {
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(contentScale);
      canvas.translate(-size.width / 2, -size.height / 2);
    }

    // 4 white rounded L-brackets matching Brand.tsx 30x30 coordinate grid
    final inset = 6.6 * unit;
    final leg = 4.6 * unit;
    final cornerR = 1.6 * unit;
    final w = size.width;
    final h = size.height;

    final bracketPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final brackets = Path()
      // Top-left
      ..moveTo(inset, inset + leg)
      ..lineTo(inset, inset + cornerR)
      ..quadraticBezierTo(inset, inset, inset + cornerR, inset)
      ..lineTo(inset + leg, inset)
      // Top-right
      ..moveTo(w - inset - leg, inset)
      ..lineTo(w - inset - cornerR, inset)
      ..quadraticBezierTo(w - inset, inset, w - inset, inset + cornerR)
      ..lineTo(w - inset, inset + leg)
      // Bottom-right
      ..moveTo(w - inset, h - inset - leg)
      ..lineTo(w - inset, h - inset - cornerR)
      ..quadraticBezierTo(w - inset, h - inset, w - inset - cornerR, h - inset)
      ..lineTo(w - inset - leg, h - inset)
      // Bottom-left
      ..moveTo(inset + leg, h - inset)
      ..lineTo(inset + cornerR, h - inset)
      ..quadraticBezierTo(inset, h - inset, inset, h - inset - cornerR)
      ..lineTo(inset, h - inset - leg);

    canvas.drawPath(brackets, bracketPaint);

    // Centered horizontal Terracotta scan bar (x=8/30, y=14.2/30 at rest, w=14/30, h=1.6/30, rx=0.8/30)
    final barW = 14.0 * unit;
    final barH = 1.6 * unit;
    final barX = 8.0 * unit;
    final minY = 9.0 * unit;
    final maxY = 19.4 * unit;
    final barY = minY + (maxY - minY) * scanProgress.clamp(0.0, 1.0);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(barX, barY, barW, barH),
        Radius.circular(0.8 * unit),
      ),
      Paint()..color = AppColors.coral,
    );

    if (contentScale != 1.0) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(AppLogoMarkPainter oldDelegate) =>
      oldDelegate.withTile != withTile ||
      oldDelegate.scanProgress != scanProgress ||
      oldDelegate.contentScale != contentScale;
}

class AppWordmark extends StatelessWidget {
  final double fontSize;
  final Color color;

  const AppWordmark({
    super.key,
    this.fontSize = 19,
    this.color = AppColors.ink,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      'DocScanner',
      style: AppTheme.jakarta(
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
  }
}
