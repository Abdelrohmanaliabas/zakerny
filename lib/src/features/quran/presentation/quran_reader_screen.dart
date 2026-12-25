import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/ui/app_fullscreen_state.dart';
import '../../../core/widgets/fatimid_decorations.dart';
import '../../../core/widgets/state_views.dart';
import '../../recitations/application/recitations_controller.dart';
import '../../recitations/domain/recitation_models.dart';
import '../../recitations/presentation/widgets/reciter_avatar.dart';
import '../application/quran_controller.dart';
import '../domain/quran_models.dart';
import 'screens/quran_tv_channel_screen.dart';
import 'widgets/ayah_tafsir_sheet.dart';
import 'widgets/quran_auto_scroll_dock.dart';

class QuranReaderScreen extends StatefulWidget {
  const QuranReaderScreen({
    super.key,
    required this.controller,
    required this.surahId,
    this.initialAyahNumber,
    this.recitationsController,
  });

  final QuranController controller;
  final int surahId;
  final int? initialAyahNumber;
  final RecitationsController? recitationsController;

  @override
  State<QuranReaderScreen> createState() => _QuranReaderScreenState();
}

class _QuranReaderScreenState extends State<QuranReaderScreen>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _pageKeys = {};
  final Map<String, GlobalKey> _cardKeys = {};
  final Map<int, GlobalKey> _surahKeys = {};

  List<Surah> _allSurahs = [];
  List<Surah> _displayedSurahs = [];
  late Surah _currentVisibleSurah;
  bool _isLoading = true;
  String? _errorMessage;

  late double _fontSize;
  late bool _isMushafMode;
  int? _selectedAyahNumber;
  int? _selectedSurahId;
  bool _didScrollToInitialAyah = false;

  StreamSubscription<PlayerState>? _audioSub;
  List<Reciter> _availableReciters = [];
  Reciter? _selectedReciter;

  Ticker? _scrollTicker;
  Duration _lastElapsed = Duration.zero;
  bool _isFullScreenAutoScroll = false;
  bool _isAutoScrolling = false;
  bool _isAutoScrollPaused = false;
  bool _isContentHovered = false;
  bool _isHudHovered = false;
  bool _isHoverPaused = false;
  bool _isUserDragging = false;
  bool _pauseOnHover = true;
  bool _isHudCollapsed = false;
  late double _scrollSpeed;
  DateTime _lastTitleUpdate = DateTime.now();

  static const List<double> _speedPresets = [
    30.0, // 0.5x بطيء
    45.0, // 0.7x هادئ
    65.0, // 1.0x متوازن
    90.0, // 1.4x متوسط
    120.0, // 1.8x سريع
    160.0, // 2.5x سريع جداً
    200.0, // 3.0x أقصى سرعة
  ];

  int? get _targetInitialAyahNumber {
    if (widget.initialAyahNumber != null && widget.initialAyahNumber! > 0) {
      return widget.initialAyahNumber;
    }
    final lastRead = widget.controller.lastRead();
    if (lastRead != null && lastRead.surahId == widget.surahId) {
      return lastRead.ayahNumber;
    }
    final bookmarks = widget.controller.bookmarks();
    final match =
        bookmarks.where((b) => b.surahId == widget.surahId).firstOrNull;
    if (match != null) {
      return match.ayahNumber;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _fontSize = widget.controller.getFontSize();
    _isMushafMode = widget.controller.getMushafMode();
    _selectedAyahNumber = _targetInitialAyahNumber;
    _selectedSurahId = widget.surahId;
    _scrollSpeed = widget.controller.getAutoScrollSpeed();
    _scrollTicker = createTicker(_onScrollTick);

    _loadData();
    _loadReciters();
    _scrollController.addListener(_onScroll);
    _audioSub = widget.recitationsController?.playerStateStream.listen((_) {
      if (mounted) setState(() {});
    });
    widget.recitationsController?.activeRecitationNotifier
        .addListener(_onAudioNotifierChanged);
  }

  @override
  void didUpdateWidget(covariant QuranReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAyahNumber != widget.initialAyahNumber &&
        widget.initialAyahNumber != null) {
      _selectedAyahNumber = widget.initialAyahNumber;
      _didScrollToInitialAyah = false;
      _scheduleInitialAyahScroll();
    }
  }

  void _onAudioNotifierChanged() {
    if (!mounted) return;
    final active = widget.recitationsController?.activeRecitation;
    if (active != null && active.ayahNumber != null) {
      _selectedSurahId = active.surah.id;
      _selectedAyahNumber = active.ayahNumber;
      if (!_displayedSurahs.any((s) => s.id == active.surah.id)) {
        final match = _allSurahs.where((s) => s.id == active.surah.id).firstOrNull;
        if (match != null) {
          _displayedSurahs.add(match);
        }
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    AppFullscreenState.setFullscreen(false);
    _scrollTicker?.dispose();
    if (_isFullScreenAutoScroll) {
      try {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } catch (_) {}
    }
    _audioSub?.cancel();
    widget.recitationsController?.activeRecitationNotifier
        .removeListener(_onAudioNotifierChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollTick(Duration elapsed) {
    if (!_isAutoScrolling ||
        _isAutoScrollPaused ||
        (_pauseOnHover && _isHoverPaused) ||
        _isUserDragging) {
      _lastElapsed = elapsed;
      return;
    }
    if (_lastElapsed == Duration.zero) {
      _lastElapsed = elapsed;
      return;
    }
    final dt = (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.04) return;

    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final maxExtent = position.maxScrollExtent;
    final current = position.pixels;

    if (current >= maxExtent) {
      final lastDisplayed = _displayedSurahs.lastOrNull;
      if (lastDisplayed != null && lastDisplayed.id < 114) {
        _appendNextSurah();
      } else {
        _togglePauseAutoScroll();
      }
      return;
    }

    final delta = _scrollSpeed * dt;
    final nextPos = (current + delta).clamp(0.0, maxExtent);
    _scrollController.jumpTo(nextPos);
  }

  void _updateHoverState() {
    final shouldPause = _isContentHovered || _isHudHovered;
    if (_isHoverPaused != shouldPause) {
      setState(() {
        _isHoverPaused = shouldPause;
      });
    }
  }

  void _startAutoScroll() {
    AppFullscreenState.setFullscreen(true);
    setState(() {
      _isFullScreenAutoScroll = true;
      _isAutoScrolling = true;
      _isAutoScrollPaused = false;
      _isContentHovered = false;
      _isHudHovered = false;
      _isHoverPaused = false;
      _isHudCollapsed = false;
      _lastElapsed = Duration.zero;
    });
    if (!(_scrollTicker?.isTicking ?? false)) {
      _scrollTicker?.start();
    }
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {}
  }

  void _stopAutoScroll() {
    AppFullscreenState.setFullscreen(false);
    setState(() {
      _isFullScreenAutoScroll = false;
      _isAutoScrolling = false;
      _isAutoScrollPaused = false;
      _isContentHovered = false;
      _isHudHovered = false;
      _isHoverPaused = false;
      _isHudCollapsed = false;
    });
    if (_scrollTicker?.isTicking ?? false) {
      _scrollTicker?.stop();
    }
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
  }

  void _togglePauseAutoScroll() {
    final nextPaused = !_isAutoScrollPaused;
    AppFullscreenState.setFullscreen(!nextPaused && _isFullScreenAutoScroll);
    setState(() {
      _isAutoScrollPaused = nextPaused;
      _lastElapsed = Duration.zero;
    });
  }

  void _setSpeed(double newSpeed) {
    setState(() {
      _scrollSpeed = newSpeed.clamp(20.0, 220.0);
    });
    widget.controller.setAutoScrollSpeed(_scrollSpeed);
  }

  void _increaseSpeed() {
    final next = _speedPresets.firstWhere(
      (s) => s > _scrollSpeed + 2,
      orElse: () => (_scrollSpeed + 20.0).clamp(20.0, 220.0),
    );
    _setSpeed(next);
  }

  void _decreaseSpeed() {
    final prev = _speedPresets.lastWhere(
      (s) => s < _scrollSpeed - 2,
      orElse: () => (_scrollSpeed - 20.0).clamp(20.0, 220.0),
    );
    _setSpeed(prev);
  }

  String get _speedLabel {
    final ratio = _scrollSpeed / 65.0;
    return '${ratio.toStringAsFixed(1)}x';
  }

  Future<T?> _pauseDuring<T>(Future<T?> Function() action) async {
    final wasScrolling = _isAutoScrolling && !_isAutoScrollPaused;
    if (wasScrolling) {
      _isAutoScrollPaused = true;
    }
    try {
      return await action();
    } finally {
      if (wasScrolling && mounted) {
        setState(() {
          _isAutoScrollPaused = false;
          _lastElapsed = Duration.zero;
        });
      }
    }
  }

  void _showAutoScrollSettingsDialog() {
    _pauseDuring(() async {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (bottomSheetContext) {
          return StatefulBuilder(
            builder: (context, setModalState) {
              final theme = Theme.of(context);
              final colorScheme = theme.colorScheme;
              final ratio = _scrollSpeed / 65.0;

              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 18,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(
                            Icons.speed_rounded,
                            color: colorScheme.primary,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'إعدادات التمرير التلقائي',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${ratio.toStringAsFixed(1)}x • ${_scrollSpeed.round()} px/s',
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'سرعة التمرير',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: _scrollSpeed > 20.0
                                ? () {
                                    _decreaseSpeed();
                                    setModalState(() {});
                                  }
                                : null,
                          ),
                          Expanded(
                            child: Slider(
                              value: _scrollSpeed.clamp(20.0, 220.0),
                              min: 20.0,
                              max: 220.0,
                              divisions: 20,
                              label: '${(_scrollSpeed / 65.0).toStringAsFixed(1)}x',
                              onChanged: (val) {
                                _setSpeed(val);
                                setModalState(() {});
                              },
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: _scrollSpeed < 220.0
                                ? () {
                                    _increaseSpeed();
                                    setModalState(() {});
                                  }
                                : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SpeedPresetChip(
                            label: '0.5x بطيء',
                            selected: (_scrollSpeed - 30.0).abs() < 3,
                            onTap: () {
                              _setSpeed(30.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '0.7x هادئ',
                            selected: (_scrollSpeed - 45.0).abs() < 3,
                            onTap: () {
                              _setSpeed(45.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '1.0x متوازن',
                            selected: (_scrollSpeed - 65.0).abs() < 3,
                            onTap: () {
                              _setSpeed(65.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '1.4x متوسط',
                            selected: (_scrollSpeed - 90.0).abs() < 3,
                            onTap: () {
                              _setSpeed(90.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '1.8x سريع',
                            selected: (_scrollSpeed - 120.0).abs() < 3,
                            onTap: () {
                              _setSpeed(120.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '2.5x سريع جداً',
                            selected: (_scrollSpeed - 160.0).abs() < 3,
                            onTap: () {
                              _setSpeed(160.0);
                              setModalState(() {});
                            },
                          ),
                          SpeedPresetChip(
                            label: '3.0x أقصى سرعة',
                            selected: (_scrollSpeed - 200.0).abs() < 3,
                            onTap: () {
                              _setSpeed(200.0);
                              setModalState(() {});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'إيقاف مؤقت عند التمرير بالفأرة (Hover)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        subtitle: const Text(
                          'يوقف التمرير تلقائياً عند وضع مؤشر الفأرة فوق الآيات لاستيعاب القراءة، ويُستأنف فور إبعاد المؤشر.',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _pauseOnHover,
                        onChanged: (val) {
                          setState(() => _pauseOnHover = val);
                          setModalState(() {});
                        },
                      ),
                      const SizedBox(height: 16),
                      if (!_isFullScreenAutoScroll)
                        FilledButton.icon(
                          icon: const Icon(Icons.fullscreen_rounded),
                          label: const Text('بدء التمرير بملء الشاشة'),
                          onPressed: () {
                            Navigator.pop(bottomSheetContext);
                            _startAutoScroll();
                          },
                        )
                      else
                        FilledButton(
                          onPressed: () => Navigator.pop(bottomSheetContext),
                          child: const Text('تم'),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    });
  }

  Future<void> _loadData() async {
    try {
      final surahs = await widget.controller.loadSurahs();
      if (!mounted) return;

      final initialIndex = surahs.indexWhere((s) => s.id == widget.surahId);
      final validIndex = initialIndex >= 0 ? initialIndex : 0;
      final initialSurah = surahs[validIndex];

      setState(() {
        _allSurahs = surahs;
        _displayedSurahs = [initialSurah];
        _currentVisibleSurah = initialSurah;
        _isLoading = false;
      });

      _scheduleInitialAyahScroll();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadReciters() async {
    final controller = widget.recitationsController;
    if (controller == null) return;
    try {
      final reciters = await controller.loadReciters();
      if (!mounted) return;
      final savedId = widget.controller.getPreferredReciterId();
      final current = reciters.where((r) => r.id == savedId).firstOrNull ??
          reciters.firstOrNull;
      setState(() {
        _availableReciters = reciters;
        _selectedReciter = current;
      });
    } catch (_) {}
  }

  void _showReciterPicker({VoidCallback? onSelected}) {
    _pauseDuring(() => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (pickerContext) {
        return SafeArea(
          child: DraggableScrollableSheet(
            initialChildSize: 0.65,
            minChildSize: 0.4,
            maxChildSize: 0.85,
            expand: false,
            builder: (context, scrollController) {
              return Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.record_voice_over_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'اختر القارئ المفضل لتلاوة المصحف',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: _availableReciters.length,
                      itemBuilder: (context, index) {
                        final reciter = _availableReciters[index];
                        final isSelected = _selectedReciter?.id == reciter.id;
                        return ListTile(
                          leading: ReciterAvatar(
                            reciter: reciter,
                            size: 42,
                          ),
                          title: Text(
                            reciter.name,
                            style: TextStyle(
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ),
                          subtitle: Text(
                            'المصحف المرتل • ${_arabicDigits(reciter.surahs.length)} سورة',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          trailing: isSelected
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                          onTap: () {
                            setState(() {
                              _selectedReciter = reciter;
                            });
                            widget.controller
                                .setPreferredReciterId(reciter.id);
                            Navigator.pop(pickerContext);
                            onSelected?.call();
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    ));
  }

  Future<void> _toggleSurahPlay(Surah surah) async {
    final controller = widget.recitationsController;
    if (controller == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('خدمة التلاوات الصوتية غير متاحة')),
      );
      return;
    }
    try {
      final reciter = _selectedReciter ??
          _availableReciters.firstOrNull ??
          (await controller.loadReciters()).first;
      _selectedReciter = reciter;
      await controller.togglePlayPauseSurahById(surah.id, reciterId: reciter.id);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تشغيل تلاوة السورة: $e')),
        );
      }
    }
  }

  ({Surah surah, Ayah ayah})? _findAdjacentAyah(
    Surah surah,
    Ayah ayah, {
    required int step,
  }) {
    final surahIdx = _allSurahs.indexWhere((s) => s.id == surah.id);
    if (surahIdx == -1) {
      final localIdx = surah.ayahs.indexWhere((a) => a.number == ayah.number);
      final targetIdx = localIdx + step;
      if (targetIdx >= 0 && targetIdx < surah.ayahs.length) {
        return (surah: surah, ayah: surah.ayahs[targetIdx]);
      }
      return null;
    }

    final ayahIdx = surah.ayahs.indexWhere((a) => a.number == ayah.number);
    if (ayahIdx == -1) return null;

    final nextAyahIdx = ayahIdx + step;
    if (nextAyahIdx >= 0 && nextAyahIdx < surah.ayahs.length) {
      return (surah: surah, ayah: surah.ayahs[nextAyahIdx]);
    }

    final nextSurahIdx = surahIdx + step;
    if (nextSurahIdx >= 0 && nextSurahIdx < _allSurahs.length) {
      final adjacentSurah = _allSurahs[nextSurahIdx];
      if (adjacentSurah.ayahs.isNotEmpty) {
        return (
          surah: adjacentSurah,
          ayah: step > 0 ? adjacentSurah.ayahs.first : adjacentSurah.ayahs.last,
        );
      }
    }
    return null;
  }

  Future<void> _playAyahFromQueue(
    Reciter reciter,
    Surah surah,
    Ayah ayah,
  ) async {
    final controller = widget.recitationsController;
    if (controller == null) return;

    final nextTarget = _findAdjacentAyah(surah, ayah, step: 1);
    final prevTarget = _findAdjacentAyah(surah, ayah, step: -1);

    await controller.playAyah(
      reciter: reciter,
      surahId: surah.id,
      surahName: surah.name,
      ayahNumber: ayah.number,
      globalNumber: ayah.globalNumber,
      onNext: nextTarget != null
          ? () => _playAyahFromQueue(reciter, nextTarget.surah, nextTarget.ayah)
          : null,
      onPrevious: prevTarget != null
          ? () => _playAyahFromQueue(reciter, prevTarget.surah, prevTarget.ayah)
          : null,
    );
  }

  Future<void> _toggleAyahPlay(Surah surah, Ayah ayah) async {
    final controller = widget.recitationsController;
    if (controller == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('خدمة التلاوات الصوتية غير متاحة')),
      );
      return;
    }
    try {
      final reciter = _selectedReciter ??
          _availableReciters.firstOrNull ??
          (await controller.loadReciters()).first;
      _selectedReciter = reciter;

      final nextTarget = _findAdjacentAyah(surah, ayah, step: 1);
      final prevTarget = _findAdjacentAyah(surah, ayah, step: -1);

      await controller.togglePlayPauseAyah(
        reciter: reciter,
        surahId: surah.id,
        surahName: surah.name,
        ayahNumber: ayah.number,
        globalNumber: ayah.globalNumber,
        onNext: nextTarget != null
            ? () => _playAyahFromQueue(reciter, nextTarget.surah, nextTarget.ayah)
            : null,
        onPrevious: prevTarget != null
            ? () => _playAyahFromQueue(reciter, prevTarget.surah, prevTarget.ayah)
            : null,
      );
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تشغيل الآية: $e')),
        );
      }
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    // 1. Continuous scroll: Append next surah when approaching bottom
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll - 600) {
      _appendNextSurah();
    }

    // 2. Track which surah is currently visible in viewport to update AppBar title
    // During active auto-scroll, throttle this check to once every 1200ms
    // to avoid calling expensive localToGlobal coordinate traversals on every frame!
    if (!_isAutoScrolling) {
      _updateVisibleSurahTitle();
    } else {
      final now = DateTime.now();
      if (now.difference(_lastTitleUpdate).inMilliseconds >= 1200) {
        _lastTitleUpdate = now;
        _updateVisibleSurahTitle();
      }
    }
  }

  void _appendNextSurah() {
    if (_displayedSurahs.isEmpty || _allSurahs.isEmpty) return;
    final lastDisplayed = _displayedSurahs.last;
    final nextIndex = _allSurahs.indexWhere((s) => s.id == lastDisplayed.id) + 1;

    if (nextIndex < _allSurahs.length) {
      final nextSurah = _allSurahs[nextIndex];
      if (!_displayedSurahs.any((s) => s.id == nextSurah.id)) {
        setState(() {
          _displayedSurahs.add(nextSurah);
        });
      }
    }
  }

  void _updateVisibleSurahTitle() {
    for (final surah in _displayedSurahs.reversed) {
      final key = _surahKeys[surah.id];
      final context = key?.currentContext;
      if (context != null) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          final pos = box.localToGlobal(Offset.zero);
          if (pos.dy <= 240) {
            if (_currentVisibleSurah.id != surah.id) {
              setState(() {
                _currentVisibleSurah = surah;
              });
            }
            break;
          }
        }
      }
    }
  }

  void _scheduleInitialAyahScroll([int retryCount = 0]) {
    final targetAyah = _targetInitialAyahNumber;
    if (targetAyah == null || targetAyah <= 1) return;
    if (_didScrollToInitialAyah) return;

    void attemptScroll() {
      if (!mounted || _didScrollToInitialAyah) return;
      GlobalKey? key;
      if (_isMushafMode) {
        final surah = _displayedSurahs.where((s) => s.id == widget.surahId).firstOrNull;
        final ayah = surah?.ayahs.where((a) => a.number == targetAyah).firstOrNull;
        final page = ayah?.page ?? 1;
        key = _pageKeys['${widget.surahId}-$page'];
      } else {
        key = _cardKeys['${widget.surahId}-$targetAyah'];
      }
      final context = key?.currentContext;
      if (context != null && context.mounted) {
        _didScrollToInitialAyah = true;
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOutCubic,
          alignment: 0.12,
        );
      } else if (retryCount < 12) {
        Future.delayed(const Duration(milliseconds: 60), () {
          if (mounted && !_didScrollToInitialAyah) {
            attemptScroll();
          }
        });
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attemptScroll());
  }

  void _onAyahTapped(Surah surah, Ayah ayah) {
    if (_isFullScreenAutoScroll) {
      _togglePauseAutoScroll();
      return;
    }
    setState(() {
      _selectedSurahId = surah.id;
      _selectedAyahNumber = ayah.number;
    });
    widget.controller.saveLastRead(surah, ayah);
    _showAyahActionSheet(surah, ayah);
  }

  void _openTafsirSheet(Surah surah, Ayah ayah, String displayText) {
    _pauseDuring(() => AyahTafsirSheet.show(
      context,
      surah: surah,
      ayah: ayah,
      tafsirService: widget.controller.tafsirService,
      displayText: displayText,
    ));
  }

  void _showAyahActionSheet(Surah surah, Ayah ayah) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final displayText = _getAyahTextWithoutBasmalah(surah.id, ayah.number, ayah.text);

    _pauseDuring(() => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final reciterName =
                _selectedReciter?.name ?? 'الشيخ مشاري راشد العفاسي';
            final isAyahPlaying = widget.recitationsController?.isAyahPlaying(
                  surah.id,
                  ayah.number,
                ) ??
                false;
            final isSurahPlaying = widget.recitationsController?.isSurahPlaying(
                  surah.id,
                ) ??
                false;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${surah.name} • آية ${_arabicDigits(ayah.number)}',
                            style: TextStyle(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (ayah.juz != null)
                          Text(
                            'الجزء ${_arabicDigits(ayah.juz!)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        displayText,
                        textAlign: TextAlign.justify,
                        textDirection: TextDirection.rtl,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFamily: 'Amiri',
                          fontSize: 20,
                          height: 2.1,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Audio Playback Card with Play Triangle
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.22),
                          width: 1.2,
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              // Prominent Play Triangle Button
                              InkWell(
                                onTap: () async {
                                  await _toggleAyahPlay(surah, ayah);
                                  setSheetState(() {});
                                },
                                borderRadius: BorderRadius.circular(25),
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        colorScheme.primary,
                                        colorScheme.secondary,
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: colorScheme.primary
                                            .withValues(alpha: 0.35),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    isAyahPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isAyahPlaying
                                          ? 'جارٍ تلاوة الآية ${_arabicDigits(ayah.number)}...'
                                          : 'استماع للآية ${_arabicDigits(ayah.number)}',
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'بصوت $reciterName',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _showReciterPicker(
                                  onSelected: () => setSheetState(() {}),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  side: BorderSide(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.3),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.tune_rounded, size: 16),
                                label: const Text(
                                  'القارئ',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Divider(
                            height: 1,
                            thickness: 0.8,
                            color: colorScheme.outlineVariant
                                .withValues(alpha: 0.4),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.verified_outlined,
                                    size: 14,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'تلاوة صحيحة ومتقنة بالأحكام',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.85),
                                    ),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () async {
                                  await _toggleSurahPlay(surah);
                                  setSheetState(() {});
                                },
                                style: TextButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: Icon(
                                  isSurahPlaying
                                      ? Icons.pause_circle_outline
                                      : Icons.playlist_play_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  isSurahPlaying
                                      ? 'إيقاف السورة'
                                      : 'تشغيل السورة كاملة',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _ActionButton(
                            icon: isAyahPlaying
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_arrow_rounded,
                            label: isAyahPlaying ? 'إيقاف' : 'استماع للآية',
                            onTap: () async {
                              await _toggleAyahPlay(surah, ayah);
                              setSheetState(() {});
                            },
                          ),
                          _ActionButton(
                            icon: isSurahPlaying
                                ? Icons.pause_circle_outline
                                : Icons.playlist_play_rounded,
                            label: isSurahPlaying
                                ? 'إيقاف السورة'
                                : 'تشغيل السورة',
                            onTap: () async {
                              await _toggleSurahPlay(surah);
                              setSheetState(() {});
                            },
                          ),
                          _ActionButton(
                            icon: Icons.menu_book_rounded,
                            label: 'تفسير الآية',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              _openTafsirSheet(surah, ayah, displayText);
                            },
                          ),
                          _ActionButton(
                            icon: Icons.bookmark_add_outlined,
                            label: 'حفظ علامة',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              widget.controller.bookmark(surah, ayah);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'تم حفظ علامة عند ${surah.name} آية ${_arabicDigits(ayah.number)}',
                                  ),
                                ),
                              );
                            },
                          ),
                          _ActionButton(
                            icon: Icons.bookmark_border,
                            label: 'موضع قراءة',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              widget.controller.saveLastRead(surah, ayah);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'تم حفظ موضع القراءة عند آية ${_arabicDigits(ayah.number)}',
                                  ),
                                ),
                              );
                            },
                          ),
                          _ActionButton(
                            icon: Icons.copy_rounded,
                            label: 'نسخ الآية',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              Clipboard.setData(
                                ClipboardData(
                                  text:
                                      '$displayText ﴿${surah.name}: ${ayah.number}﴾',
                                ),
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('تم نسخ نص الآية'),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    ));
  }

  void _showFontSizeDialog() {
    _pauseDuring(() => showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'حجم خط المصحف',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: _fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: _fontSize > 18.0
                              ? () {
                                  final newSize = _fontSize - 2.0;
                                  setModalState(() => _fontSize = newSize);
                                  setState(() => _fontSize = newSize);
                                  widget.controller.setFontSize(newSize);
                                }
                              : null,
                        ),
                        Expanded(
                          child: Slider(
                            value: _fontSize,
                            min: 18.0,
                            max: 36.0,
                            divisions: 9,
                            label: '${_fontSize.round()}',
                            onChanged: (val) {
                              setModalState(() => _fontSize = val);
                              setState(() => _fontSize = val);
                              widget.controller.setFontSize(val);
                            },
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: _fontSize < 36.0
                              ? () {
                                  final newSize = _fontSize + 2.0;
                                  setModalState(() => _fontSize = newSize);
                                  setState(() => _fontSize = newSize);
                                  widget.controller.setFontSize(newSize);
                                }
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ));
  }

  void _showSurahJumpPicker() {
    _pauseDuring(() => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (pickerContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'الانتقال إلى سورة',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: _allSurahs.length,
                    itemBuilder: (context, index) {
                      final surah = _allSurahs[index];
                      final isSelected = surah.id == _currentVisibleSurah.id;
                      return ListTile(
                        selected: isSelected,
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: isSelected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.12),
                          child: Text(
                            '${surah.id}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isSelected
                                  ? Colors.white
                                  : Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                        title: Text(
                          surah.name,
                          style: TextStyle(
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        subtitle: Text(
                          '${surah.revelationLabel} • ${surah.ayahs.length} آيات',
                        ),
                        onTap: () {
                          Navigator.pop(pickerContext);
                          _jumpToSurah(surah);
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    ));
  }

  void _jumpToSurah(Surah surah) {
    setState(() {
      _displayedSurahs = [surah];
      _currentVisibleSurah = surah;
      _selectedAyahNumber = null;
      _selectedSurahId = surah.id;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: LoadingView());
    }
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorStateView(message: _errorMessage!),
      );
    }
    if (_displayedSurahs.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyView(message: 'السورة غير موجودة'),
      );
    }

    final isFullscreen = _isFullScreenAutoScroll;
    final showControls = isFullscreen && _isAutoScrollPaused;

    return PopScope(
      canPop: !isFullscreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && isFullscreen) {
          _stopAutoScroll();
        }
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeInOutCubic,
            offset: isFullscreen ? const Offset(0, -1.2) : Offset.zero,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeInOut,
              opacity: isFullscreen ? 0.0 : 1.0,
              child: IgnorePointer(
                ignoring: isFullscreen,
                child: AppBar(
                  elevation: 0,
                  backgroundColor: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.95),
                  title: Text(
                    _currentVisibleSurah.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  actions: [
                    IconButton(
                      tooltip: (widget.recitationsController
                                  ?.isSurahPlaying(_currentVisibleSurah.id) ??
                              false)
                          ? 'إيقاف التلاوة'
                          : 'استماع لسورة ${_currentVisibleSurah.name}',
                      icon: Icon(
                        (widget.recitationsController
                                    ?.isSurahPlaying(_currentVisibleSurah.id) ??
                                false)
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_outline_rounded,
                        color: (widget.recitationsController
                                    ?.isSurahPlaying(_currentVisibleSurah.id) ??
                                false)
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      onPressed: () => _toggleSurahPlay(_currentVisibleSurah),
                    ),
                    IconButton(
                      tooltip: 'شاشة قناة القرآن والمناظر الطبيعية 📺',
                      icon: const Icon(
                        Icons.tv_rounded,
                        color: FatimidColors.goldPrimary,
                      ),
                      onPressed: () {
                        QuranTvChannelScreen.show(
                          context,
                          surahId: _currentVisibleSurah.id,
                          reciter: _selectedReciter,
                          recitationService: widget.recitationsController?.service,
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'الانتقال إلى سورة',
                      icon: const Icon(Icons.menu_book_outlined),
                      onPressed: _showSurahJumpPicker,
                    ),
                    IconButton(
                      tooltip: 'التمرير التلقائي (ملء الشاشة)',
                      icon: const Icon(Icons.keyboard_double_arrow_down_rounded),
                      onPressed: _startAutoScroll,
                    ),
                    IconButton(
                      tooltip: _isMushafMode ? 'عرض الآيات كبطاقات' : 'عرض المصحف المتصل',
                      icon: Icon(
                        _isMushafMode
                            ? Icons.view_agenda_outlined
                            : Icons.auto_stories_outlined,
                      ),
                      onPressed: () {
                        final newMode = !_isMushafMode;
                        setState(() => _isMushafMode = newMode);
                        widget.controller.setMushafMode(newMode);
                      },
                    ),
                    IconButton(
                      tooltip: 'حجم الخط',
                      icon: const Icon(Icons.format_size_rounded),
                      onPressed: _showFontSizeDialog,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: MouseRegion(
                onEnter: (_) {
                  _isContentHovered = true;
                  _updateHoverState();
                },
                onExit: (_) {
                  _isContentHovered = false;
                  _updateHoverState();
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: isFullscreen ? _togglePauseAutoScroll : null,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification is ScrollStartNotification &&
                              notification.dragDetails != null) {
                            _isUserDragging = true;
                          } else if (notification is ScrollEndNotification) {
                            _isUserDragging = false;
                          }
                          return false;
                        },
                        child: AnimatedPadding(
                          duration: const Duration(milliseconds: 380),
                          curve: Curves.easeInOutCubic,
                          padding: EdgeInsets.fromLTRB(
                            14,
                            isFullscreen
                                ? (MediaQuery.of(context).padding.top + 8)
                                : (kToolbarHeight + MediaQuery.of(context).padding.top + 8),
                            14,
                            isFullscreen ? 24 : 100,
                          ),
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: EdgeInsets.zero,
                        itemCount: _displayedSurahs.length,
                        itemBuilder: (context, index) {
                          final surah = _displayedSurahs[index];
                          final surahKey =
                              _surahKeys.putIfAbsent(surah.id, GlobalKey.new);
                          final isLastDisplayed =
                              index == _displayedSurahs.length - 1;
                          final hasNextSurah =
                              _allSurahs.indexWhere((s) => s.id == surah.id) + 1 <
                                  _allSurahs.length;
                          final nextSurah = hasNextSurah
                              ? _allSurahs[
                                  _allSurahs.indexWhere((s) => s.id == surah.id) +
                                      1]
                              : null;

                          return KeyedSubtree(
                            key: surahKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (index > 0) const SizedBox(height: 36),
                                _SurahHeader(
                                  surah: surah,
                                  isPlaying: widget.recitationsController
                                          ?.isSurahPlaying(surah.id) ??
                                      false,
                                  reciterName: _selectedReciter?.name,
                                  onPlaySurah: () => _toggleSurahPlay(surah),
                                  onChangeReciter: () => _showReciterPicker(),
                                ),
                                const SizedBox(height: 14),
                                if (surah.id != 9 && surah.id != 1) ...[
                                  const _BasmalahBanner(),
                                  const SizedBox(height: 14),
                                ],
                                if (_isMushafMode)
                                  _MushafContinuousView(
                                    surah: surah,
                                    fontSize: _fontSize,
                                    selectedAyahNumber:
                                        _selectedSurahId == surah.id
                                            ? _selectedAyahNumber
                                            : null,
                                    pageKeys: _pageKeys,
                                    onAyahTapped: (ayah) =>
                                        _onAyahTapped(surah, ayah),
                                  )
                                else
                                  _AyahByAyahView(
                                    surah: surah,
                                    fontSize: _fontSize,
                                    selectedAyahNumber:
                                        _selectedSurahId == surah.id
                                            ? _selectedAyahNumber
                                            : null,
                                    cardKeys: _cardKeys,
                                    onAyahTapped: (ayah) =>
                                        _onAyahTapped(surah, ayah),
                                    onTafsirTapped: (ayah, text) =>
                                        _openTafsirSheet(surah, ayah, text),
                                  ),
                                const SizedBox(height: 24),
                                if (nextSurah != null)
                                  _SurahTransitionBanner(
                                    currentSurah: surah,
                                    nextSurah: nextSurah,
                                    onContinueTap:
                                        isLastDisplayed ? _appendNextSurah : null,
                                  )
                                else if (surah.id == 114)
                                  const _KhatmQuranCard(),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Floating minimal top bar with smooth slide & fade animation
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeOutCubic,
                offset: showControls ? Offset.zero : const Offset(0, -1.4),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  opacity: showControls ? 1.0 : 0.0,
                  child: IgnorePointer(
                    ignoring: !showControls,
                    child: SafeArea(
                      bottom: false,
                      child: FullscreenTopBar(
                        surahName: _currentVisibleSurah.name,
                        isMushafMode: _isMushafMode,
                        isPlayingSurah: widget.recitationsController
                                ?.isSurahPlaying(_currentVisibleSurah.id) ??
                            false,
                        onToggleMushafMode: () {
                          final newMode = !_isMushafMode;
                          setState(() => _isMushafMode = newMode);
                          widget.controller.setMushafMode(newMode);
                        },
                        onTogglePlaySurah: () =>
                            _toggleSurahPlay(_currentVisibleSurah),
                        onShowFontSize: _showFontSizeDialog,
                        onExitFullscreen: _stopAutoScroll,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Floating Bottom HUD Dock with smooth spring slide & fade animation
            Positioned(
              bottom: 20,
              left: 0,
              right: 0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeOutBack,
                offset: showControls ? Offset.zero : const Offset(0, 1.5),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  opacity: showControls ? 1.0 : 0.0,
                  child: IgnorePointer(
                    ignoring: !showControls,
                    child: SafeArea(
                      top: false,
                      child: Center(
                        child: MouseRegion(
                          onEnter: (_) {
                            _isHudHovered = true;
                            _updateHoverState();
                          },
                          onExit: (_) {
                            _isHudHovered = false;
                            _updateHoverState();
                          },
                          child: AutoScrollDock(
                            isPaused: _isAutoScrollPaused,
                            isHoverPaused: _pauseOnHover && _isHoverPaused,
                            pauseOnHover: _pauseOnHover,
                            speed: _scrollSpeed,
                            speedLabel: _speedLabel,
                            isCollapsed: _isHudCollapsed,
                            onTogglePause: _togglePauseAutoScroll,
                            onDecreaseSpeed: _decreaseSpeed,
                            onIncreaseSpeed: _increaseSpeed,
                            onOpenSettings: _showAutoScrollSettingsDialog,
                            onToggleCollapse: () => setState(
                              () => _isHudCollapsed = !_isHudCollapsed,
                            ),
                            onExit: _stopAutoScroll,
                          ),
                        ),
                      ),
                    ),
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

class _MushafContinuousView extends StatefulWidget {
  const _MushafContinuousView({
    required this.surah,
    required this.fontSize,
    required this.selectedAyahNumber,
    required this.pageKeys,
    required this.onAyahTapped,
  });

  final Surah surah;
  final double fontSize;
  final int? selectedAyahNumber;
  final Map<String, GlobalKey> pageKeys;
  final void Function(Ayah ayah) onAyahTapped;

  @override
  State<_MushafContinuousView> createState() => _MushafContinuousViewState();
}

class _MushafContinuousViewState extends State<_MushafContinuousView> {
  final Map<int, TapGestureRecognizer> _recognizers = {};

  @override
  void initState() {
    super.initState();
    _initRecognizers();
  }

  @override
  void didUpdateWidget(covariant _MushafContinuousView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah.id != widget.surah.id ||
        oldWidget.surah.ayahs.length != widget.surah.ayahs.length) {
      _disposeRecognizers();
      _initRecognizers();
    }
  }

  void _initRecognizers() {
    for (final ayah in widget.surah.ayahs) {
      _recognizers[ayah.number] = TapGestureRecognizer()
        ..onTap = () => widget.onAyahTapped(ayah);
    }
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Group ayahs by Medina Mushaf page number
    final pageGroups = <int, List<Ayah>>{};
    for (final ayah in widget.surah.ayahs) {
      final p = ayah.page ?? 1;
      pageGroups.putIfAbsent(p, () => []).add(ayah);
    }

    final pages = pageGroups.entries.toList();
    final firstPageNumber = pages.isNotEmpty ? pages.first.key : 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < pages.length; i++) ...[
          if (i > 0) const SizedBox(height: 18),
          _MushafPageCard(
            surah: widget.surah,
            pageNumber: pages[i].key,
            isFirstPageOfSurah: pages[i].key == firstPageNumber,
            ayahs: pages[i].value,
            fontSize: widget.fontSize,
            selectedAyahNumber: widget.selectedAyahNumber,
            recognizers: _recognizers,
            pageKeys: widget.pageKeys,
          ),
        ],
      ],
    );
  }
}

class _MushafPageCard extends StatelessWidget {
  const _MushafPageCard({
    required this.surah,
    required this.pageNumber,
    required this.isFirstPageOfSurah,
    required this.ayahs,
    required this.fontSize,
    required this.selectedAyahNumber,
    required this.recognizers,
    required this.pageKeys,
  });

  final Surah surah;
  final int pageNumber;
  final bool isFirstPageOfSurah;
  final List<Ayah> ayahs;
  final double fontSize;
  final int? selectedAyahNumber;
  final Map<int, TapGestureRecognizer> recognizers;
  final Map<String, GlobalKey> pageKeys;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final pageKey = pageKeys.putIfAbsent(
      '${surah.id}-$pageNumber',
      GlobalKey.new,
    );

    final firstAyah = ayahs.firstOrNull;

    return Container(
      key: pageKey,
      decoration: BoxDecoration(
        color: isDark ? theme.cardColor : const Color(0xFFFDFBF7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? colorScheme.outlineVariant.withValues(alpha: 0.3)
              : const Color(0xFFE5DECF),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? colorScheme.primary.withValues(alpha: 0.12)
                        : colorScheme.secondary.withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isFirstPageOfSurah && firstAyah != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        surah.name,
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                        ),
                      ),
                      if (firstAyah.juz != null)
                        Text(
                          'الجزء ${_arabicDigits(firstAyah.juz!)}',
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Divider(
                    height: 1,
                    thickness: 0.7,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                  const SizedBox(height: 12),
                ],
                Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: fontSize,
                      height: 2.35,
                      fontWeight: FontWeight.w400,
                      color: theme.textTheme.bodyLarge?.color,
                      letterSpacing: 0.1,
                    ),
                    children: [
                      for (final ayah in ayahs) ...[
                        _buildAyahSpan(
                          ayah: ayah,
                          isSelected: ayah.number == selectedAyahNumber,
                          colorScheme: colorScheme,
                        ),
                      ],
                    ],
                  ),
                  textAlign: TextAlign.justify,
                  textDirection: TextDirection.rtl,
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 32,
                      height: 1,
                      color: colorScheme.secondary.withValues(alpha: 0.45),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '۞  ${_arabicDigits(pageNumber)}  ۞',
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.secondary,
                        ),
                      ),
                    ),
                    Container(
                      width: 32,
                      height: 1,
                      color: colorScheme.secondary.withValues(alpha: 0.45),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InlineSpan _buildAyahSpan({
    required Ayah ayah,
    required bool isSelected,
    required ColorScheme colorScheme,
  }) {
    final text = _getAyahTextWithoutBasmalah(
      surah.id,
      ayah.number,
      ayah.text,
    );
    final recognizer = recognizers[ayah.number];

    return TextSpan(
      children: [
        TextSpan(
          text: text,
          style: TextStyle(
            backgroundColor: isSelected
                ? colorScheme.primary.withValues(alpha: 0.18)
                : null,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
          recognizer: recognizer,
        ),
        TextSpan(
          text: ' ﴿${_arabicDigits(ayah.number)}﴾ ',
          style: TextStyle(
            fontFamily: 'Amiri',
            color: isSelected ? colorScheme.primary : colorScheme.secondary,
            fontSize: fontSize * 0.9,
            fontWeight: FontWeight.bold,
            backgroundColor: isSelected
                ? colorScheme.primary.withValues(alpha: 0.18)
                : null,
          ),
          recognizer: recognizer,
        ),
      ],
    );
  }
}

class _AyahByAyahView extends StatelessWidget {
  const _AyahByAyahView({
    required this.surah,
    required this.fontSize,
    required this.selectedAyahNumber,
    required this.cardKeys,
    required this.onAyahTapped,
    this.onTafsirTapped,
  });

  final Surah surah;
  final double fontSize;
  final int? selectedAyahNumber;
  final Map<String, GlobalKey> cardKeys;
  final void Function(Ayah ayah) onAyahTapped;
  final void Function(Ayah ayah, String displayText)? onTafsirTapped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final ayah in surah.ayahs) ...[
          () {
            final key = cardKeys.putIfAbsent(
              '${surah.id}-${ayah.number}',
              GlobalKey.new,
            );
            final isSelected = ayah.number == selectedAyahNumber;
            final text = _getAyahTextWithoutBasmalah(
              surah.id,
              ayah.number,
              ayah.text,
            );

            return Card(
              key: key,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.outlineVariant.withValues(alpha: 0.3),
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              color: isSelected
                  ? colorScheme.primary.withValues(alpha: 0.08)
                  : null,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => onAyahTapped(ayah),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              _arabicDigits(ayah.number),
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.menu_book_rounded,
                              size: 19,
                              color: colorScheme.primary.withValues(alpha: 0.85),
                            ),
                            tooltip: 'تفسير الآية',
                            onPressed: () => onTafsirTapped?.call(ayah, text),
                          ),
                          const Spacer(),
                          if (ayah.juz != null)
                            Text(
                              'جزء ${_arabicDigits(ayah.juz!)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        text,
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: fontSize,
                          height: 2.2,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.justify,
                        textDirection: TextDirection.rtl,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }(),
        ],
      ],
    );
  }
}

class _SurahHeader extends StatelessWidget {
  const _SurahHeader({
    required this.surah,
    this.isPlaying = false,
    this.reciterName,
    this.onPlaySurah,
    this.onChangeReciter,
  });

  final Surah surah;
  final bool isPlaying;
  final String? reciterName;
  final VoidCallback? onPlaySurah;
  final VoidCallback? onChangeReciter;

  @override
  Widget build(BuildContext context) {
    final firstAyah = surah.ayahs.firstOrNull;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        gradient: FatimidColors.emeraldGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: FatimidColors.goldPrimary,
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: FatimidColors.emeraldPrimary.withValues(alpha: 0.4),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: FatimidColors.goldPrimary.withValues(alpha: 0.25),
            blurRadius: 16,
            spreadRadius: 0.5,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Fluted sunburst rosette in center of header
          Positioned(
            left: 0,
            right: 0,
            top: -20,
            child: Center(
              child: FatimidRosette(
                size: 160,
                color: FatimidColors.goldLight,
                opacity: 0.14,
              ),
            ),
          ),
          Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '۞',
                    style: TextStyle(
                      color: FatimidColors.goldPrimary,
                      fontSize: 24,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    surah.name,
                    style: const TextStyle(
                      fontFamily: 'Amiri',
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '۞',
                    style: TextStyle(
                      color: FatimidColors.goldPrimary,
                      fontSize: 24,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  _HeaderBadge(
                    icon: Icons.place_outlined,
                    label: surah.revelationLabel,
                  ),
                  _HeaderBadge(
                    icon: Icons.format_list_numbered_rounded,
                    label: '${_arabicDigits(surah.ayahs.length)} آيات',
                  ),
                  if (firstAyah?.juz != null)
                    _HeaderBadge(
                      icon: Icons.auto_stories_outlined,
                      label: 'الجزء ${_arabicDigits(firstAyah!.juz!)}',
                    ),
                  if (firstAyah?.page != null)
                    _HeaderBadge(
                      icon: Icons.description_outlined,
                      label: 'الصفحة ${_arabicDigits(firstAyah!.page!)}',
                    ),
                ],
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: onPlaySurah,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: isPlaying ? FatimidColors.goldGradient : null,
                    color: isPlaying ? null : Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isPlaying
                          ? FatimidColors.goldLight
                          : FatimidColors.goldPrimary.withValues(alpha: 0.5),
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: isPlaying ? const Color(0xFF332000) : Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isPlaying
                            ? 'إيقاف التلاوة'
                            : 'استماع للسورة${reciterName != null ? ' ($reciterName)' : ''}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: isPlaying ? const Color(0xFF332000) : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      if (onChangeReciter != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: onChangeReciter,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: isPlaying
                                  ? Colors.black.withValues(alpha: 0.15)
                                  : Colors.white.withValues(alpha: 0.22),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.tune_rounded,
                              color: isPlaying ? const Color(0xFF332000) : Colors.white,
                              size: 14,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BasmalahBanner extends StatelessWidget {
  const _BasmalahBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? FatimidColors.obsidianCard : const Color(0xFFFDFBF5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: FatimidColors.goldPrimary.withValues(alpha: isDark ? 0.35 : 0.3),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: FatimidColors.goldPrimary.withValues(alpha: isDark ? 0.15 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '۞',
                style: TextStyle(
                  color: FatimidColors.goldPrimary.withValues(alpha: 0.6),
                  fontSize: 16,
                ),
              ),
              Text(
                '۞',
                style: TextStyle(
                  color: FatimidColors.goldPrimary.withValues(alpha: 0.6),
                  fontSize: 16,
                ),
              ),
            ],
          ),
          Text(
            'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: isDark ? const Color(0xFFFDF0D0) : const Color(0xFF1B382D),
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _SurahTransitionBanner extends StatelessWidget {
  const _SurahTransitionBanner({
    required this.currentSurah,
    required this.nextSurah,
    this.onContinueTap,
  });

  final Surah currentSurah;
  final Surah nextSurah;
  final VoidCallback? onContinueTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_outline, color: colorScheme.primary, size: 18),
              const SizedBox(width: 8),
              Text(
                'تمّت بحمد الله ${currentSurah.name}',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'التالية: ${nextSurah.name} (${nextSurah.revelationLabel} • ${_arabicDigits(nextSurah.ayahs.length)} آيات)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (onContinueTap != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: onContinueTap,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              label: Text('متابعة إلى ${nextSurah.name}'),
            ),
          ],
        ],
      ),
    );
  }
}

class _KhatmQuranCard extends StatelessWidget {
  const _KhatmQuranCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.secondary),
      ),
      child: Column(
        children: [
          Text(
            '﴿ صَدَقَ اللَّهُ الْعَظِيمُ ﴾',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'تم بحمد الله ختام المصحف الشريف، تقبل الله منا ومنكم صالح الأعمال.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: colorScheme.primary, size: 22),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

String _arabicDigits(int value) {
  const digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return value
      .toString()
      .split('')
      .map((digit) => digits[int.parse(digit)])
      .join();
}

String _stripBOM(String text) {
  return text.replaceAll('\ufeff', '').trim();
}

const String _basmalahUthmani = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';
const String _basmalahPlain = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

String _getAyahTextWithoutBasmalah(int surahId, int ayahNumber, String text) {
  final clean = _stripBOM(text);
  if (surahId == 1 || surahId == 9 || ayahNumber != 1) {
    return clean;
  }
  if (clean.startsWith(_basmalahUthmani)) {
    final remainder = clean.substring(_basmalahUthmani.length).trim();
    return remainder.isNotEmpty ? remainder : clean;
  }
  if (clean.startsWith(_basmalahPlain)) {
    final remainder = clean.substring(_basmalahPlain.length).trim();
    return remainder.isNotEmpty ? remainder : clean;
  }
  return clean;
}
