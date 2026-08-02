import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../config/app_theme.dart';

/// Logo DocScanner — mark geometris flat, digambar penuh lewat CustomPainter
/// (tanpa asset gambar). Komposisi: tile navy rounded-square, empat bracket
/// sudut scan, lembar dokumen dengan lipatan sand, dan bar scan teal.
///
/// Painter yang sama dipakai untuk splash, header Home, dan generate icon
/// launcher (lihat `test/tools/render_app_icon_test.dart`).
class AppLogoMark extends StatelessWidget {
  final double size;

  /// Gambar tile navy di belakang. `false` untuk adaptive icon foreground
  /// (background disuplai oleh launcher).
  final bool withTile;

  /// Posisi bar scan, 0 (atas lembar) — 1 (bawah lembar).
  /// Default [restScanProgress] untuk tampilan statis.
  final double scanProgress;

  /// Skala konten terhadap tile (safe-zone adaptive icon butuh ~0.6).
  final double contentScale;

  static const double restScanProgress = 0.62;

  const AppLogoMark({
    super.key,
    required this.size,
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

class AppLogoMarkPainter extends CustomPainter {
  final bool withTile;
  final double scanProgress;
  final double contentScale;

  const AppLogoMarkPainter({
    this.withTile = true,
    this.scanProgress = AppLogoMark.restScanProgress,
    this.contentScale = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;

    if (withTile) {
      final tilePaint = Paint()..color = AppColors.primary;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(s * 0.24),
        ),
        tilePaint,
      );
    }

    // Skala konten di sekitar pusat (untuk safe-zone adaptive icon).
    if (contentScale != 1.0) {
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(contentScale);
      canvas.translate(-size.width / 2, -size.height / 2);
    }

    // ── Lembar dokumen dengan lipatan sudut kanan-atas ──
    final left = s * 0.31;
    final top = s * 0.26;
    final right = s * 0.69;
    final bottom = s * 0.74;
    final fold = s * 0.13;
    final r = s * 0.045;

    final sheet = Path()
      ..moveTo(left + r, top)
      ..lineTo(right - fold, top)
      ..lineTo(right, top + fold)
      ..lineTo(right, bottom - r)
      ..arcToPoint(Offset(right - r, bottom), radius: Radius.circular(r))
      ..lineTo(left + r, bottom)
      ..arcToPoint(Offset(left, bottom - r), radius: Radius.circular(r))
      ..lineTo(left, top + r)
      ..arcToPoint(Offset(left + r, top), radius: Radius.circular(r))
      ..close();
    canvas.drawPath(sheet, Paint()..color = Colors.white);

    // Flap lipatan (sand).
    final flap = Path()
      ..moveTo(right - fold, top)
      ..lineTo(right - fold, top + fold)
      ..lineTo(right, top + fold)
      ..close();
    canvas.drawPath(flap, Paint()..color = AppColors.accent1);

    // ── Bar scan teal, sedikit lebih lebar dari lembar ──
    final scanY = top +
        s * 0.06 +
        (bottom - top - s * 0.12) * scanProgress.clamp(0.0, 1.0);
    final barH = s * 0.06;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(s * 0.25, scanY - barH / 2, s * 0.75, scanY + barH / 2),
        Radius.circular(barH),
      ),
      Paint()..color = AppColors.secondary,
    );

    // ── Empat bracket sudut scan ──
    final inset = s * 0.14;
    final leg = s * 0.15;
    final bracketPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.055
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    final brackets = Path()
      // kiri-atas
      ..moveTo(inset, inset + leg)
      ..lineTo(inset, inset)
      ..lineTo(inset + leg, inset)
      // kanan-atas
      ..moveTo(w - inset - leg, inset)
      ..lineTo(w - inset, inset)
      ..lineTo(w - inset, inset + leg)
      // kanan-bawah
      ..moveTo(w - inset, h - inset - leg)
      ..lineTo(w - inset, h - inset)
      ..lineTo(w - inset - leg, h - inset)
      // kiri-bawah
      ..moveTo(inset + leg, h - inset)
      ..lineTo(inset, h - inset)
      ..lineTo(inset, h - inset - leg);
    canvas.drawPath(brackets, bracketPaint);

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

/// Wordmark "DocScanner" — Nunito w800, warna mengikuti konteks.
class AppWordmark extends StatelessWidget {
  final double fontSize;
  final Color color;

  const AppWordmark({
    super.key,
    this.fontSize = 24,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      'DocScanner',
      style: GoogleFonts.nunito(
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: color,
      ),
    );
  }
}
