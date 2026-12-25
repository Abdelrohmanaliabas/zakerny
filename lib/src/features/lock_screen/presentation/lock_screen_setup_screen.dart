import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/widgets/fatimid_decorations.dart';
import '../../../core/widgets/zekrni_header.dart';
import '../../prayer_times/application/prayer_controller.dart';
import '../../prayer_times/domain/prayer_day.dart';
import '../../prayer_times/domain/prayer_preferences.dart';
import '../application/lock_screen_wallpaper_service.dart';
import '../data/lock_screen_items.dart';
import '../domain/lock_screen_config.dart';

class LockScreenSetupScreen extends StatefulWidget {
  const LockScreenSetupScreen({
    super.key,
    required this.prayer,
    required this.wallpaperService,
  });

  final PrayerController prayer;
  final LockScreenWallpaperService wallpaperService;

  @override
  State<LockScreenSetupScreen> createState() => _LockScreenSetupScreenState();
}

class _LockScreenSetupScreenState extends State<LockScreenSetupScreen> {
  late LockScreenConfig _config;
  late PrayerPreferences _prefs;
  Timer? _ticker;
  DateTime _now = DateTime.now();
  bool _isApplyingStatic = false;
  bool _previewXiaomiClock = false;

  @override
  void initState() {
    super.initState();
    _prefs = widget.prayer.loadPreferences();
    _config = widget.wallpaperService.loadConfig();
    _syncInitialCustomPath();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  Future<void> _syncInitialCustomPath() async {
    final path = await widget.wallpaperService.getCustomImagePath();
    if (path != null && mounted && _config.customImagePath != path) {
      setState(() {
        _config = _config.copyWith(customImagePath: path);
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _updateConfig(
    LockScreenConfig next, {
    bool refreshStaticIfEnabled = false,
  }) async {
    setState(() => _config = next);
    await widget.wallpaperService.saveConfig(
      next,
      refreshStaticNow: refreshStaticIfEnabled && next.autoStaticEnabled,
    );
  }

  Future<void> _syncPrayersAndSave({bool refreshStaticNow = false}) async {
    await widget.prayer.updateWidget(_prefs);
    await widget.wallpaperService.saveConfig(
      _config,
      refreshStaticNow: refreshStaticNow,
    );
  }

  Future<void> _activateLiveWallpaper() async {
    await _syncPrayersAndSave();
    final opened = await widget.wallpaperService.openLiveWallpaperChooser(
      _config,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          opened
              ? 'اضغط "تعيين" ثم اختر "شاشة القفل" لتظهر الآيات والعدّاد المباشر كما في المعاينة ✨'
              : 'تعذر فتح منتقي الخلفية الحية على هذا الجهاز، جرب زر "تعيين كخلفية شاشة القفل الآن".',
        ),
        backgroundColor: opened ? const Color(0xFF0D9488) : Colors.orange[800],
        duration: const Duration(seconds: 5),
      ),
    );
  }

  Future<void> _applyStaticWallpaperNow() async {
    if (_isApplyingStatic) return;
    setState(() => _isApplyingStatic = true);
    try {
      await widget.prayer.updateWidget(_prefs);
      final ok = await widget.wallpaperService.applyStaticLockWallpaper(
        _config,
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _config = _config.copyWith(autoStaticEnabled: true);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'تم تعيين خلفية شاشة القفل بنجاح! اقفل الشاشة الآن للمشاهدة، وستتجدد الآية تلقائياً كل ساعة 📱✨'
                : 'تعذر تعيين خلفية شاشة القفل. تأكد من عدم قفل الخلفية عبر سمة النظام.',
          ),
          backgroundColor: ok ? const Color(0xFF0D9488) : Colors.red[700],
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isApplyingStatic = false);
      }
    }
  }

  Future<void> _pickCustomPhoto() async {
    final path = await widget.wallpaperService.pickCustomImage();
    if (path == null || !mounted) return;
    final next = _config.copyWith(
      bgMode: 'custom',
      customImagePath: path,
    );
    await _updateConfig(next, refreshStaticIfEnabled: true);
  }

  List<PrayerMoment> _nextTwoPrayers() {
    final today = widget.prayer.today(_prefs);
    final tomorrow = widget.prayer.tomorrow(_prefs);
    final all = [...today.prayers, ...tomorrow.prayers];
    return all.where((p) => p.time.isAfter(_now)).take(2).toList();
  }

  String _formatCountdown(Duration diff) {
    final secsTotal = diff.isNegative ? 0 : diff.inSeconds;
    final h = secsTotal ~/ 3600;
    final m = (secsTotal % 3600) ~/ 60;
    final s = secsTotal % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final item = LockScreenWallpaperService.resolveCurrentItem(_config);
    final nextPrayers = _nextTwoPrayers();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            const ZekrniHeader(
              title: 'شاشة القفل بالآيات والمواقيت',
              subtitle: 'تظهر الآية ومواقيت الصلاة مباشرة على شاشة القفل بدون كارت إشعار',
              showSearch: false,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  // 1. Live Phone Lock Screen Preview
                  _buildPreviewSection(item, nextPrayers, isDark),
                  const SizedBox(height: 16),

                  // 2. Primary Activation Actions
                  _buildActivationCard(isDark),
                  const SizedBox(height: 14),

                  // 3. Background Chooser
                  _buildBackgroundChooserCard(isDark),
                  const SizedBox(height: 14),

                  // 4. Content & Position Customization
                  _buildCustomizationCard(item, isDark),
                  const SizedBox(height: 14),

                  // 5. Xiaomi HyperOS / MIUI Helpful Tip
                  _buildXiaomiTipCard(isDark),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewSection(
    LockScreenItem item,
    List<PrayerMoment> nextPrayers,
    bool isDark,
  ) {
    final dateStr = DateFormat('EEEE، d MMMM', 'ar').format(_now);
    final clockStr = DateFormat('h:mm', 'en').format(_now);

    return Column(
      children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('ساعة في المنتصف', style: TextStyle(fontSize: 12)),
                selected: !_previewXiaomiClock,
                onSelected: (_) => setState(() => _previewXiaomiClock = false),
              ),
              ChoiceChip(
                label: const Text('ساعة شاومي (يسار)', style: TextStyle(fontSize: 12)),
                selected: _previewXiaomiClock,
                onSelected: (_) => setState(() => _previewXiaomiClock = true),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 256,
            height: 520,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                color: isDark ? Colors.white24 : Colors.black87,
                width: 5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(27),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final h = constraints.maxHeight;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildPreviewBackgroundImage(),
                      if (_config.topScrimOpacity > 0.01)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: h * 0.56,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.55, 1.0],
                                colors: [
                                  Color.fromRGBO(
                                    4,
                                    10,
                                    20,
                                    _config.topScrimOpacity,
                                  ),
                                  Color.fromRGBO(
                                    4,
                                    10,
                                    20,
                                    _config.topScrimOpacity * 0.65,
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      // Simulated System Lock Clock
                      if (!_previewXiaomiClock)
                        Positioned(
                          top: h * 0.075,
                          left: 0,
                          right: 0,
                          child: Column(
                            children: [
                              Text(
                                dateStr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  fontFamily: 'Cairo',
                                  shadows: [
                                    Shadow(blurRadius: 6, color: Colors.black54),
                                  ],
                                ),
                              ),
                              Text(
                                clockStr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 48,
                                  height: 1.05,
                                  fontWeight: FontWeight.w800,
                                  shadows: [
                                    Shadow(blurRadius: 10, color: Colors.black45),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Positioned(
                          top: h * 0.08,
                          left: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                clockStr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 38,
                                  height: 1.0,
                                  fontWeight: FontWeight.w600,
                                  shadows: [
                                    Shadow(blurRadius: 8, color: Colors.black45),
                                  ],
                                ),
                              ),
                              Text(
                                DateFormat('MM/dd E', 'en').format(_now).toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  shadows: [
                                    Shadow(blurRadius: 6, color: Colors.black45),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Rendered Lock Screen Ayah + Prayer Times Overlay Preview
                      if (_config.layoutStyle == 'xiaomi_top_right')
                        Positioned(
                          top: h * _config.verticalOffsetRatio,
                          left: w * 0.48,
                          right: w * 0.055,
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item.lockHeader,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    fontSize: 8.4 * _config.fontScale,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                    shadows: const [
                                      Shadow(
                                        blurRadius: 4,
                                        offset: Offset(0, 1),
                                        color: Colors.black87,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.text,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.0 * _config.fontScale,
                                    fontFamily: item.type == LockScreenItemType.quran
                                        ? 'AmiriQuran'
                                        : 'Amiri',
                                    height: 1.35,
                                    shadows: const [
                                      Shadow(
                                        blurRadius: 5,
                                        offset: Offset(0, 1),
                                        color: Colors.black,
                                      ),
                                    ],
                                  ),
                                ),
                                if (_config.showPrayerTimes && nextPrayers.isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    '${nextPrayers.first.name} ${DateFormat('h:mm a', 'ar').format(nextPrayers.first.time)} • ${_formatCountdown(nextPrayers.first.time.difference(_now))}',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.95),
                                      fontSize: 8.0 * _config.fontScale,
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      shadows: const [
                                        Shadow(
                                          blurRadius: 4,
                                          offset: Offset(0, 1),
                                          color: Colors.black87,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      else
                        Positioned(
                          top: h * _config.verticalOffsetRatio,
                          left: w * 0.055,
                          right: w * 0.055,
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Right Column: Ayah / Hadith
                                Expanded(
                                  flex: _config.showPrayerTimes ? 58 : 100,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        item.lockHeader,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.94),
                                          fontSize: 9.0 * _config.fontScale,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: 'Cairo',
                                          shadows: const [
                                            Shadow(
                                              blurRadius: 4,
                                              offset: Offset(0, 1),
                                              color: Colors.black87,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        item.text,
                                        maxLines: 5,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.0 * _config.fontScale,
                                          fontFamily: item.type == LockScreenItemType.quran
                                              ? 'AmiriQuran'
                                              : 'Amiri',
                                          height: 1.38,
                                          shadows: const [
                                            Shadow(
                                              blurRadius: 5,
                                              offset: Offset(0, 1),
                                              color: Colors.black,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_config.showPrayerTimes && nextPrayers.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  // Left Column: Next 2 Prayers + Countdown
                                  Expanded(
                                    flex: 42,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (final p in nextPrayers)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 3),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    '${p.name} ${DateFormat('h:mm a', 'ar').format(p.time)}',
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: Colors.white.withValues(alpha: 0.95),
                                                      fontSize: 8.2 * _config.fontScale,
                                                      fontFamily: 'Cairo',
                                                      fontWeight: FontWeight.w600,
                                                      shadows: const [
                                                        Shadow(
                                                          blurRadius: 4,
                                                          offset: Offset(0, 1),
                                                          color: Colors.black87,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                                Icon(
                                                  p.key == 'maghrib' ||
                                                          p.key == 'isha' ||
                                                          p.key == 'fajr'
                                                      ? Icons.nightlight_round
                                                      : Icons.wb_twilight_rounded,
                                                  color: Colors.white.withValues(alpha: 0.92),
                                                  size: 10 * _config.fontScale,
                                                ),
                                              ],
                                            ),
                                          ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatCountdown(
                                            nextPrayers.first.time.difference(_now),
                                          ),
                                          textDirection: TextDirection.ltr,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.2 * _config.fontScale,
                                            fontWeight: FontWeight.w800,
                                            fontFamily: 'Cairo',
                                            shadows: const [
                                              Shadow(
                                                blurRadius: 5,
                                                offset: Offset(0, 1),
                                                color: Colors.black87,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      // Bottom swipe hint
                      Positioned(
                        bottom: 14,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Text(
                            'اسحب لأعلى للفتح',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 10,
                              fontFamily: 'Cairo',
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewBackgroundImage() {
    if (_config.bgMode == 'custom' &&
        _config.customImagePath != null &&
        !kIsWeb) {
      final file = File(_config.customImagePath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Image.asset(
            _config.presetAsset,
            fit: BoxFit.cover,
          ),
        );
      }
    }
    return Image.asset(
      _config.presetAsset,
      // The preset JPEGs are 1376x768 (4.2 MB decoded each); the preview is
      // 256 logical pixels wide, so 768 is already generous.
      cacheWidth: 768,
      fit: BoxFit.cover,
    );
  }

  Widget _buildActivationCard(bool isDark) {
    return FatimidCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _activateLiveWallpaper,
            icon: const Icon(Icons.wallpaper_rounded),
            label: const Text(
              'تفعيل الخلفية الحية لشاشة القفل (عدّاد مباشر + آية كل ساعة)',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _isApplyingStatic ? null : _applyStaticWallpaperNow,
            icon: _isApplyingStatic
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.screen_lock_portrait_rounded),
            label: Text(
              _config.autoStaticEnabled
                  ? 'تحديث صورة شاشة القفل الآن (مفعل كل ساعة ✓)'
                  : 'تعيين كخلفية شاشة القفل الآن (تحديث تلقائي كل ساعة)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
            ),
          ),
          if (_config.autoStaticEnabled) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  await widget.wallpaperService.disableAutoStaticUpdate(_config);
                  if (mounted) {
                    setState(() {
                      _config = _config.copyWith(autoStaticEnabled: false);
                    });
                  }
                },
                child: const Text(
                  'إيقاف التحديث التلقائي لصورة القفل',
                  style: TextStyle(fontSize: 11.5, color: Colors.redAccent),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBackgroundChooserCard(bool isDark) {
    return FatimidCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
                Flexible(
                  child: Text(
                    'خلفية شاشة القفل',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _pickCustomPhoto,
                icon: const Icon(Icons.photo_library_outlined, size: 17),
                label: const Text('صورتك من المعرض', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 84,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                if (_config.customImagePath != null &&
                    !kIsWeb &&
                    File(_config.customImagePath!).existsSync())
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: _BackgroundThumb(
                      label: 'صورتي',
                      selected: _config.bgMode == 'custom',
                      image: ResizeImage(
                        FileImage(File(_config.customImagePath!)),
                        width: 204,
                      ),
                      onTap: () => _updateConfig(
                        _config.copyWith(bgMode: 'custom'),
                        refreshStaticIfEnabled: true,
                      ),
                    ),
                  ),
                for (final preset in lockScreenPresets)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: _BackgroundThumb(
                      label: preset.label,
                      selected:
                          _config.bgMode == 'preset' &&
                          _config.presetAsset == preset.assetPath,
                      // Thumbnails are 68 px wide; without this each preset
                      // decodes its full 1376x768 source (4.2 MB) into the
                      // image cache for a 68 px box.
                      image: ResizeImage(
                        AssetImage(preset.assetPath),
                        width: 204,
                      ),
                      onTap: () => _updateConfig(
                        _config.copyWith(
                          bgMode: 'preset',
                          presetAsset: preset.assetPath,
                        ),
                        refreshStaticIfEnabled: true,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomizationCard(LockScreenItem item, bool isDark) {
    return FatimidCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'التنسيق والمحتوى',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
              ),
              TextButton.icon(
                onPressed: () => _updateConfig(
                  _config.copyWith(manualSeed: _config.manualSeed + 1),
                  refreshStaticIfEnabled: true,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('تغيير الآية الآن', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('آيات وأحاديث'),
                selected: _config.contentType == 'both',
                onSelected: (_) => _updateConfig(
                  _config.copyWith(contentType: 'both'),
                  refreshStaticIfEnabled: true,
                ),
              ),
              ChoiceChip(
                label: const Text('آيات قرآنية فقط'),
                selected: _config.contentType == 'quran',
                onSelected: (_) => _updateConfig(
                  _config.copyWith(contentType: 'quran'),
                  refreshStaticIfEnabled: true,
                ),
              ),
              ChoiceChip(
                label: const Text('أحاديث نبوية فقط'),
                selected: _config.contentType == 'hadith',
                onSelected: (_) => _updateConfig(
                  _config.copyWith(contentType: 'hadith'),
                  refreshStaticIfEnabled: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'نمط الموضع على الشاشة:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('تحت الساعة (مثل التصميم)'),
                selected: _config.layoutStyle == 'under_clock',
                onSelected: (_) {
                  setState(() => _previewXiaomiClock = false);
                  _updateConfig(
                    _config.copyWith(
                      layoutStyle: 'under_clock',
                      verticalOffsetRatio: 0.27,
                    ),
                    refreshStaticIfEnabled: true,
                  );
                },
              ),
              ChoiceChip(
                label: const Text('قصاد ساعة شاومي (أعلى اليمين)'),
                selected: _config.layoutStyle == 'xiaomi_top_right',
                onSelected: (_) {
                  setState(() => _previewXiaomiClock = true);
                  _updateConfig(
                    _config.copyWith(
                      layoutStyle: 'xiaomi_top_right',
                      verticalOffsetRatio: 0.10,
                    ),
                    refreshStaticIfEnabled: true,
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'عرض مواقيت الصلاة والعدّاد بجانب الآية',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            subtitle: const Text(
              'يعرض الصلاتين القادمتين مع الوقت المتبقي كما في التصميم',
              style: TextStyle(fontSize: 11.5),
            ),
            value: _config.showPrayerTimes,
            onChanged: (val) => _updateConfig(
              _config.copyWith(showPrayerTimes: val),
              refreshStaticIfEnabled: true,
            ),
          ),
          const Divider(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
                Flexible(
                  child: Text(
                    'الموضع الرأسي على الشاشة',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              Wrap(
                spacing: 6,
                children: [
                  _MiniPresetButton(
                    label: 'تحت الساعة',
                    selected: (_config.verticalOffsetRatio - 0.27).abs() < 0.03,
                    onTap: () => _updateConfig(
                      _config.copyWith(verticalOffsetRatio: 0.27),
                      refreshStaticIfEnabled: true,
                    ),
                  ),
                  _MiniPresetButton(
                    label: 'أسفل قليلاً',
                    selected: (_config.verticalOffsetRatio - 0.36).abs() < 0.03,
                    onTap: () => _updateConfig(
                      _config.copyWith(verticalOffsetRatio: 0.36),
                      refreshStaticIfEnabled: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Slider(
            value: _config.verticalOffsetRatio,
            min: 0.10,
            max: 0.52,
            onChanged: (val) => setState(
              () => _config = _config.copyWith(verticalOffsetRatio: val),
            ),
            onChangeEnd: (val) => _updateConfig(
              _config.copyWith(verticalOffsetRatio: val),
              refreshStaticIfEnabled: true,
            ),
          ),
          const Text(
            'حجم الخط',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          ),
          Slider(
            value: _config.fontScale,
            min: 0.80,
            max: 1.25,
            onChanged: (val) =>
                setState(() => _config = _config.copyWith(fontScale: val)),
            onChangeEnd: (val) => _updateConfig(
              _config.copyWith(fontScale: val),
              refreshStaticIfEnabled: true,
            ),
          ),
          const Text(
            'تعتيم خفيف لوضوح النص الأبيض فوق السماء',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          ),
          Slider(
            value: _config.topScrimOpacity,
            min: 0.0,
            max: 0.65,
            onChanged: (val) => setState(
              () => _config = _config.copyWith(topScrimOpacity: val),
            ),
            onChangeEnd: (val) => _updateConfig(
              _config.copyWith(topScrimOpacity: val),
              refreshStaticIfEnabled: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildXiaomiTipCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline, color: Colors.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'ملاحظة لهواتف شاومي (HyperOS / MIUI): لضمان عدم تغير الخلفية من النظام تلقائياً، تأكد من إيقاف "تبديل خلفيات شاشة القفل (Wallpaper Carousel)" من إعدادات شاشة القفل.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackgroundThumb extends StatelessWidget {
  const _BackgroundThumb({
    required this.label,
    required this.selected,
    required this.image,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final ImageProvider image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 68,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? const Color(0xFF0D9488) : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(image: image, fit: BoxFit.cover),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  color: Colors.black54,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPresetButton extends StatelessWidget {
  const _MiniPresetButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF0D9488).withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFF0D9488) : Colors.grey.withValues(alpha: 0.4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: selected ? const Color(0xFF0D9488) : null,
          ),
        ),
      ),
    );
  }
}
