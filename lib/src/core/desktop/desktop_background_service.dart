import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';

import '../../features/dhikr_reminders/application/voice_dhikr_service.dart';
import '../../features/dhikr_reminders/domain/dhikr_reminder_item.dart';
import '../../features/lock_screen/data/lock_screen_items.dart';
import '../../features/prayer_times/data/prayer_repository.dart';
import '../../features/prayer_times/domain/prayer_day.dart';
import '../../features/prayer_times/domain/prayer_preferences.dart';
import '../notifications/notification_service.dart';
import '../storage/app_local_store.dart';
import '../utils/audio_asset_utils.dart';

/// Represents an active Adhan alert currently ringing on desktop.
class DesktopAdhanAlert {
  const DesktopAdhanAlert({
    required this.prayerName,
    required this.city,
    required this.voiceName,
    required this.timeLabel,
  });

  final String prayerName;
  final String city;
  final String voiceName;
  final String timeLabel;
}

/// Manages background Adhan audio, pre-prayer alerts, periodic Dhikr banners,
/// periodic Quranic Ayah reminders, and System Tray lifecycle on Windows Desktop.
class DesktopBackgroundService {
  DesktopBackgroundService._();

  static final DesktopBackgroundService instance = DesktopBackgroundService._();

  static const MethodChannel _channel = MethodChannel(
    'com.zakerny.app/windows_desktop',
  );

  final AudioPlayer _adhanPlayer = AudioPlayer();
  final ValueNotifier<DesktopAdhanAlert?> activeAdhanAlert =
      ValueNotifier<DesktopAdhanAlert?>(null);
  final ValueNotifier<bool> isWindowVisibleNotifier = ValueNotifier<bool>(true);

  AppLocalStore? _store;
  NotificationService? _notifications;
  PrayerPreferences? _preferences;
  Timer? _prayerCheckTimer;
  Timer? _verseTimer;
  StreamSubscription<PlayerState>? _playerStateSub;
  final Set<String> _firedEventKeys = <String>{};
  int _verseCounter = 0;
  bool _initialized = false;

  bool get isWindowsDesktop => !kIsWeb && Platform.isWindows;

  /// Initializes the desktop scheduler, audio state listener, and tray bridge.
  Future<void> init(
    AppLocalStore store,
    NotificationService notifications,
  ) async {
    if (!isWindowsDesktop || _initialized) return;
    _initialized = true;
    _store = store;
    _notifications = notifications;

    notifications.onStopAudioRequested = stopAllAudio;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTrayAction' && call.arguments is Map) {
        final args = Map<Object?, Object?>.from(call.arguments as Map);
        final action = args['action']?.toString();
        final payload = args['payload']?.toString() ?? '';
        switch (action) {
          case 'stop_audio':
            await stopAllAudio();
          case 'play_dhikr':
            await _triggerTrayDhikrNow();
          case 'show_verse':
            await showPeriodicVerseNotificationNow();
          case 'balloon_clicked':
            if (payload.isNotEmpty) {
              _notifications?.routeFromPayload(payload);
            }
          case 'audio_finished':
            activeAdhanAlert.value = null;
            VoiceDhikrService.instance.markExternalPlaybackFinished();
          case 'window_visibility':
            isWindowVisibleNotifier.value = payload == 'visible';
        }
      }
    });

    try {
      final visible = await _channel.invokeMethod<bool>('isWindowVisible');
      if (visible != null) {
        isWindowVisibleNotifier.value = visible;
      }
    } catch (_) {}

    _playerStateSub = _adhanPlayer.playerStateStream.listen((state) {
      final duration = _adhanPlayer.duration ?? Duration.zero;
      final position = _adhanPlayer.position;
      // Guard against just_audio_windows emitting completed(4) when 0 == 0 on load
      final genuinelyCompleted =
          state.processingState == ProcessingState.completed &&
          duration > Duration.zero &&
          position > Duration.zero;
      if (genuinelyCompleted) {
        activeAdhanAlert.value = null;
        _adhanPlayer.stop();
      }
    });

    final prefs = PrayerRepository(store).getPreferences();
    await updatePreferences(prefs, syncAutoStartInRelease: true);

    _prayerCheckTimer?.cancel();
    _prayerCheckTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkPrayerEvents(),
    );
    await _checkPrayerEvents();
  }

  /// Applies updated preferences to desktop timers and Windows tray behavior.
  Future<void> updatePreferences(
    PrayerPreferences prefs, {
    bool syncAutoStartInRelease = false,
  }) async {
    if (!isWindowsDesktop) return;
    _preferences = prefs;

    try {
      await _channel.invokeMethod('setMinimizeToTray', {
        'enabled': prefs.windowsMinimizeToTray,
      });
    } catch (_) {}

    if (syncAutoStartInRelease && kReleaseMode) {
      await setAutoStartEnabled(prefs.windowsAutoStartEnabled);
    }

    _restartVerseTimer();
  }

  /// Registers or removes the app from Windows User Startup (`HKCU\Run`).
  Future<bool> setAutoStartEnabled(bool enabled) async {
    if (!isWindowsDesktop) return false;
    try {
      final res = await _channel.invokeMethod<bool>('setAutoStart', {
        'enabled': enabled,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Queries whether Windows User Startup entry currently exists.
  Future<bool> isAutoStartEnabled() async {
    if (!isWindowsDesktop) return false;
    try {
      return await _channel.invokeMethod<bool>('isAutoStartEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  void _restartVerseTimer() {
    _verseTimer?.cancel();
    _verseTimer = null;

    final prefs = _preferences;
    if (prefs == null || !prefs.lockScreenVerseEnabled) return;
    final minutes = prefs.lockScreenIntervalMinutes.clamp(5, 720);
    _verseTimer = Timer.periodic(
      Duration(minutes: minutes),
      (_) => showPeriodicVerseNotificationNow(),
    );
  }

  Future<void> _triggerTrayDhikrNow() async {
    final active = VoiceDhikrService.instance.getActiveAudioReminders();
    final item = active.isNotEmpty
        ? active.first
        : defaultDhikrReminders.first;
    await VoiceDhikrService.instance.testRandomActiveDhikr();
    await showDhikrBanner(item);
  }

  /// Shows a silent desktop notification matching an active voice Dhikr playback.
  Future<void> showDhikrBanner(DhikrReminderItem item) async {
    if (!isWindowsDesktop) return;
    final prefs = _preferences;
    if (prefs != null && !prefs.dhikrOverlayEnabled) return;
    await _notifications?.showWindowsNotification(
      id: 5001,
      title: item.title,
      body: '${item.text}\n${item.virtue}',
      payload: 'dhikr:${item.id}',
      silent: true,
      actions: const [
        WindowsAction(
          content: '✨ فتح الأذكار',
          arguments: 'open_adhkar',
        ),
      ],
    );
  }

  /// Displays a periodic Quranic Ayah or Hadith notification immediately.
  Future<void> showPeriodicVerseNotificationNow() async {
    if (!isWindowsDesktop) return;
    final prefs = _preferences;
    final contentType = prefs?.lockScreenContentType ?? 'both';
    _verseCounter++;
    final item = getLockScreenItemForIndex(
      _verseCounter + DateTime.now().minute,
      contentType: contentType,
    );
    await _notifications?.showWindowsNotification(
      id: 7000 + (_verseCounter % 10),
      title: item.notificationTitle,
      body: item.notificationBody,
      payload: item.payload,
      silent: false,
      actions: const [
        WindowsAction(
          content: '📖 فتح في التطبيق',
          arguments: 'open_lock_screen',
        ),
      ],
    );
  }

  /// Plays the configured Adhan voice immediately on desktop for testing.
  Future<void> testAdhanPlaybackAndNotification(PrayerPreferences prefs) async {
    if (!isWindowsDesktop) return;
    final timeLabel = DateFormat('hh:mm a', 'ar').format(DateTime.now());
    final samplePrayer = PrayerMoment(
      key: 'dhuhr',
      name: 'الظهر',
      time: DateTime.now(),
    );
    await _triggerAdhan(
      samplePrayer,
      prefs,
      formattedTimeOverride: timeLabel,
    );
  }

  Future<void> _checkPrayerEvents() async {
    final store = _store;
    final prefs = _preferences;
    if (store == null || prefs == null) return;

    final repo = PrayerRepository(store);
    final now = DateTime.now();
    final today = repo.timesFor(now, prefs);
    final tomorrow = repo.timesFor(now.add(const Duration(days: 1)), prefs);

    for (final prayer in [...today.prayers, ...tomorrow.prayers]) {
      if (prayer.key == 'sunrise' ||
          prefs.enabledPrayers[prayer.key] != true) {
        continue;
      }

      final dateTag =
          '${prayer.time.year}-${prayer.time.month}-${prayer.time.day}';

      // 1. Exact Adhan window (0 to 90 seconds past prayer time)
      final adhanDiff = now.difference(prayer.time).inSeconds;
      if (adhanDiff >= 0 && adhanDiff <= 90) {
        final key = 'adhan_${prayer.key}_$dateTag';
        if (_firedEventKeys.add(key)) {
          await _triggerAdhan(prayer, prefs);
        }
      }

      // 2. Pre-prayer reminder window
      if (prefs.reminderMinutes > 0) {
        final reminderTime =
            prayer.time.subtract(Duration(minutes: prefs.reminderMinutes));
        final remDiff = now.difference(reminderTime).inSeconds;
        if (remDiff >= 0 && remDiff <= 90) {
          final remTag =
              '${reminderTime.year}-${reminderTime.month}-${reminderTime.day}';
          final key = 'pre_${prayer.key}_$remTag';
          if (_firedEventKeys.add(key)) {
            await _triggerPrePrayerReminder(prayer, prefs);
          }
        }
      }

      // 3. Sunnah fasting evening reminder (20 min after Maghrib)
      if (prayer.key == 'maghrib' && prefs.fastingReminderEnabled) {
        final fastingTime = prayer.time.add(const Duration(minutes: 20));
        final fastDiff = now.difference(fastingTime).inSeconds;
        if (fastDiff >= 0 && fastDiff <= 90) {
          final key = 'fasting_$dateTag';
          if (_firedEventKeys.add(key)) {
            await _checkAndShowFastingReminder(prayer);
          }
        }
      }
    }

    // Prevent unbounded growth across long-running desktop sessions
    if (_firedEventKeys.length > 200) {
      _firedEventKeys.clear();
    }
  }

  /// Plays an audio asset via native Win32 MCI first, with just_audio fallback.
  Future<void> playWindowsAssetAudio(
    String assetPath, {
    required String id,
    required String title,
    required String artist,
    required String album,
  }) async {
    if (!isWindowsDesktop) return;
    bool startedNative = false;
    try {
      final filePath = await AudioAssetUtils.getPlayableFilePath(assetPath);
      startedNative =
          await _channel.invokeMethod<bool>('playBackgroundAudio', {
            'path': filePath,
          }) ??
          false;
    } catch (e) {
      debugPrint('Native Windows audio playback failed: $e');
    }

    if (!startedNative) {
      try {
        await _adhanPlayer.stop();
        await _adhanPlayer.setVolume(1.0);
        unawaited(
          AudioAssetUtils.playAssetAudio(
            _adhanPlayer,
            assetPath,
            id: id,
            title: title,
            artist: artist,
            album: album,
          ).catchError((Object e) {
            debugPrint('Fallback just_audio playback failed: $e');
            activeAdhanAlert.value = null;
          }),
        );
      } catch (e) {
        debugPrint('Desktop fallback audio setup failed: $e');
      }
    }
  }

  Future<void> _triggerAdhan(
    PrayerMoment prayer,
    PrayerPreferences prefs, {
    String? formattedTimeOverride,
  }) async {
    final voice = prefs.selectedVoice;
    final formattedTime =
        formattedTimeOverride ?? DateFormat('hh:mm a', 'ar').format(prayer.time);

    await VoiceDhikrService.instance.stop();

    activeAdhanAlert.value = DesktopAdhanAlert(
      prayerName: prayer.name,
      city: prefs.city,
      voiceName: voice.name,
      timeLabel: formattedTime,
    );

    await _notifications?.showWindowsNotification(
      id: 9001,
      title: '🕌 حان موعد أذان ${prayer.name} ($formattedTime)',
      body:
          'الله أكبر • بتوقيت ${prefs.city} (${voice.name}) — اضغط "إيقاف الأذان" لإسكات الصوت.',
      payload: 'adhan:${prayer.key}:${prayer.name}',
      silent: true,
      isAlarm: true,
      actions: const [
        WindowsAction(
          content: '🔇 إيقاف الأذان',
          arguments: 'stop_adhan',
          buttonStyle: WindowsButtonStyle.critical,
        ),
        WindowsAction(
          content: '🕌 فتح التطبيق',
          arguments: 'open_prayer',
        ),
      ],
    );

    await playWindowsAssetAudio(
      voice.assetPath,
      id: 'desktop_adhan_${prayer.key}',
      title: 'أذان ${prayer.name}',
      artist: voice.name,
      album: prefs.city,
    );
  }

  Future<void> _triggerPrePrayerReminder(
    PrayerMoment prayer,
    PrayerPreferences prefs,
  ) async {
    await _notifications?.showWindowsNotification(
      id: 9050,
      title: '⏳ اقتربت صلاة ${prayer.name} (باقي ${prefs.reminderMinutes} دقيقة)',
      body:
          'متبقي ${prefs.reminderMinutes} دقيقة على موعد أذان ${prayer.name} بتوقيت ${prefs.city}.',
      payload: 'reminder:${prayer.key}:${prayer.name}',
      silent: false,
      actions: const [
        WindowsAction(
          content: '🕌 فتح التطبيق',
          arguments: 'open_prayer',
        ),
      ],
    );
  }

  Future<void> _checkAndShowFastingReminder(PrayerMoment maghrib) async {
    HijriCalendar.setLocal('ar');
    final tomorrow = maghrib.time.add(const Duration(days: 1));
    final tomorrowHijri = HijriCalendar.fromDate(tomorrow);

    String? title;
    String? body;
    String? payload;

    if (maghrib.time.weekday == DateTime.sunday) {
      title = '🌙 تذكير: صيام غداً الإثنين سُنّة نبوية';
      body =
          '«تُعرض الأعمال يوم الإثنين والخميس، فأحب أن يُعرض عملي وأنا صائم» • لا تنسَ نية صيام الغد.';
      payload = 'fasting:monday';
    } else if (maghrib.time.weekday == DateTime.wednesday) {
      title = '🌙 تذكير: صيام غداً الخميس سُنّة نبوية';
      body =
          '«تُعرض الأعمال يوم الإثنين والخميس، فأحب أن يُعرض عملي وأنا صائم» • هنيئاً لمن نوى الصيام.';
      payload = 'fasting:thursday';
    } else if ((tomorrowHijri.hDay == 13 ||
            tomorrowHijri.hDay == 14 ||
            tomorrowHijri.hDay == 15) &&
        tomorrowHijri.hMonth != 9) {
      final dayLabel = tomorrowHijri.hDay == 13
          ? 'أول الأيام البيض (13)'
          : tomorrowHijri.hDay == 14
          ? 'ثاني الأيام البيض (14)'
          : 'ثالث الأيام البيض (15)';
      title = '🌕 تذكير: صيام $dayLabel لشهر ${tomorrowHijri.longMonthName}';
      body =
          '«صيام ثلاثة أيام من كل شهر صيام الدهر» • اغتنم صيام الأيام البيض المباركة غداً.';
      payload = 'fasting:white_days';
    }

    if (title != null && body != null) {
      await _notifications?.showWindowsNotification(
        id: 6001,
        title: title,
        body: body,
        payload: payload,
      );
    }
  }

  /// Stops native Windows MCI / fallback player without recursing into VoiceDhikrService.
  Future<void> stopBackgroundAudioOnly() async {
    try {
      await _channel.invokeMethod('stopBackgroundAudio');
    } catch (_) {}
    try {
      await _adhanPlayer.stop();
    } catch (_) {}
    activeAdhanAlert.value = null;
  }

  /// Stops any currently playing Adhan or Dhikr voice audio.
  Future<void> stopAllAudio() async {
    await stopBackgroundAudioOnly();
    await VoiceDhikrService.instance.stop();
  }

  /// Releases resources when the desktop application exits.
  void dispose() {
    _prayerCheckTimer?.cancel();
    _verseTimer?.cancel();
    _playerStateSub?.cancel();
    _adhanPlayer.dispose();
  }
}
