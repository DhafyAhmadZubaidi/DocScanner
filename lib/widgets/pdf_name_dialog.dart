import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// Hasil dialog nama PDF: nama file, watermark, dan opsi searchable (OCR)
/// untuk PDF ini saja (watermark null berarti PDF ini dibuat tanpa watermark).
class PdfNameResult {
  final String name;
  final String? watermarkText;
  final bool makeSearchable;

  const PdfNameResult({
    required this.name,
    this.watermarkText,
    this.makeSearchable = false,
  });
}

/// Dialog "Nama PDF" dipakai di semua alur export (Editor, Gabung Gambar).
/// Selain nama file, tampilkan juga field watermark yang diprefill dari
/// default di Pengaturan — bisa dipakai apa adanya, diubah, atau dikosongkan
/// khusus untuk PDF ini tanpa mengubah default di Pengaturan. Juga ada opsi
/// "PDF bisa dicari" yang menjalankan OCR on-device per halaman dan
/// menempelkan lapisan teks tak terlihat di atas gambar.
Future<PdfNameResult?> showPdfNameDialog(
  BuildContext context, {
  required String defaultName,
  String? defaultWatermarkText,
}) {
  final nameController = TextEditingController(text: defaultName);
  final watermarkController =
      TextEditingController(text: defaultWatermarkText ?? '');
  final makeSearchableNotifier = ValueNotifier<bool>(false);

  return showDialog<PdfNameResult>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: AppRadius.cardRadius),
      title: const Text('Nama PDF'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nama PDF',
              hintText: 'Masukkan nama PDF',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: watermarkController,
            decoration: const InputDecoration(
              labelText: 'Watermark (opsional)',
              hintText: 'Nama / NIM, kosongkan jika tidak perlu',
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Terisi otomatis dari default di Pengaturan — ubah atau '
              'kosongkan khusus untuk PDF ini.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ValueListenableBuilder<bool>(
            valueListenable: makeSearchableNotifier,
            builder: (context, value, _) => CheckboxListTile(
              value: value,
              onChanged: (v) => makeSearchableNotifier.value = v ?? false,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: AppColors.primary,
              title: const Text('PDF bisa dicari (OCR)'),
              subtitle: const Text(
                'Teks di tiap halaman bisa dicari/disalin. Proses export jadi sedikit lebih lama.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () {
            final name = nameController.text.trim();
            if (name.isEmpty) return;
            final watermark = watermarkController.text.trim();
            Navigator.pop(
              ctx,
              PdfNameResult(
                name: name,
                watermarkText: watermark.isEmpty ? null : watermark,
                makeSearchable: makeSearchableNotifier.value,
              ),
            );
          },
          child: const Text('Buat PDF'),
        ),
      ],
    ),
  );
}
