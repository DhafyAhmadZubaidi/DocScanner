import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:coba_aplikasi_flutter/widgets/app_logo.dart';

/// Bukan unit test biasa — generator asset. Merender AppLogoMarkPainter ke
/// PNG untuk flutter_launcher_icons. Jalankan manual:
///   flutter test test/tools/render_app_icon_test.dart
/// lalu:
///   dart run flutter_launcher_icons
Future<void> _renderPng({
  required AppLogoMarkPainter painter,
  required int size,
  required String path,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  painter.paint(canvas, Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  test('render icon launcher dari AppLogoMarkPainter', () async {
    // Icon utama: tile navy penuh.
    await _renderPng(
      painter: const AppLogoMarkPainter(withTile: true),
      size: 1024,
      path: 'assets/icon/app_icon.png',
    );

    // Adaptive foreground: transparan, konten di safe-zone (~60%).
    await _renderPng(
      painter: const AppLogoMarkPainter(withTile: false, contentScale: 0.6),
      size: 1024,
      path: 'assets/icon/app_icon_foreground.png',
    );

    expect(File('assets/icon/app_icon.png').existsSync(), isTrue);
    expect(File('assets/icon/app_icon_foreground.png').existsSync(), isTrue);
  });
}
