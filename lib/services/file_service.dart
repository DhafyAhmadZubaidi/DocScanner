import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import '../models/scan_document.dart';

/// Manages document storage, folders, and file operations
class FileService {
  static const String _docsDir = 'DocScanner';
  static const String _metaFile = 'documents.json';

  /// Requests access to the public Download folder right before a PDF/image
  /// export actually needs to write there — instead of prompting for it (and
  /// launching the "All files access" Settings screen) on every app launch,
  /// which used to delay and interrupt the splash animation. The core
  /// scan/edit/save-as-group flow never calls this: it only ever writes into
  /// the app's own sandboxed storage, which needs no permission at all.
  Future<bool> ensurePublicStorageAccess() async {
    if (!Platform.isAndroid) return true;
    await Permission.storage.request();
    if (await Permission.manageExternalStorage.isDenied) {
      final status = await Permission.manageExternalStorage.request();
      return status.isGranted;
    }
    return true;
  }

  /// Get the app's document storage directory
  Future<Directory> get _storageDir async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, _docsDir));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Get path to metadata JSON file
  Future<File> get _metaFilePath async {
    final dir = await _storageDir;
    return File(p.join(dir.path, _metaFile));
  }

  // ─── DOCUMENT OPERATIONS ──────────────────────────────────

  /// Save a list of documents to metadata
  Future<void> saveDocuments(List<ScanDocument> documents) async {
    final file = await _metaFilePath;
    final jsonList = documents.map((d) => d.toJson()).toList();
    await file.writeAsString(jsonEncode(jsonList));
  }

  /// Load all documents from metadata
  Future<List<ScanDocument>> loadDocuments() async {
    try {
      final file = await _metaFilePath;
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      final jsonList = jsonDecode(content) as List<dynamic>;
      return jsonList
          .map((j) => ScanDocument.fromJson(j as Map<String, dynamic>))
          .toList();
    } catch (e) {
      return [];
    }
  }

  /// Create a new folder for a document
  Future<String> createDocumentFolder(String documentId) async {
    final dir = await _storageDir;
    final folder = Directory(p.join(dir.path, documentId));
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return folder.path;
  }

  /// Save an image file to a document folder
  Future<String> saveImageToDocument(
      String documentId, String sourcePath, String pageId) async {
    final folderPath = await createDocumentFolder(documentId);
    final extension = p.extension(sourcePath);
    final destPath = p.join(folderPath, '$pageId$extension');
    await File(sourcePath).copy(destPath);
    return destPath;
  }

  /// Delete a document and all its files
  Future<void> deleteDocument(String documentId) async {
    final dir = await _storageDir;
    final folder = Directory(p.join(dir.path, documentId));
    if (await folder.exists()) {
      await folder.delete(recursive: true);
    }
  }

  /// Rename a document
  Future<void> renameDocument(
      List<ScanDocument> documents, String documentId, String newName) async {
    final doc = documents.firstWhere((d) => d.id == documentId);
    doc.name = newName;
    doc.updatedAt = DateTime.now();
    await saveDocuments(documents);
  }

  // ─── SEARCH ───────────────────────────────────────────────

  /// Search documents by name
  List<ScanDocument> searchDocuments(
      List<ScanDocument> documents, String query) {
    if (query.isEmpty) return documents;
    final lowerQuery = query.toLowerCase();
    return documents
        .where((d) => d.name.toLowerCase().contains(lowerQuery))
        .toList();
  }

  // ─── FOLDER MANAGEMENT ────────────────────────────────────

  /// List all user-created folders (directories inside storage)
  Future<List<String>> listFolders() async {
    final dir = await _storageDir;
    final entities = await dir.list().toList();
    return entities
        .whereType<Directory>()
        .map((d) => p.basename(d.path))
        .toList();
  }

  /// Get storage path for external use
  Future<String> getStoragePath() async {
    final dir = await _storageDir;
    return dir.path;
  }

  // ─── PDF GALLERY ──────────────────────────────────────────

  static const String _pdfDir = '/storage/emulated/0/Download/DocScanner/PDF';
  static const String _imageDir = '/storage/emulated/0/Download/DocScanner/Foto';

  static const _imageExts = ['.jpg', '.jpeg', '.png', '.webp', '.bmp'];

  /// List all saved image files from Download/DocScanner/Foto
  Future<List<File>> listSavedImages() async {
    try {
      final dir = Directory(_imageDir);
      if (!await dir.exists()) return [];

      final entities = await dir.list().toList();
      final imgFiles = entities
          .whereType<File>()
          .where((f) => _imageExts.contains(p.extension(f.path).toLowerCase()))
          .toList();

      imgFiles.sort((a, b) {
        final aStat = a.statSync();
        final bStat = b.statSync();
        return bStat.modified.compareTo(aStat.modified);
      });

      return imgFiles;
    } catch (e) {
      return [];
    }
  }

  /// List all saved PDF files from Download/DocScanner/PDF
  Future<List<File>> listSavedPdfs() async {
    try {
      final dir = Directory(_pdfDir);
      if (!await dir.exists()) return [];

      final entities = await dir.list().toList();
      final pdfFiles = entities
          .whereType<File>()
          .where((f) => p.extension(f.path).toLowerCase() == '.pdf')
          .toList();

      // Sort by last modified, newest first
      pdfFiles.sort((a, b) {
        final aStat = a.statSync();
        final bStat = b.statSync();
        return bStat.modified.compareTo(aStat.modified);
      });

      return pdfFiles;
    } catch (e) {
      return [];
    }
  }

  /// Delete a PDF file by path
  Future<bool> deletePdf(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Get info about a PDF file (name, size in bytes, last modified)
  Map<String, dynamic> getPdfInfo(File file) {
    try {
      final stat = file.statSync();
      return {
        'name': p.basenameWithoutExtension(file.path),
        'fileName': p.basename(file.path),
        'path': file.path,
        'sizeBytes': stat.size,
        'sizeFormatted': formatBytes(stat.size),
        'modified': stat.modified,
      };
    } catch (e) {
      return {
        'name': p.basenameWithoutExtension(file.path),
        'fileName': p.basename(file.path),
        'path': file.path,
        'sizeBytes': 0,
        'sizeFormatted': '0 B',
        'modified': DateTime.now(),
      };
    }
  }

  // ─── CACHE CLEANUP ────────────────────────────────────────

  static const List<String> _junkSuffixes = [
    '_bw',
    '_magic',
    '_gray',
    '_rotated',
    '_thumb',
    '_cropped',
    '_id_composite',
    '_compressed',
  ];

  bool _isGeneratedVariant(String fileName) {
    final base = p.basenameWithoutExtension(fileName);
    return _junkSuffixes.any((suffix) => base.endsWith(suffix));
  }

  /// All file paths still referenced by saved documents — never treated as junk.
  Future<Set<String>> _referencedPaths() async {
    final docs = await loadDocuments();
    final referenced = <String>{};
    for (final doc in docs) {
      if (doc.thumbnailPath != null) referenced.add(doc.thumbnailPath!);
      for (final page in doc.pages) {
        referenced.add(page.imagePath);
        if (page.processedImagePath != null) {
          referenced.add(page.processedImagePath!);
        }
      }
    }
    return referenced;
  }

  /// Leftover filter/rotate/crop variants and shared-image temp copies that
  /// no saved document points to anymore.
  Future<List<File>> _orphanedCacheFiles() async {
    final referenced = await _referencedPaths();
    final orphaned = <File>[];

    final storage = await _storageDir;
    await for (final entity in storage.list(recursive: true)) {
      if (entity is File &&
          _isGeneratedVariant(entity.path) &&
          !referenced.contains(entity.path)) {
        orphaned.add(entity);
      }
    }

    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list()) {
          if (entity is File) {
            final name = p.basename(entity.path);
            final isTempJunk = name.startsWith('shared_image_') ||
                name.startsWith('recompress_') ||
                _isGeneratedVariant(name);
            if (isTempJunk && !referenced.contains(entity.path)) {
              orphaned.add(entity);
            }
          }
        }
      }
    } catch (_) {}

    return orphaned;
  }

  /// Total bytes that [cleanupOrphanedCache] would reclaim, without deleting.
  Future<int> calculateOrphanedCacheSize() async {
    final files = await _orphanedCacheFiles();
    int total = 0;
    for (final file in files) {
      try {
        total += await file.length();
      } catch (_) {}
    }
    return total;
  }

  /// Delete orphaned filter/rotate/crop/thumbnail variants and shared-image
  /// temp copies. Returns the number of bytes freed.
  Future<int> cleanupOrphanedCache() async {
    final files = await _orphanedCacheFiles();
    int freed = 0;
    for (final file in files) {
      try {
        freed += await file.length();
        await file.delete();
      } catch (_) {}
    }
    return freed;
  }

  /// Format file size to human-readable string
  String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
