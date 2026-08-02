import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/compression_level.dart';
import '../models/app_settings.dart';

/// Manages persisted app settings (compression preset, etc).
class SettingsService {
  static const String _docsDir = 'DocScanner';
  static const String _settingsFile = 'settings.json';

  Future<File> get _settingsFilePath async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, _docsDir));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, _settingsFile));
  }

  /// Load all persisted settings, defaulting to [AppSettings]'s defaults.
  Future<AppSettings> loadSettings() async {
    try {
      final file = await _settingsFilePath;
      if (!await file.exists()) return const AppSettings();
      final content = await file.readAsString();
      final json = jsonDecode(content) as Map<String, dynamic>;
      return AppSettings.fromJson(json);
    } catch (e) {
      return const AppSettings();
    }
  }

  /// Persist the full settings object.
  Future<void> saveSettings(AppSettings settings) async {
    final file = await _settingsFilePath;
    await file.writeAsString(jsonEncode(settings.toJson()));
  }

  /// Load the saved compression preset, defaulting to [CompressionLevel.medium].
  Future<CompressionLevel> loadCompressionLevel() async =>
      (await loadSettings()).compressionLevel;

  /// Persist the selected compression preset.
  Future<void> saveCompressionLevel(CompressionLevel level) async {
    final settings = await loadSettings();
    await saveSettings(settings.copyWith(compressionLevel: level));
  }
}
