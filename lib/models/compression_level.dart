/// Output compression presets for generated PDFs and saved images.
enum CompressionLevel {
  small(maxDimension: 1200, quality: 60),
  medium(maxDimension: 1650, quality: 75),
  large(maxDimension: 2480, quality: 85);

  const CompressionLevel({required this.maxDimension, required this.quality});

  /// Longest side (px) an output image is downscaled to.
  final int maxDimension;

  /// JPEG encode quality (0-100).
  final int quality;

  String get label {
    switch (this) {
      case CompressionLevel.small:
        return 'Kecil';
      case CompressionLevel.medium:
        return 'Sedang';
      case CompressionLevel.large:
        return 'Besar';
    }
  }

  String get description {
    switch (this) {
      case CompressionLevel.small:
        return 'File paling ringan, cocok untuk upload ke portal dengan batas ukuran ketat';
      case CompressionLevel.medium:
        return 'Seimbang antara ukuran file dan kejelasan teks';
      case CompressionLevel.large:
        return 'Kualitas tertinggi, ukuran file lebih besar — cocok untuk arsip';
    }
  }

  static CompressionLevel fromName(String? name) {
    return CompressionLevel.values.firstWhere(
      (l) => l.name == name,
      orElse: () => CompressionLevel.medium,
    );
  }
}
