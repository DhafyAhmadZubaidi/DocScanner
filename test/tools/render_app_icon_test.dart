import 'dart:io';
import 'dart:ui' as ui;

import 'package:coba_aplikasi_flutter/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  test('render v2 BrandMark launcher icons', () async {
    await _renderPng(
      painter: const AppLogoMarkPainter(withTile: true),
      size: 1024,
      path: 'assets/icon/app_icon.png',
    );

    await _renderPng(
      painter: const AppLogoMarkPainter(withTile: false, contentScale: 0.64),
      size: 1024,
      path: 'assets/icon/app_icon_foreground.png',
    );

    expect(File('assets/icon/app_icon.png').existsSync(), isTrue);
    expect(File('assets/icon/app_icon_foreground.png').existsSync(), isTrue);
  });
}
