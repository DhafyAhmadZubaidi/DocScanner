import 'compression_level.dart';

/// Persisted user preferences (compression, PDF stamping, size targeting).
class AppSettings {
  final CompressionLevel compressionLevel;
  final bool useCustomSizeTarget;
  final double targetSizeMb;
  final bool showPageNumbers;
  final String? watermarkText;

  const AppSettings({
    this.compressionLevel = CompressionLevel.medium,
    this.useCustomSizeTarget = false,
    this.targetSizeMb = 2.0,
    this.showPageNumbers = false,
    this.watermarkText,
  });

  AppSettings copyWith({
    CompressionLevel? compressionLevel,
    bool? useCustomSizeTarget,
    double? targetSizeMb,
    bool? showPageNumbers,
    String? watermarkText,
    bool clearWatermarkText = false,
  }) {
    return AppSettings(
      compressionLevel: compressionLevel ?? this.compressionLevel,
      useCustomSizeTarget: useCustomSizeTarget ?? this.useCustomSizeTarget,
      targetSizeMb: targetSizeMb ?? this.targetSizeMb,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      watermarkText:
          clearWatermarkText ? null : (watermarkText ?? this.watermarkText),
    );
  }

  Map<String, dynamic> toJson() => {
        'compressionLevel': compressionLevel.name,
        'useCustomSizeTarget': useCustomSizeTarget,
        'targetSizeMb': targetSizeMb,
        'showPageNumbers': showPageNumbers,
        'watermarkText': watermarkText,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      compressionLevel: CompressionLevel.fromName(json['compressionLevel'] as String?),
      useCustomSizeTarget: json['useCustomSizeTarget'] as bool? ?? false,
      targetSizeMb: (json['targetSizeMb'] as num?)?.toDouble() ?? 2.0,
      showPageNumbers: json['showPageNumbers'] as bool? ?? false,
      watermarkText: json['watermarkText'] as String?,
    );
  }
}
