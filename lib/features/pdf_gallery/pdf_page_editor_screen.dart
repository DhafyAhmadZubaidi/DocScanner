import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import '../../config/app_theme.dart';
import '../../services/pdf_service.dart';
import '../../services/settings_service.dart';
import '../../widgets/reorderable_image_grid.dart';

/// Lets the user reorder or delete pages of an already-generated PDF and
/// regenerate it in place — without having to re-scan from scratch.
/// Pops with `true` if the PDF was changed, so the caller can refresh.
class PdfPageEditorScreen extends StatefulWidget {
  final String pdfPath;
  const PdfPageEditorScreen({super.key, required this.pdfPath});

  @override
  State<PdfPageEditorScreen> createState() => _PdfPageEditorScreenState();
}

class _PdfPageEditorScreenState extends State<PdfPageEditorScreen> {
  final PdfService _pdfService = PdfService();
  final SettingsService _settingsService = SettingsService();

  List<String> _pagePaths = [];
  bool _isLoading = true;
  bool _isSaving = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _rasterizePages();
  }

  @override
  void dispose() {
    // Clean up any temp rasterized pages that never got saved into the PDF.
    for (final path in _pagePaths) {
      try {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _rasterizePages() async {
    try {
      final bytes = await File(widget.pdfPath).readAsBytes();
      final tempDir = await getTemporaryDirectory();
      final paths = <String>[];
      var index = 0;
      await for (final page in Printing.raster(bytes, dpi: 150)) {
        final pngBytes = await page.toPng();
        final tempPath = p.join(
          tempDir.path,
          'pdfedit_${DateTime.now().millisecondsSinceEpoch}_$index.png',
        );
        await File(tempPath).writeAsBytes(pngBytes);
        paths.add(tempPath);
        index++;
      }
      if (!mounted) return;
      setState(() {
        _pagePaths = paths;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuka halaman PDF: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _pagePaths.removeAt(oldIndex);
      _pagePaths.insert(newIndex, item);
      _changed = true;
    });
  }

  Future<void> _deletePage(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
        title: const Text('Hapus Halaman?'),
        content: const Text('Halaman ini akan dihapus dari PDF setelah kamu simpan perubahan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _pagePaths.removeAt(index);
      _changed = true;
    });
  }

  Future<void> _saveChanges() async {
    if (_pagePaths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF butuh minimal 1 halaman')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final settings = await _settingsService.loadSettings();
      if (settings.useCustomSizeTarget) {
        await _pdfService.generatePdfWithSizeTarget(
          imagePaths: _pagePaths,
          documentName: p.basenameWithoutExtension(widget.pdfPath),
          outputDir: p.dirname(widget.pdfPath),
          targetSizeMb: settings.targetSizeMb,
          showPageNumbers: settings.showPageNumbers,
          watermarkText: settings.watermarkText,
        );
      } else {
        await _pdfService.generatePdf(
          imagePaths: _pagePaths,
          documentName: p.basenameWithoutExtension(widget.pdfPath),
          outputDir: p.dirname(widget.pdfPath),
          level: settings.compressionLevel,
          showPageNumbers: settings.showPageNumbers,
          watermarkText: settings.watermarkText,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Perubahan PDF tersimpan'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _handleBack() async {
    if (!_changed) {
      Navigator.pop(context, false);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
        title: const Text('Buang Perubahan?'),
        content: const Text('Perubahan urutan/hapus halaman belum disimpan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Buang'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: AppColors.surfaceDark,
          foregroundColor: Colors.white,
          leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: _handleBack),
          title: Text('Edit Halaman • ${_pagePaths.length} hal'),
          actions: [
            TextButton(
              onPressed: (_isSaving || _pagePaths.isEmpty) ? null : _saveChanges,
              child: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Simpan', style: TextStyle(color: AppColors.secondary, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator(color: AppColors.secondary))
            : _pagePaths.isEmpty
                ? const Center(
                    child: Text('Tidak ada halaman', style: TextStyle(color: Colors.white70)),
                  )
                : ReorderableImageGrid(
                    imagePaths: _pagePaths,
                    onTap: (_) {},
                    onReorder: _onReorder,
                    onLongPressItem: _deletePage,
                  ),
      ),
    );
  }
}
