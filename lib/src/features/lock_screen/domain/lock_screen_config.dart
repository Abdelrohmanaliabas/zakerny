import 'dart:convert';

class LockScreenBackgroundPreset {
  const LockScreenBackgroundPreset({
    required this.id,
    required this.label,
    required this.assetPath,
  });

  final String id;
  final String label;
  final String assetPath;
}

const List<LockScreenBackgroundPreset> lockScreenPresets = [
  LockScreenBackgroundPreset(
    id: 'makkah',
    label: 'مكة عند الغسق',
    assetPath: 'assets/images/nature/makkah_twilight.jpg',
  ),
  LockScreenBackgroundPreset(
    id: 'madinah',
    label: 'المدينة المنورة',
    assetPath: 'assets/images/nature/madinah_prophet.jpg',
  ),
  LockScreenBackgroundPreset(
    id: 'sunset',
    label: 'غروب هادئ',
    assetPath: 'assets/images/nature/sunset_hills.jpg',
  ),
  LockScreenBackgroundPreset(
    id: 'ocean',
    label: 'بحر الغروب',
    assetPath: 'assets/images/nature/ocean_sunset_waves.jpg',
  ),
  LockScreenBackgroundPreset(
    id: 'galaxy',
    label: 'سماء الليل',
    assetPath: 'assets/images/nature/starry_galaxy.jpg',
  ),
  LockScreenBackgroundPreset(
    id: 'desert',
    label: 'كثبان الصحراء',
    assetPath: 'assets/images/nature/desert_dunes.jpg',
  ),
];

class LockScreenConfig {
  const LockScreenConfig({
    this.bgMode = 'preset',
    this.presetAsset = 'assets/images/nature/makkah_twilight.jpg',
    this.customImagePath,
    this.contentType = 'both',
    this.layoutStyle = 'under_clock',
    this.showPrayerTimes = true,
    this.verticalOffsetRatio = 0.27,
    this.topScrimOpacity = 0.36,
    this.fontScale = 1.0,
    this.autoStaticEnabled = false,
    this.manualSeed = 0,
  });

  final String bgMode; // 'preset' | 'custom'
  final String presetAsset;
  final String? customImagePath;
  final String contentType; // 'both' | 'quran' | 'hadith'
  final String layoutStyle; // 'under_clock' | 'xiaomi_top_right'
  final bool showPrayerTimes;
  final double verticalOffsetRatio;
  final double topScrimOpacity;
  final double fontScale;
  final bool autoStaticEnabled;
  final int manualSeed;

  LockScreenConfig copyWith({
    String? bgMode,
    String? presetAsset,
    String? customImagePath,
    bool clearCustomImage = false,
    String? contentType,
    String? layoutStyle,
    bool? showPrayerTimes,
    double? verticalOffsetRatio,
    double? topScrimOpacity,
    double? fontScale,
    bool? autoStaticEnabled,
    int? manualSeed,
  }) {
    return LockScreenConfig(
      bgMode: bgMode ?? this.bgMode,
      presetAsset: presetAsset ?? this.presetAsset,
      customImagePath: clearCustomImage
          ? null
          : (customImagePath ?? this.customImagePath),
      contentType: contentType ?? this.contentType,
      layoutStyle: layoutStyle ?? this.layoutStyle,
      showPrayerTimes: showPrayerTimes ?? this.showPrayerTimes,
      verticalOffsetRatio: verticalOffsetRatio ?? this.verticalOffsetRatio,
      topScrimOpacity: topScrimOpacity ?? this.topScrimOpacity,
      fontScale: fontScale ?? this.fontScale,
      autoStaticEnabled: autoStaticEnabled ?? this.autoStaticEnabled,
      manualSeed: manualSeed ?? this.manualSeed,
    );
  }

  Map<String, dynamic> toJson() => {
    'bgMode': bgMode,
    'presetAsset': presetAsset,
    if (customImagePath != null) 'customImagePath': customImagePath,
    'contentType': contentType,
    'layoutStyle': layoutStyle,
    'showPrayerTimes': showPrayerTimes,
    'verticalOffsetRatio': verticalOffsetRatio,
    'topScrimOpacity': topScrimOpacity,
    'fontScale': fontScale,
    'autoStaticEnabled': autoStaticEnabled,
    'manualSeed': manualSeed,
  };

  String toJsonString() => jsonEncode(toJson());

  factory LockScreenConfig.fromJson(Map<String, dynamic> json) {
    return LockScreenConfig(
      bgMode: json['bgMode'] as String? ?? 'preset',
      presetAsset:
          json['presetAsset'] as String? ??
          'assets/images/nature/makkah_twilight.jpg',
      customImagePath: json['customImagePath'] as String?,
      contentType: json['contentType'] as String? ?? 'both',
      layoutStyle: json['layoutStyle'] as String? ?? 'under_clock',
      showPrayerTimes: json['showPrayerTimes'] as bool? ?? true,
      verticalOffsetRatio:
          (json['verticalOffsetRatio'] as num?)?.toDouble().clamp(0.10, 0.62) ??
          0.27,
      topScrimOpacity:
          (json['topScrimOpacity'] as num?)?.toDouble().clamp(0.0, 0.75) ??
          0.36,
      fontScale:
          (json['fontScale'] as num?)?.toDouble().clamp(0.75, 1.35) ?? 1.0,
      autoStaticEnabled: json['autoStaticEnabled'] as bool? ?? false,
      manualSeed: json['manualSeed'] as int? ?? 0,
    );
  }

  factory LockScreenConfig.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return const LockScreenConfig();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return LockScreenConfig.fromJson(map);
    } catch (_) {
      return const LockScreenConfig();
    }
  }
}
