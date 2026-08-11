import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../models/compression_level.dart';
import '../../models/app_settings.dart';
import '../../services/settings_service.dart';
import '../../services/file_service.dart';

/// Settings screen — compression preset, PDF stamping, and storage cleanup
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final SettingsService _settingsService = SettingsService();
  final FileService _fileService = FileService();

  AppSettings _settings = const AppSettings();
  final TextEditingController _targetSizeController = TextEditingController();
  final TextEditingController _watermarkController = TextEditingController();
  bool _isLoading = true;
  bool _isCleaning = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _targetSizeController.dispose();
    _watermarkController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = await _settingsService.loadSettings();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _targetSizeController.text = settings.targetSizeMb.toStringAsFixed(1);
      _watermarkController.text = settings.watermarkText ?? '';
      _isLoading = false;
    });
  }

  Future<void> _updateSettings(AppSettings Function(AppSettings) update) async {
    final newSettings = update(_settings);
    setState(() => _settings = newSettings);
    await _settingsService.saveSettings(newSettings);
  }

  Future<void> _handleCleanupCache() async {
    setState(() => _isCleaning = true);
    try {
      final reclaimable = await _fileService.calculateOrphanedCacheSize();

      if (!mounted) return;
      setState(() => _isCleaning = false);

      if (reclaimable == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tidak ada file cache yang bisa dibersihkan')),
        );
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
          title: const Text('Bersihkan Cache?'),
          content: Text(
            'File sisa hasil filter/rotate yang tidak dipakai akan dihapus.\n\n'
            'Estimasi ruang yang bisa dihemat: ${_fileService.formatBytes(reclaimable)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.secondary),
              child: const Text('Bersihkan'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      setState(() => _isCleaning = true);
      final freed = await _fileService.cleanupOrphanedCache();
      if (!mounted) return;
      setState(() => _isCleaning = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Berhasil membersihkan ${_fileService.formatBytes(freed)}'),
          backgroundColor: AppColors.secondary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCleaning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membersihkan cache: $e'), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('Kualitas Kompresi', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  _settings.useCustomSizeTarget
                      ? 'Nonaktif — Target Ukuran File di bawah sedang dipakai'
                      : 'Berlaku untuk PDF & gambar baru yang disimpan dari Editor',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                IgnorePointer(
                  ignoring: _settings.useCustomSizeTarget,
                  child: Opacity(
                    opacity: _settings.useCustomSizeTarget ? 0.4 : 1.0,
                    child: Column(
                      children: CompressionLevel.values.map(_buildLevelTile).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text('Target Ukuran File PDF', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Otomatis cari kualitas terbaik supaya PDF di bawah ukuran ini — cocok untuk upload tugas dengan batas ukuran',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: AppRadius.cardRadius,
                    border: Border.all(
                      color: theme.brightness == Brightness.dark
                          ? AppColors.dividerDark
                          : AppColors.dividerLight,
                    ),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Gunakan Target Ukuran Custom'),
                        value: _settings.useCustomSizeTarget,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) =>
                            _updateSettings((s) => s.copyWith(useCustomSizeTarget: v)),
                      ),
                      if (_settings.useCustomSizeTarget)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: TextField(
                            controller: _targetSizeController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Target ukuran',
                              suffixText: 'MB',
                            ),
                            onChanged: (value) {
                              final parsed = double.tryParse(value.replaceAll(',', '.'));
                              if (parsed != null && parsed > 0) {
                                _updateSettings((s) => s.copyWith(targetSizeMb: parsed));
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text('PDF', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: AppRadius.cardRadius,
                    border: Border.all(
                      color: theme.brightness == Brightness.dark
                          ? AppColors.dividerDark
                          : AppColors.dividerLight,
                    ),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Nomor Halaman'),
                        subtitle: const Text('Tampilkan "1 / 3" dst di tiap halaman PDF'),
                        value: _settings.showPageNumbers,
                        activeThumbColor: AppColors.primary,
                        onChanged: (v) =>
                            _updateSettings((s) => s.copyWith(showPageNumbers: v)),
                      ),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: TextField(
                          controller: _watermarkController,
                          decoration: const InputDecoration(
                            labelText: 'Watermark (opsional)',
                            hintText: 'Nama / NIM, kosongkan jika tidak perlu',
                          ),
                          onChanged: (value) {
                            final trimmed = value.trim();
                            _updateSettings((s) => trimmed.isEmpty
                                ? s.copyWith(clearWatermarkText: true)
                                : s.copyWith(watermarkText: trimmed));
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text('Penyimpanan', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: AppRadius.cardRadius,
                    border: Border.all(
                      color: theme.brightness == Brightness.dark
                          ? AppColors.dividerDark
                          : AppColors.dividerLight,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
                    leading: const Icon(Icons.cleaning_services_rounded, color: AppColors.secondary),
                    title: const Text('Bersihkan Cache'),
                    subtitle: const Text('Hapus file sisa hasil filter/rotate yang tidak terpakai'),
                    trailing: _isCleaning
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: _isCleaning ? null : _handleCleanupCache,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildLevelTile(CompressionLevel level) {
    final theme = Theme.of(context);
    final isSelected = level == _settings.compressionLevel;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: theme.cardTheme.color,
        borderRadius: AppRadius.cardRadius,
        child: InkWell(
          borderRadius: AppRadius.cardRadius,
          onTap: () => _updateSettings((s) => s.copyWith(compressionLevel: level)),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: AppRadius.cardRadius,
              border: Border.all(
                color: isSelected
                    ? AppColors.primary
                    : (theme.brightness == Brightness.dark
                        ? AppColors.dividerDark
                        : AppColors.dividerLight),
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: isSelected ? AppColors.primary : Colors.grey,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        level.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isSelected ? AppColors.primary : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(level.description, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
