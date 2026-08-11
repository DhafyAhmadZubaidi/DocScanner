import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../../config/app_theme.dart';
import '../../config/app_routes.dart';
import '../../models/scan_document.dart';
import '../../models/scan_page.dart';
import '../../services/file_service.dart';
import '../../services/image_processing_service.dart';
import '../../services/ocr_service.dart';
import '../../services/pdf_service.dart';
import '../../services/settings_service.dart';
import '../../models/app_settings.dart';
import '../../widgets/filter_chip_bar.dart';
import '../../widgets/pdf_name_dialog.dart';
import '../../widgets/reorderable_image_grid.dart';
import 'package:path/path.dart' as p;

/// Editor screen — filters, rotation, batch page management
class EditorScreen extends StatefulWidget {
  final List<String> imagePaths;

  /// True when [imagePaths] already went through Google's ML Kit document
  /// scanner (which has its own crop/filter/clean editing step). In that
  /// case the redundant Rotate/Crop/Filter tools here are hidden — only
  /// Tanda Tangan (our unique feature) and Save stay visible. Images that
  /// arrive via share/import (never edited) still get the full toolbar.
  final bool fromScan;

  /// Set when opening an already-saved document from Home to view/edit it.
  /// Page deletions persist straight back into this document (delete the
  /// file + update documents.json) instead of only changing local state,
  /// and leaving without changes won't show a "discard scan" warning since
  /// nothing new was scanned. [pageIds] must be the same length/order as
  /// [imagePaths] so deletions know which saved page to remove.
  final String? documentId;
  final List<String>? pageIds;

  const EditorScreen({
    super.key,
    required this.imagePaths,
    this.fromScan = false,
    this.documentId,
    this.pageIds,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final ImageProcessingService _imageService = ImageProcessingService();
  final PdfService _pdfService = PdfService();
  final FileService _fileService = FileService();
  final OcrService _ocrService = OcrService();
  final SettingsService _settingsService = SettingsService();
  AppSettings _settings = const AppSettings();

  late List<String> _currentPaths;
  List<String>? _pageIds; // kept in lockstep with _currentPaths when editing an existing document
  int _currentPageIndex = 0;
  String _selectedFilter = 'Original';
  bool _isProcessing = false;
  bool _isGridMode = false;
  bool _isSelectMode = false;
  final Set<int> _selectedIndices = {};
  final Map<int, Map<String, String>> _filterCache = {};

  final List<String> _filters = ['Original', 'B&W', 'Magic', 'Grayscale'];

  @override
  void initState() {
    super.initState();
    _currentPaths = List.from(widget.imagePaths);
    _pageIds = widget.pageIds == null ? null : List.from(widget.pageIds!);
    // Default to grid mode when there are multiple pages
    if (_currentPaths.length > 1) {
      _isGridMode = true;
    }
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await _settingsService.loadSettings();
    if (!mounted) return;
    setState(() => _settings = settings);
  }

  @override
  void dispose() {
    _cleanupUnusedFilterCache();
    super.dispose();
  }

  /// Delete filter-preview variants the user tried but didn't end up keeping
  /// on each page, so they don't pile up as junk once the editor closes.
  void _cleanupUnusedFilterCache() {
    for (final entry in _filterCache.entries) {
      final pageIndex = entry.key;
      final activePath =
          pageIndex < _currentPaths.length ? _currentPaths[pageIndex] : null;
      for (final cachedPath in entry.value.values) {
        if (cachedPath == activePath) continue;
        try {
          final file = File(cachedPath);
          if (file.existsSync()) file.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _applyFilter(String filter) async {
    if (filter == _selectedFilter) return;

    setState(() {
      _selectedFilter = filter;
      _isProcessing = true;
    });

    try {
      String resultPath;

      // Check cache first
      final pageCache = _filterCache[_currentPageIndex] ?? {};
      if (pageCache.containsKey(filter)) {
        resultPath = pageCache[filter]!;
      } else {
        final originalPath = widget.imagePaths[_currentPageIndex];

        switch (filter) {
          case 'B&W':
            resultPath = await _imageService.applyBlackAndWhite(originalPath);
            break;
          case 'Magic':
            resultPath = await _imageService.applyMagicColor(originalPath);
            break;
          case 'Grayscale':
            resultPath = await _imageService.applyGrayscale(originalPath);
            break;
          default:
            resultPath = originalPath;
        }

        pageCache[filter] = resultPath;
        _filterCache[_currentPageIndex] = pageCache;
      }

      setState(() {
        _currentPaths[_currentPageIndex] = resultPath;
        _isProcessing = false;
      });
    } catch (e) {
      debugPrint('Filter error: $e');
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _rotateCurrentPage() async {
    setState(() => _isProcessing = true);
    try {
      final rotated = await _imageService.rotateClockwise(
        _currentPaths[_currentPageIndex],
      );
      setState(() {
        _currentPaths[_currentPageIndex] = rotated;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() => _isProcessing = false);
    }
  }

  /// Shared confirmation dialog for deleting 1+ pages, worded depending on
  /// whether they're already-saved document pages or unsaved scan output.
  Future<bool> _confirmDeletePages(int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
        title: const Text('Hapus Halaman?'),
        content: Text(
          widget.documentId != null
              ? (count > 1
                  ? '$count halaman terpilih akan dihapus permanen dari dokumen.'
                  : 'Halaman ini akan dihapus permanen dari dokumen.')
              : (count > 1
                  ? '$count halaman terpilih akan dibuang dari hasil scan saat ini.'
                  : 'Halaman ini akan dibuang dari hasil scan saat ini.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _deleteCurrentPage() => _deletePageAt(_currentPageIndex);

  Future<void> _deletePageAt(int index) async {
    if (widget.documentId == null && _currentPaths.length <= 1) {
      // Fresh scan/import, nothing persisted yet — just leave.
      Navigator.pop(context);
      return;
    }
    if (!await _confirmDeletePages(1)) return;
    await _deletePagesFromDocument([index]);
  }

  Future<void> _deleteSelectedPages() async {
    if (_selectedIndices.isEmpty) return;
    final indices = _selectedIndices.toList();
    if (!await _confirmDeletePages(indices.length)) return;

    setState(() {
      _isSelectMode = false;
      _selectedIndices.clear();
    });
    await _deletePagesFromDocument(indices);
  }

  /// Removes the pages at [indices] from local state and, when editing an
  /// already-saved document ([EditorScreen.documentId] set), deletes the
  /// underlying files and persists the removal to documents.json too.
  Future<void> _deletePagesFromDocument(List<int> indices) async {
    final sortedIndices = indices.toList()..sort();
    setState(() => _isProcessing = true);

    if (widget.documentId != null && _pageIds != null) {
      final idsToRemove = sortedIndices.map((i) => _pageIds![i]).toSet();
      final documents = await _fileService.loadDocuments();
      final docIndex = documents.indexWhere((d) => d.id == widget.documentId);
      if (docIndex != -1) {
        final doc = documents[docIndex];
        final pagesToDelete =
            doc.pages.where((p) => idsToRemove.contains(p.id)).toList();
        doc.pages.removeWhere((p) => idsToRemove.contains(p.id));
        doc.updatedAt = DateTime.now();

        for (final page in pagesToDelete) {
          try {
            final file = File(page.imagePath);
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }

        if (doc.pages.isEmpty) {
          await _fileService.deleteDocument(doc.id);
          documents.removeAt(docIndex);
        }
        await _fileService.saveDocuments(documents);
      }
    }

    if (!mounted) return;

    setState(() {
      for (final i in sortedIndices.reversed) {
        _currentPaths.removeAt(i);
        _pageIds?.removeAt(i);
      }
      if (_currentPageIndex >= _currentPaths.length) {
        _currentPageIndex = _currentPaths.isEmpty ? 0 : _currentPaths.length - 1;
      }
      _isProcessing = false;
    });

    if (_currentPaths.isEmpty && mounted) {
      Navigator.pop(context);
    }
  }

  /// Per-item action menu shown on long-press of a grid tile — lets the
  /// user delete/move/share/select a page without opening single-page view.
  void _showPageOptions(int index) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                'Halaman ${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(color: Colors.white12, height: 1),
              ListTile(
                leading: const Icon(Icons.check_circle_outline_rounded, color: AppColors.accent2),
                title: const Text('Pilih', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  _enterSelectMode(index);
                },
              ),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded, color: AppColors.secondary),
                title: const Text('Ekstrak Teks', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  _extractText(index);
                },
              ),
              if (widget.documentId != null)
                ListTile(
                  leading: const Icon(Icons.swap_horiz_rounded, color: AppColors.primaryLight),
                  title: const Text('Pindah ke Grup Lain', style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _movePageToGroup(index);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.share_rounded, color: AppColors.secondary),
                title: const Text('Bagikan', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  _sharePage(index);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                title: const Text('Hapus', style: TextStyle(color: AppColors.error)),
                onTap: () {
                  Navigator.pop(ctx);
                  _deletePageAt(index);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Runs on-device OCR on the page at [index] and shows the recognized
  /// text in a copyable dialog. Never blocks the editor if recognition
  /// fails or finds nothing — just reports it.
  Future<void> _extractText(int index) async {
    setState(() => _isProcessing = true);
    try {
      final result = await _ocrService.recognizeText(_currentPaths[index]);
      if (!mounted) return;
      setState(() => _isProcessing = false);

      if (result.fullText.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tidak ada teks terdeteksi di halaman ini')),
        );
        return;
      }

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
          title: const Text('Teks Terdeteksi'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(result.fullText),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
            ElevatedButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: result.fullText));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Teks disalin ke clipboard')),
                );
              },
              child: const Text('Salin'),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('OCR error: $e');
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengekstrak teks: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _sharePage(int index) async {
    final path = _currentPaths[index];
    if (!File(path).existsSync()) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)]),
    );
  }

  /// Moves a single page out of the current document into another existing
  /// (or brand-new) document group — copies the file into the target
  /// document's folder, removes it from this one, and persists both sides.
  Future<void> _movePageToGroup(int index) async {
    if (widget.documentId == null || _pageIds == null) return;

    final documents = await _fileService.loadDocuments();
    final otherDocs = documents.where((d) => d.id != widget.documentId).toList();

    if (!mounted) return;
    final selectedDocId = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
        title: const Text('Pindahkan ke Grup Mana?'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.create_new_folder_rounded, color: AppColors.primary),
                title: const Text('➕ Buat Grup Baru', style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, 'NEW'),
              ),
              const Divider(),
              if (otherDocs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Belum ada grup lain'),
                ),
              ...otherDocs.map((doc) => ListTile(
                    leading: const Icon(Icons.folder_rounded, color: AppColors.secondary),
                    title: Text(doc.name),
                    subtitle: Text('${doc.pages.length} halaman'),
                    onTap: () => Navigator.pop(ctx, doc.id),
                  )),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Batal'),
          ),
        ],
      ),
    );

    if (selectedDocId == null || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      final currentDocIndex = documents.indexWhere((d) => d.id == widget.documentId);
      if (currentDocIndex == -1) {
        setState(() => _isProcessing = false);
        return;
      }
      final currentDoc = documents[currentDocIndex];
      final pageId = _pageIds![index];
      final pageIndexInDoc = currentDoc.pages.indexWhere((p) => p.id == pageId);
      if (pageIndexInDoc == -1) {
        setState(() => _isProcessing = false);
        return;
      }
      final page = currentDoc.pages[pageIndexInDoc];

      String targetDocId;
      String? newFolderPath;
      if (selectedDocId == 'NEW') {
        targetDocId = const Uuid().v4();
        newFolderPath = await _fileService.createDocumentFolder(targetDocId);
      } else {
        targetDocId = selectedDocId;
      }

      final newPageId = const Uuid().v4();
      final movedPath = await _fileService.saveImageToDocument(
        targetDocId,
        page.imagePath,
        newPageId,
      );
      final movedPage = ScanPage(
        id: newPageId,
        imagePath: movedPath,
        filterApplied: page.filterApplied,
        rotation: page.rotation,
      );

      currentDoc.pages.removeAt(pageIndexInDoc);
      currentDoc.updatedAt = DateTime.now();
      try {
        final oldFile = File(page.imagePath);
        if (await oldFile.exists()) await oldFile.delete();
      } catch (_) {}

      if (selectedDocId == 'NEW') {
        final nameController = TextEditingController(
          text: 'Scan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
        );
        if (!mounted) return;
        final customName = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Nama Grup Baru'),
            content: TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Masukkan nama'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, nameController.text.trim()),
                child: const Text('Simpan'),
              ),
            ],
          ),
        );
        final docName = (customName != null && customName.isNotEmpty)
            ? customName
            : nameController.text.trim();

        final newDoc = ScanDocument(
          id: targetDocId,
          name: docName,
          folderPath: newFolderPath!,
          pages: [movedPage],
        );
        newDoc.thumbnailPath = await _imageService.generateThumbnail(movedPage.imagePath);
        documents.add(newDoc);
      } else {
        final targetDoc = documents.firstWhere((d) => d.id == targetDocId);
        targetDoc.pages.add(movedPage);
        targetDoc.updatedAt = DateTime.now();
      }

      if (currentDoc.pages.isEmpty) {
        await _fileService.deleteDocument(currentDoc.id);
        documents.removeAt(currentDocIndex);
      }

      await _fileService.saveDocuments(documents);

      if (!mounted) return;
      setState(() {
        _currentPaths.removeAt(index);
        _pageIds?.removeAt(index);
        if (_currentPageIndex >= _currentPaths.length) {
          _currentPageIndex = _currentPaths.isEmpty ? 0 : _currentPaths.length - 1;
        }
        _isProcessing = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Halaman dipindahkan'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
        ),
      );

      if (_currentPaths.isEmpty && mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('Move page error: $e');
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _saveDocument({List<String>? pathsToSave}) async {
    final paths = pathsToSave ?? _currentPaths;
    setState(() => _isProcessing = true);

    try {
      final documents = await _fileService.loadDocuments();

      if (!mounted) return;
      
      // Dialog to choose group
      final selectedDocId = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('Simpan ke Dokumen Mana?'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.create_new_folder_rounded, color: AppColors.primary),
                    title: const Text('➕ Buat Grup Baru', style: TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () => Navigator.pop(context, 'NEW'),
                  ),
                  const Divider(),
                  ...documents.map((doc) => ListTile(
                    leading: const Icon(Icons.folder_rounded, color: AppColors.secondary),
                    title: Text(doc.name),
                    subtitle: Text('${doc.pages.length} halaman'),
                    onTap: () => Navigator.pop(context, doc.id),
                  )),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, null),
                child: const Text('Batal'),
              ),
            ],
          );
        },
      );

      // User cancelled
      if (selectedDocId == null) {
        setState(() => _isProcessing = false);
        return;
      }

      String docId;
      String folderPath;
      String docName;
      int startIndex = 0;
      ScanDocument? existingDoc;

      if (selectedDocId == 'NEW') {
        docId = const Uuid().v4();
        folderPath = await _fileService.createDocumentFolder(docId);
        
        // Ask for new name
        final nameController = TextEditingController(text: 'Scan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}');
        if (!mounted) return;
        final customName = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Nama Dokumen Baru'),
            content: TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Masukkan nama'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, nameController.text.trim()),
                child: const Text('Simpan'),
              ),
            ],
          ),
        );
        docName = (customName != null && customName.isNotEmpty) ? customName : nameController.text.trim();
      } else {
        existingDoc = documents.firstWhere((d) => d.id == selectedDocId);
        docId = existingDoc.id;
        folderPath = existingDoc.folderPath;
        docName = existingDoc.name;
        startIndex = existingDoc.pages.length;
      }

      // Save each page (compressed so the document folder stays light)
      final pages = <ScanPage>[];
      for (int i = 0; i < paths.length; i++) {
        final pageId = const Uuid().v4();
        final compressedPath = await _imageService.compressForOutput(
          paths[i],
          maxDimension: _settings.compressionLevel.maxDimension,
          quality: _settings.compressionLevel.quality,
        );
        final savedPath = await _fileService.saveImageToDocument(
          docId,
          compressedPath,
          pageId,
        );

        pages.add(ScanPage(
          id: pageId,
          imagePath: savedPath,
          filterApplied: _selectedFilter.toLowerCase(),
          orderIndex: startIndex + i,
        ));
      }

      if (existingDoc != null) {
        existingDoc.pages.addAll(pages);
        existingDoc.updatedAt = DateTime.now();
        existingDoc.thumbnailPath ??= await _imageService.generateThumbnail(
          existingDoc.pages.first.displayPath,
        );
      } else {
        // Create document
        final doc = ScanDocument(
          id: docId,
          name: docName,
          folderPath: folderPath,
          pages: pages,
        );
        doc.thumbnailPath = await _imageService.generateThumbnail(pages.first.imagePath);
        documents.insert(0, doc);
      }

      // Save to persistence
      await _fileService.saveDocuments(documents);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Dokumen berhasil disimpan!'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 1),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
        ),
      );

      Navigator.pushNamedAndRemoveUntil(
          context, AppRoutes.home, (route) => false);
    } catch (e) {
      debugPrint('Save error: $e');
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _generatePdf({List<String>? pathsToSave}) async {
    final paths = pathsToSave ?? _currentPaths;
    // Ask for PDF name (and per-PDF watermark) first
    final defaultName = 'Scan_${DateTime.now().day}-${DateTime.now().month}-${DateTime.now().year}';

    final result = await showPdfNameDialog(
      context,
      defaultName: defaultName,
      defaultWatermarkText: _settings.watermarkText,
    );

    if (result == null) return;
    final pdfName = result.name;

    setState(() => _isProcessing = true);

    try {
      final pdfPath = _settings.useCustomSizeTarget
          ? await _pdfService.generatePdfWithSizeTarget(
              imagePaths: paths,
              documentName: pdfName,
              outputDir: '/storage/emulated/0/Download/DocScanner/PDF',
              targetSizeMb: _settings.targetSizeMb,
              showPageNumbers: _settings.showPageNumbers,
              watermarkText: result.watermarkText,
              makeSearchable: result.makeSearchable,
            )
          : await _pdfService.generatePdf(
              imagePaths: paths,
              documentName: pdfName,
              outputDir: '/storage/emulated/0/Download/DocScanner/PDF',
              level: _settings.compressionLevel,
              showPageNumbers: _settings.showPageNumbers,
              watermarkText: result.watermarkText,
              makeSearchable: result.makeSearchable,
            );
      final pdfSize = await File(pdfPath).length();

      if (!mounted) return;
      setState(() => _isProcessing = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'PDF "$pdfName" berhasil disimpan (${_fileService.formatBytes(pdfSize)})'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (e) {
      debugPrint('PDF error: $e');
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  /// Get the paths to save based on current context
  List<String> _getPathsToSave() {
    if (_isSelectMode && _selectedIndices.isNotEmpty) {
      final sorted = _selectedIndices.toList()..sort();
      return sorted.map((i) => _currentPaths[i]).toList();
    } else if (!_isGridMode) {
      return [_currentPaths[_currentPageIndex]];
    } else {
      return List.from(_currentPaths);
    }
  }

  String _getSaveLabel() {
    if (_isSelectMode && _selectedIndices.isNotEmpty) {
      return '${_selectedIndices.length} foto dipilih';
    } else if (!_isGridMode) {
      return 'Foto saat ini';
    } else {
      return 'Semua ${_currentPaths.length} foto';
    }
  }

  void _showSaveOptions() {
    final pathsToSave = _getPathsToSave();
    final label = _getSaveLabel();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Text(
                'Simpan Sebagai',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
              const SizedBox(height: 12),
              const Divider(color: Colors.white12, height: 1),
              ListTile(
                leading: const Icon(Icons.folder_rounded, color: AppColors.secondary),
                title: const Text('Simpan ke Grup', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Simpan ke grup dokumen baru atau yang ada',
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
                onTap: () {
                  Navigator.pop(ctx);
                  _saveDocument(pathsToSave: pathsToSave);
                },
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_rounded, color: AppColors.error),
                title: const Text('Simpan sebagai PDF', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Muncul di tab Hasil PDF',
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
                onTap: () {
                  Navigator.pop(ctx);
                  _generatePdf(pathsToSave: pathsToSave);
                },
              ),
              ListTile(
                leading: const Icon(Icons.image_rounded, color: AppColors.accent2),
                title: const Text('Simpan sebagai Gambar', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Muncul di tab Hasil Gambar',
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
                onTap: () {
                  Navigator.pop(ctx);
                  _saveAsImages(pathsToSave: pathsToSave);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveAsImages({List<String>? pathsToSave}) async {
    final paths = pathsToSave ?? _currentPaths;
    setState(() => _isProcessing = true);

    try {
      await _fileService.ensurePublicStorageAccess();
      final photoDir = Directory('/storage/emulated/0/Download/DocScanner/Foto');
      if (!await photoDir.exists()) await photoDir.create(recursive: true);

      int totalBytes = 0;
      for (int i = 0; i < paths.length; i++) {
        final compressedPath = await _imageService.compressForOutput(
          paths[i],
          maxDimension: _settings.compressionLevel.maxDimension,
          quality: _settings.compressionLevel.quality,
        );
        final ext = p.extension(compressedPath).isNotEmpty ? p.extension(compressedPath) : '.jpg';
        final fileName = 'IMG_${DateTime.now().millisecondsSinceEpoch}_$i$ext';
        final destFile = await File(compressedPath).copy(p.join(photoDir.path, fileName));
        totalBytes += await destFile.length();
      }

      if (!mounted) return;
      setState(() => _isProcessing = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '${paths.length} gambar berhasil disimpan (${_fileService.formatBytes(totalBytes)})'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 1),
        ),
      );

      Navigator.pushNamedAndRemoveUntil(
          context, AppRoutes.home, (route) => false);
    } catch (e) {
      debugPrint('Save images error: $e');
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan gambar: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _onGridReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _currentPaths.removeAt(oldIndex);
      _currentPaths.insert(newIndex, item);
      if (_pageIds != null) {
        final id = _pageIds!.removeAt(oldIndex);
        _pageIds!.insert(newIndex, id);
      }
    });
    if (widget.documentId != null) _persistPageOrder();
  }

  /// Writes the current page order back into documents.json when editing an
  /// already-saved document, so reordering persists the same way deletions
  /// and cross-group moves already do — otherwise the new order only lives
  /// in local state and reverts the next time the document is opened.
  ///
  /// Also regenerates the group's cover thumbnail when the reorder puts a
  /// different page at position 1, since [ScanDocument.thumbnailPath] is
  /// otherwise sticky (set once, never refreshed) and would keep showing
  /// whatever page used to be first.
  Future<void> _persistPageOrder() async {
    if (_pageIds == null) return;
    final documents = await _fileService.loadDocuments();
    final docIndex = documents.indexWhere((d) => d.id == widget.documentId);
    if (docIndex == -1) return;

    final doc = documents[docIndex];
    final previousFirstPageId = doc.pages.firstOrNull?.id;
    final pageById = {for (final page in doc.pages) page.id: page};
    doc.pages
      ..clear()
      ..addAll(_pageIds!.map((id) => pageById[id]!));
    doc.updatedAt = DateTime.now();

    final newFirstPage = doc.pages.firstOrNull;
    if (newFirstPage != null && newFirstPage.id != previousFirstPageId) {
      final oldThumbnail = doc.thumbnailPath;
      doc.thumbnailPath =
          await _imageService.generateThumbnail(newFirstPage.displayPath);
      if (oldThumbnail != null) {
        try {
          final oldFile = File(oldThumbnail);
          if (await oldFile.exists()) await oldFile.delete();
        } catch (_) {}
      }
    }

    await _fileService.saveDocuments(documents);
  }

  void _onGridTap(int index) {
    if (_isSelectMode) {
      _toggleSelect(index);
    } else {
      setState(() {
        _currentPageIndex = index;
        _isGridMode = false;
        _selectedFilter = 'Original';
      });
    }
  }

  void _toggleSelect(int index) {
    setState(() {
      if (_selectedIndices.contains(index)) {
        _selectedIndices.remove(index);
        if (_selectedIndices.isEmpty) _isSelectMode = false;
      } else {
        _selectedIndices.add(index);
      }
    });
  }

  void _selectAll() {
    setState(() {
      if (_selectedIndices.length == _currentPaths.length) {
        _selectedIndices.clear();
        _isSelectMode = false;
      } else {
        _selectedIndices.clear();
        _selectedIndices.addAll(List.generate(_currentPaths.length, (i) => i));
      }
    });
  }

  void _enterSelectMode(int index) {
    setState(() {
      _isSelectMode = true;
      _selectedIndices.clear();
      _selectedIndices.add(index);
    });
  }

  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedIndices.clear();
    });
  }

  /// Handles the back button (AppBar arrow and system back) for the whole
  /// editor. Never pops silently: leaving the last single-page view or the
  /// page grid always asks for confirmation first, so an accidental back
  /// tap can't throw away scanned pages that haven't been saved yet.
  Future<void> _handleBackPressed() async {
    if (_isSelectMode) {
      _exitSelectMode();
      return;
    }
    if (!_isGridMode && _currentPaths.length > 1) {
      setState(() => _isGridMode = true);
      return;
    }

    // Viewing an already-saved document — nothing new was scanned here, and
    // any deletions were already persisted immediately, so just leave.
    if (widget.documentId != null) {
      Navigator.pop(context);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
        title: const Text('Buang Hasil Scan?'),
        content: Text(
          _currentPaths.length > 1
              ? '${_currentPaths.length} halaman yang sudah discan akan hilang kalau belum disimpan.'
              : 'Halaman yang sudah discan akan hilang kalau belum disimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Buang'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBackPressed();
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: _isSelectMode ? AppColors.accent2.withValues(alpha: 0.3) : AppColors.surfaceDark,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: Icon(_isSelectMode ? Icons.close : Icons.arrow_back),
          onPressed: _handleBackPressed,
        ),
        title: Text(
          _isSelectMode
              ? '${_selectedIndices.length} dipilih'
              : _isGridMode
                  ? 'Atur Urutan • ${_currentPaths.length} hal'
                  : 'Edit • ${_currentPageIndex + 1}/${_currentPaths.length}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_isSelectMode) ...[
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _selectedIndices.isEmpty ? null : _deleteSelectedPages,
              tooltip: 'Hapus terpilih',
            ),
            TextButton(
              onPressed: _selectAll,
              child: Text(
                _selectedIndices.length == _currentPaths.length ? 'Batal Semua' : 'Pilih Semua',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          ] else if (_isGridMode) ...[
            IconButton(
              icon: const Icon(Icons.checklist_rounded),
              onPressed: () => _enterSelectMode(0),
              tooltip: 'Pilih',
            ),
          ] else if (_currentPaths.length > 1) ...[
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _deleteCurrentPage,
              tooltip: 'Hapus halaman ini',
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // ─── IMAGE PREVIEW (Grid or Single) ────────────────────
          Expanded(
            child: _isGridMode
                ? ReorderableImageGrid(
                    imagePaths: _currentPaths,
                    selectedIndex: _currentPageIndex,
                    onTap: _onGridTap,
                    onReorder: _onGridReorder,
                    isSelectMode: _isSelectMode,
                    selectedIndices: _selectedIndices,
                    onSelect: _toggleSelect,
                    onLongPressItem: _showPageOptions,
                  )
                : Stack(
                    children: [
                      PageView.builder(
                        itemCount: _currentPaths.length,
                        controller: PageController(initialPage: _currentPageIndex),
                        onPageChanged: (index) {
                          setState(() {
                            _currentPageIndex = index;
                            _selectedFilter = 'Original';
                          });
                        },
                        itemBuilder: (context, index) {
                          return InteractiveViewer(
                            maxScale: 4.0,
                            child: Center(
                              child: Image.file(
                                File(_currentPaths[index]),
                                fit: BoxFit.contain,
                              ),
                            ),
                          );
                        },
                      ),

                      if (_isProcessing)
                        const Center(
                          child: CircularProgressIndicator(color: AppColors.secondary),
                        ),

                      // Page indicators
                      if (_currentPaths.length > 1)
                        Positioned(
                          bottom: 12,
                          left: 0,
                          right: 0,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(_currentPaths.length, (i) {
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                width: i == _currentPageIndex ? 24 : 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: i == _currentPageIndex
                                      ? AppColors.secondary
                                      : Colors.white30,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              );
                            }),
                          ),
                        ),
                    ],
                  ),
          ),

          // ─── TOOLS BAR ────────────────────────
          if (!_isGridMode)
            Container(
              color: AppColors.surfaceDark,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (!widget.fromScan) ...[
                    _ToolButton(
                      icon: Icons.rotate_right_rounded,
                      label: 'Rotate',
                      onTap: _rotateCurrentPage,
                    ),
                    _ToolButton(
                      icon: Icons.crop_rounded,
                      label: 'Crop',
                      onTap: () {
                        Navigator.pushNamed(
                          context,
                          AppRoutes.crop,
                          arguments: _currentPaths[_currentPageIndex],
                        );
                      },
                    ),
                  ],
                  _ToolButton(
                    icon: Icons.draw_rounded,
                    label: 'Tanda Tangan',
                    onTap: () async {
                      final result = await Navigator.pushNamed(
                        context,
                        AppRoutes.signatureGallery,
                        arguments: _currentPaths[_currentPageIndex],
                      );
                      if (result != null && result is String) {
                        setState(() {
                          _currentPaths[_currentPageIndex] = result;
                        });
                      }
                    },
                  ),
                  _ToolButton(
                    icon: Icons.text_fields_rounded,
                    label: 'Ekstrak Teks',
                    onTap: () => _extractText(_currentPageIndex),
                  ),
                ],
              ),
            ),

          // ─── FILTER BAR (only in single view, hidden for scan results
          // since Google's scanner already handled crop/filter/clean) ───
          if (!_isGridMode && !widget.fromScan)
            Container(
              color: AppColors.surfaceDark,
              child: FilterChipBar(
                filters: _filters,
                selectedFilter: _selectedFilter,
                onFilterSelected: _applyFilter,
              ),
            ),

          // ─── BOTTOM ACTIONS ───────────────────
          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: MediaQuery.of(context).padding.bottom + 12,
            ),
            color: AppColors.surfaceDark,
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isProcessing ? null : _showSaveOptions,
                icon: const Icon(Icons.save_rounded, size: 20),
                label: const Text('Simpan'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
