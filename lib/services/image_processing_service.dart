import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// Decodes, rotates clockwise by [angle] degrees, and re-encodes as JPEG.
/// Runs off the UI isolate via [compute] since decode/resize/encode on a
/// full-resolution photo is CPU-heavy enough to freeze the UI otherwise.
Uint8List _rotateImageBytes((Uint8List bytes, int angle) args) {
  var image = img.decodeImage(args.$1);
  if (image == null) throw Exception('Failed to decode image');
  image = img.copyRotate(image, angle: args.$2);
  return img.encodeJpg(image, quality: 90);
}

Uint8List _cropImageBytes(
    (Uint8List bytes, int x, int y, int width, int height) args) {
  var image = img.decodeImage(args.$1);
  if (image == null) throw Exception('Failed to decode image');
  image = img.copyCrop(image, x: args.$2, y: args.$3, width: args.$4, height: args.$5);
  return img.encodeJpg(image, quality: 90);
}

Uint8List _compressImageBytes((Uint8List bytes, int maxDimension, int quality) args) {
  var image = img.decodeImage(args.$1);
  if (image == null) throw Exception('Failed to decode image');
  if (image.width > args.$2 || image.height > args.$2) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? args.$2 : null,
      height: image.height > image.width ? args.$2 : null,
    );
  }
  return img.encodeJpg(image, quality: args.$3);
}

Uint8List _thumbnailImageBytes((Uint8List bytes, int maxSize) args) {
  var image = img.decodeImage(args.$1);
  if (image == null) throw Exception('Failed to decode image');
  image = img.copyResize(
    image,
    width: image.width > image.height ? args.$2 : null,
    height: image.height >= image.width ? args.$2 : null,
  );
  return img.encodeJpg(image, quality: 90);
}

/// Image processing service for document enhancement filters
class ImageProcessingService {
  static const platform = MethodChannel('com.example.coba_aplikasi_flutter/image_processing');

  /// Apply B&W (threshold) filter via Native Kotlin
  Future<String> applyBlackAndWhite(String imagePath) async {
    try {
      debugPrint("Flutter: Mengirim permintaan B&W ke Kotlin...");
      final String? resultPath = await platform.invokeMethod('applyFilter', {
        'path': imagePath,
        'type': 'bw',
      });
      debugPrint("Flutter: Menerima hasil dari Kotlin!");
      return resultPath ?? imagePath;
    } catch (e) {
      debugPrint("Native Error: $e");
      return imagePath;
    }
  }

  /// Apply Magic Color filter via Native Kotlin
  Future<String> applyMagicColor(String imagePath) async {
    try {
      final String? resultPath = await platform.invokeMethod('applyFilter', {
        'path': imagePath,
        'type': 'magic',
      });
      return resultPath ?? imagePath;
    } catch (e) {
      debugPrint("Native Error: $e");
      return imagePath;
    }
  }

  /// Apply Grayscale filter via Native Kotlin
  Future<String> applyGrayscale(String imagePath) async {
    try {
      final String? resultPath = await platform.invokeMethod('applyFilter', {
        'path': imagePath,
        'type': 'gray',
      });
      return resultPath ?? imagePath;
    } catch (e) {
      debugPrint("Native Error: $e");
      return imagePath;
    }
  }

  /// Check if an image was shared to the app via Intent
  Future<String?> getSharedImage() async {
    try {
      final String? path = await platform.invokeMethod('getSharedImage');
      return path;
    } catch (e) {
      debugPrint("Native Error: $e");
      return null;
    }
  }

  /// Check if multiple images were shared to the app via Intent
  Future<List<String>> getSharedImages() async {
    try {
      final List<dynamic>? paths = await platform.invokeMethod('getSharedImages');
      if (paths != null) {
        return paths.cast<String>();
      }
      return [];
    } catch (e) {
      debugPrint("Native Error: $e");
      return [];
    }
  }

  /// Check + clear whether the app was just launched via the "Scan Cepat"
  /// Android App Shortcut, so Home can jump straight into scanning.
  Future<bool> consumeQuickScanFlag() async {
    try {
      final result = await platform.invokeMethod('consumeQuickScanFlag');
      return result == true;
    } catch (e) {
      return false;
    }
  }

  /// Trigger Native ML Kit Document Scanner
  /// Returns list of scanned image paths
  Future<List<String>> scanDocument() async {
    try {
      debugPrint("Flutter: Memulai Native Scanner...");
      final List<dynamic>? results =
          await platform.invokeMethod('scanDocument');

      if (results != null) {
        return results.cast<String>();
      }
      return [];
    } catch (e) {
      debugPrint("Native Scanner Error: $e");
      return [];
    }
  }

  /// Rotate image by 90 degrees clockwise
  Future<String> rotateClockwise(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final encoded = await compute(_rotateImageBytes, (bytes, 90));
    return _writeProcessed(imagePath, encoded, 'rotated');
  }

  /// Crop image to given rectangle
  Future<String> cropImage(
    String imagePath, {
    required int x,
    required int y,
    required int width,
    required int height,
  }) async {
    final bytes = await File(imagePath).readAsBytes();
    final encoded = await compute(_cropImageBytes, (bytes, x, y, width, height));
    return _writeProcessed(imagePath, encoded, 'cropped');
  }

  /// Downscale + recompress an image for lighter PDF/image output.
  /// Only resizes down (never upscales) if the image already fits [maxDimension].
  Future<String> compressForOutput(
    String imagePath, {
    required int maxDimension,
    required int quality,
  }) async {
    final bytes = await File(imagePath).readAsBytes();
    final encoded = await compute(_compressImageBytes, (bytes, maxDimension, quality));
    return _writeProcessed(imagePath, encoded, 'compressed');
  }

  /// Generate a small thumbnail for document cards
  Future<String> generateThumbnail(String imagePath, {int maxSize = 300}) async {
    final bytes = await File(imagePath).readAsBytes();
    final encoded = await compute(_thumbnailImageBytes, (bytes, maxSize));
    return _writeProcessed(imagePath, encoded, 'thumb');
  }

  /// Write already-encoded JPEG bytes alongside the original file
  Future<String> _writeProcessed(
      String originalPath, Uint8List encodedBytes, String suffix) async {
    final dir = File(originalPath).parent.path;
    final baseName =
        originalPath.split(Platform.pathSeparator).last.split('.').first;
    final outputPath = '$dir${Platform.pathSeparator}${baseName}_$suffix.jpg';

    await File(outputPath).writeAsBytes(encodedBytes);
    return outputPath;
  }
}
