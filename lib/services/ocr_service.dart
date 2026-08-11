import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

/// A single recognized line of text and its position in source-image pixel
/// coordinates — used to place an invisible, searchable text layer on top
/// of the page image when exporting a searchable PDF.
class OcrLine {
  final String text;
  final double left;
  final double top;
  final double width;
  final double height;

  const OcrLine({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

/// Result of running OCR on one page image.
class OcrResult {
  final String fullText;
  final List<OcrLine> lines;
  final int imageWidth;
  final int imageHeight;

  const OcrResult({
    required this.fullText,
    required this.lines,
    required this.imageWidth,
    required this.imageHeight,
  });
}

/// On-device text recognition (Google ML Kit, Latin script — covers
/// Indonesian). Same on-device/Play-Services delivery model as the app's
/// existing document scanner: fully offline once the model is downloaded on
/// first use, no data ever leaves the device.
class OcrService {
  /// Recognizes text in [imagePath]. Creates and closes its own recognizer
  /// per call so callers never have to manage its native-resource lifecycle.
  Future<OcrResult> recognizeText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);

      final lines = <OcrLine>[
        for (final block in recognized.blocks)
          for (final line in block.lines)
            OcrLine(
              text: line.text,
              left: line.boundingBox.left,
              top: line.boundingBox.top,
              width: line.boundingBox.width,
              height: line.boundingBox.height,
            ),
      ];

      final bytes = await File(imagePath).readAsBytes();
      final decoded = img.decodeImage(bytes);

      return OcrResult(
        fullText: recognized.text,
        lines: lines,
        imageWidth: decoded?.width ?? 0,
        imageHeight: decoded?.height ?? 0,
      );
    } finally {
      await recognizer.close();
    }
  }
}
