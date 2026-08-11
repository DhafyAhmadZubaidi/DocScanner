import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import '../models/compression_level.dart';
import 'file_service.dart';
import 'image_processing_service.dart';
import 'ocr_service.dart';

/// PDF generation service — combines multiple scanned pages into a single PDF
class PdfService {
  final ImageProcessingService _imageService = ImageProcessingService();
  final FileService _fileService = FileService();
  final OcrService _ocrService = OcrService();

  /// Generate a PDF from multiple image paths.
  /// Each image is downscaled/recompressed per [level] before being embedded
  /// so the resulting PDF is light enough to share/upload without a manual
  /// compression step.
  ///
  /// Set [makeSearchable] to run on-device OCR per page and embed an
  /// invisible text layer over the image, so PDF viewers can search/select
  /// the text — the visible page still looks exactly like the scanned photo.
  ///
  /// Returns the path to the generated PDF file
  Future<String> generatePdf({
    required List<String> imagePaths,
    required String documentName,
    String? outputDir,
    CompressionLevel level = CompressionLevel.medium,
    bool showPageNumbers = false,
    String? watermarkText,
    bool makeSearchable = false,
  }) async {
    return _generatePdfInternal(
      imagePaths: imagePaths,
      documentName: documentName,
      outputDir: outputDir,
      maxDimension: level.maxDimension,
      quality: level.quality,
      showPageNumbers: showPageNumbers,
      watermarkText: watermarkText,
      makeSearchable: makeSearchable,
    );
  }

  /// Generate a PDF, iteratively lowering image quality/dimension until the
  /// resulting file is at or under [targetSizeMb] (best effort — stops after
  /// a bounded number of attempts if the target can't be reached).
  Future<String> generatePdfWithSizeTarget({
    required List<String> imagePaths,
    required String documentName,
    required double targetSizeMb,
    String? outputDir,
    bool showPageNumbers = false,
    String? watermarkText,
    bool makeSearchable = false,
  }) async {
    final targetBytes = (targetSizeMb * 1024 * 1024).round();
    int maxDimension = CompressionLevel.large.maxDimension;
    int quality = CompressionLevel.large.quality;

    String path = await _generatePdfInternal(
      imagePaths: imagePaths,
      documentName: documentName,
      outputDir: outputDir,
      maxDimension: maxDimension,
      quality: quality,
      showPageNumbers: showPageNumbers,
      watermarkText: watermarkText,
      makeSearchable: makeSearchable,
    );
    int size = await File(path).length();

    for (int attempt = 0; attempt < 5; attempt++) {
      if (size <= targetBytes || (maxDimension <= 700 && quality <= 35)) break;

      quality = (quality - 12).clamp(35, 100);
      maxDimension = (maxDimension - 250).clamp(700, 3000);

      path = await _generatePdfInternal(
        imagePaths: imagePaths,
        documentName: documentName,
        outputDir: outputDir,
        maxDimension: maxDimension,
        quality: quality,
        showPageNumbers: showPageNumbers,
        watermarkText: watermarkText,
        makeSearchable: makeSearchable,
      );
      size = await File(path).length();
    }

    return path;
  }

  Future<String> _generatePdfInternal({
    required List<String> imagePaths,
    required String documentName,
    required int maxDimension,
    required int quality,
    String? outputDir,
    bool showPageNumbers = false,
    String? watermarkText,
    bool makeSearchable = false,
  }) async {
    final pdf = pw.Document(
      author: 'DocScanner',
      title: documentName,
      creator: 'DocScanner App',
    );

    for (final imagePath in imagePaths) {
      final compressedPath = await _imageService.compressForOutput(
        imagePath,
        maxDimension: maxDimension,
        quality: quality,
      );
      final imageBytes = await File(compressedPath).readAsBytes();
      final image = pw.MemoryImage(imageBytes);

      // OCR runs before pdf.addPage since its build callback is synchronous.
      // A page still exports normally (just not searchable) if OCR fails —
      // never let it block the export.
      List<pw.Widget> textLayer = const [];
      if (makeSearchable) {
        try {
          final ocrResult = await _ocrService.recognizeText(compressedPath);
          textLayer = _buildInvisibleTextLayer(ocrResult, PdfPageFormat.a4);
        } catch (_) {}
      }

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(0),
          build: (pw.Context context) {
            return pw.Stack(
              children: [
                pw.Center(
                  child: pw.Image(
                    image,
                    fit: pw.BoxFit.contain,
                    width: PdfPageFormat.a4.width,
                    height: PdfPageFormat.a4.height,
                  ),
                ),
                ...textLayer,
                if (watermarkText != null && watermarkText.isNotEmpty)
                  pw.Center(
                    child: pw.Transform.rotate(
                      angle: 0.5,
                      child: pw.Opacity(
                        opacity: 0.28,
                        child: pw.Text(
                          watermarkText,
                          style: pw.TextStyle(
                            fontSize: 42,
                            color: PdfColors.grey800,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (showPageNumbers)
                  pw.Positioned(
                    bottom: 14,
                    left: 0,
                    right: 0,
                    child: pw.Center(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          '${context.pageNumber} / ${context.pagesCount}',
                          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
    }

    // Save the PDF — prefer external Downloads so user can find it easily
    await _fileService.ensurePublicStorageAccess();

    String dir;
    if (outputDir != null) {
      dir = outputDir;
    } else {
      // Try saving to Download/DocScanner/PDF on external storage
      final dlDir = Directory('/storage/emulated/0/Download/DocScanner/PDF');
      if (await dlDir.exists() || await dlDir.create(recursive: true).then((_) => true).catchError((_) => false)) {
        dir = dlDir.path;
      } else {
        dir = (await getApplicationDocumentsDirectory()).path;
      }
    }
    final sanitizedName = documentName.replaceAll(RegExp(r'[^\w\s-]'), '_');
    final filePath = p.join(dir, '$sanitizedName.pdf');

    final Uint8List pdfBytes = await pdf.save();
    final file = File(filePath);
    await file.writeAsBytes(pdfBytes);

    return filePath;
  }

  /// Places each recognized line as invisible (alpha-0), selectable text at
  /// its scaled position, matching how the source image is letterboxed by
  /// `BoxFit.contain` onto the A4 page — so text selection roughly lines up
  /// with what's visually on the page.
  List<pw.Widget> _buildInvisibleTextLayer(OcrResult ocr, PdfPageFormat format) {
    if (ocr.imageWidth == 0 || ocr.imageHeight == 0 || ocr.lines.isEmpty) {
      return const [];
    }

    final scale = math.min(
      format.width / ocr.imageWidth,
      format.height / ocr.imageHeight,
    );
    final renderedWidth = ocr.imageWidth * scale;
    final renderedHeight = ocr.imageHeight * scale;
    final offsetX = (format.width - renderedWidth) / 2;
    final offsetY = (format.height - renderedHeight) / 2;

    return [
      for (final line in ocr.lines)
        pw.Positioned(
          left: offsetX + line.left * scale,
          top: offsetY + line.top * scale,
          child: pw.SizedBox(
            width: line.width * scale,
            height: line.height * scale,
            child: pw.Text(
              line.text,
              style: pw.TextStyle(
                fontSize: line.height * scale * 0.8,
                color: const PdfColor(0, 0, 0, 0),
              ),
            ),
          ),
        ),
    ];
  }

  /// Generate a PDF from a single image (quick save)
  Future<String> generateSinglePagePdf({
    required String imagePath,
    required String documentName,
    CompressionLevel level = CompressionLevel.medium,
  }) async {
    return generatePdf(
      imagePaths: [imagePath],
      documentName: documentName,
      level: level,
    );
  }

  /// Re-rasterize and recompress an already-saved PDF at [pdfPath], overwriting
  /// it in place. Set [targetSizeMb] to iteratively hit a size budget instead
  /// of a fixed [level]. Returns the file size in bytes before and after.
  Future<({int before, int after})> recompressExistingPdf(
    String pdfPath, {
    CompressionLevel level = CompressionLevel.medium,
    double? targetSizeMb,
  }) async {
    final originalFile = File(pdfPath);
    final beforeSize = await originalFile.length();
    final pdfBytes = await originalFile.readAsBytes();

    final tempDir = await getTemporaryDirectory();
    final pageImagePaths = <String>[];
    var pageIndex = 0;
    await for (final page in Printing.raster(pdfBytes, dpi: 150)) {
      final pngBytes = await page.toPng();
      final tempPath = p.join(
        tempDir.path,
        'recompress_${DateTime.now().millisecondsSinceEpoch}_$pageIndex.png',
      );
      await File(tempPath).writeAsBytes(pngBytes);
      pageImagePaths.add(tempPath);
      pageIndex++;
    }

    try {
      if (targetSizeMb != null) {
        await generatePdfWithSizeTarget(
          imagePaths: pageImagePaths,
          documentName: p.basenameWithoutExtension(pdfPath),
          outputDir: p.dirname(pdfPath),
          targetSizeMb: targetSizeMb,
        );
      } else {
        await generatePdf(
          imagePaths: pageImagePaths,
          documentName: p.basenameWithoutExtension(pdfPath),
          outputDir: p.dirname(pdfPath),
          level: level,
        );
      }
    } finally {
      for (final path in pageImagePaths) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
    }

    final afterSize = await File(pdfPath).length();
    return (before: beforeSize, after: afterSize);
  }
}
