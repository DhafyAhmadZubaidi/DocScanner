import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// Hasil dialog nama PDF: nama file dan watermark untuk PDF ini saja
/// (null berarti PDF ini dibuat tanpa watermark).
class PdfNameResult {
  final String name;
  final String? watermarkText;

  const PdfNameResult({required this.name, this.watermarkText});
}

/// Dialog "Nama PDF" dipakai di semua alur export (Editor, Gabung Gambar).
/// Selain nama file, tampilkan juga field watermark yang diprefill dari
/// default di Pengaturan — bisa dipakai apa adanya, diubah, atau dikosongkan
/// khusus untuk PDF ini tanpa mengubah default di Pengaturan.
Future<PdfNameResult?> showPdfNameDialog(
  BuildContext context, {
  required String defaultName,
  String? defaultWatermarkText,
}) {
  final nameController = TextEditingController(text: defaultName);
  final watermarkController =
      TextEditingController(text: defaultWatermarkText ?? '');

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
              ),
            );
          },
          child: const Text('Buat PDF'),
        ),
      ],
    ),
  );
}
