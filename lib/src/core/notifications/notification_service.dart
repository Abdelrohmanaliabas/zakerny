import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../features/dhikr_reminders/domain/dhikr_reminder_item.dart';
import '../../features/lock_screen/data/lock_screen_items.dart';
import '../../features/prayer_times/domain/adhan_voice.dart';
import '../../features/prayer_times/domain/prayer_day.dart';
import '../../features/prayer_times/domain/prayer_preferences.dart';
import '../../features/prayer_times/overlay/adhan_overlay_widget.dart';

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (response.actionId == 'stop_adhan') {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      if (response.id != null) {
        await plugin.cancel(id: response.id!);
      }
      await plugin.cancel(id: 999);
      final active = await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.getActiveNotifications();
      if (active != null) {
        for (final a in active) {
          if (a.id != null && ((a.id! >= 1000 && a.id! < 3000) || a.id == 999)) {
            await plugin.cancel(id: a.id!);
          }
        }
      }
    } catch (_) {}
    try {
      await AdhanOverlayManager.closeOverlay(notificationId: response.id);
    } catch (_) {}
  } else if (response.actionId == 'dismiss_dhikr') {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      if (response.id != null) {
        await plugin.cancel(id: response.id!);
      }
    } catch (_) {}
  }
}

class NotificationService extends ChangeNotifier {
  static const _appNotificationRawSound = 'zakerny_notification';
  static const _appNotificationIosSound = 'zakerny_notification.caf';
  static const _appNotificationChannelVersion = 'v4';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static const MethodChannel _desktopChannel = MethodChannel(
    'com.zakerny.app/windows_desktop',
  );
  String? _pendingRoute;
  VoidCallback? onStopAudioRequested;
  bool _windowsInitialized = false;

  bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isWindows);

  bool get _isMobileSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  String? takePendingRoute() {
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }

  Future<void> initialize() async {
    if (!isSupported) return;
    try {
      const android = AndroidInitializationSettings('@drawable/ic_stat_zekrni');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const windows = WindowsInitializationSettings(
        appName: 'ذكرني',
        appUserModelId: 'Com.Zakerny.DesktopApp',
        guid: 'e688d36d-4d39-44f4-9fb6-81bc25db7ec8',
      );
      final initialized = await _plugin.initialize(
        settings: const InitializationSettings(
          android: android,
          iOS: ios,
          windows: windows,
        ),
        onDidReceiveNotificationResponse: (response) {
          _handleNotificationResponse(response);
        },
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      if (Platform.isWindows) {
        _windowsInitialized = initialized ?? false;
      }

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final payload = launchDetails?.notificationResponse?.payload;
        if (payload != null) {
          if (payload.startsWith('adhan:') || payload.startsWith('reminder:')) {
            _setPendingRoute('/prayers');
          } else if (payload.startsWith('dhikr:')) {
            _setPendingRoute('/adhkar');
          } else if (payload.startsWith('fasting:')) {
            _setPendingRoute('/occasions');
          } else if (payload.startsWith('lockscreen:quran')) {
            _setPendingRoute('/quran');
          } else if (payload.startsWith('lockscreen:hadith')) {
            _setPendingRoute('/hadith');
          } else {
            _setPendingRoute(payload);
          }
        }
      }

      // Clean up any excessive backlog of active notifications from an unexpected reboot flood
      try {
        final activeNotifications = await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.getActiveNotifications();
        if (activeNotifications != null && activeNotifications.length > 5) {
          await _plugin.cancelAll();
        }
      } catch (_) {}
    } catch (_) {}
  }

  void _handleNotificationResponse(NotificationResponse response) async {
    if (response.actionId == 'stop_adhan' || response.payload == 'stop_adhan') {
      onStopAudioRequested?.call();
      try {
        if (response.id != null) {
          await _plugin.cancel(id: response.id!);
        }
        await _plugin.cancel(id: 999);
        final active = await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.getActiveNotifications();
        if (active != null) {
          for (final a in active) {
            if (a.id != null && ((a.id! >= 1000 && a.id! < 3000) || a.id == 999)) {
              await _plugin.cancel(id: a.id!);
            }
          }
        }
      } catch (_) {}
      try {
        await AdhanOverlayManager.closeOverlay(notificationId: response.id);
      } catch (_) {}
      return;
    } else if (response.actionId == 'dismiss_dhikr') {
      try {
        if (response.id != null) {
          await _plugin.cancel(id: response.id!);
        }
      } catch (_) {}
      return;
    }
    if (!kIsWeb && Platform.isWindows) {
      try {
        await _desktopChannel.invokeMethod('restoreWindow');
      } catch (_) {}
    }
    final payload = response.payload;
    if (payload != null) {
      routeFromPayload(payload);
    }
  }

  /// Resolves a notification payload string into an app route.
  void routeFromPayload(String payload) {
    if (payload.startsWith('adhan:') ||
        payload.startsWith('reminder:') ||
        payload == 'open_prayer') {
      _setPendingRoute('/prayers');
    } else if (payload.startsWith('dhikr:') || payload == 'open_adhkar') {
      _setPendingRoute('/adhkar');
    } else if (payload.startsWith('fasting:') || payload == 'open_fasting') {
      _setPendingRoute('/occasions');
    } else if (payload.startsWith('lockscreen:quran')) {
      _setPendingRoute('/quran');
    } else if (payload.startsWith('lockscreen:hadith')) {
      _setPendingRoute('/hadith');
    } else if (payload.startsWith('/')) {
      _setPendingRoute(payload);
    }
  }

  /// Displays a Windows toast notification with automatic fallback to tray balloon.
  Future<void> showWindowsNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    bool silent = false,
    bool isAlarm = false,
    List<WindowsAction> actions = const [],
  }) async {
    if (kIsWeb || !Platform.isWindows) return;
    bool shownViaToast = false;
    if (_windowsInitialized) {
      try {
        final winDetails = WindowsNotificationDetails(
          audio: silent
              ? WindowsNotificationAudio.silent()
              : WindowsNotificationAudio.preset(
                  sound: isAlarm
                      ? WindowsNotificationSound.alarm1
                      : WindowsNotificationSound.reminder,
                ),
          duration: isAlarm
              ? WindowsNotificationDuration.long
              : WindowsNotificationDuration.short,
          scenario: isAlarm ? WindowsNotificationScenario.alarm : null,
          actions: actions,
        );
        await _plugin.show(
          id: id,
          title: title,
          body: body,
          notificationDetails: NotificationDetails(windows: winDetails),
          payload: payload,
        );
        shownViaToast = true;
      } catch (_) {}
    }

    if (!shownViaToast) {
      try {
        await _desktopChannel.invokeMethod('showBalloonNotification', {
          'title': title,
          'body': body,
          'payload': payload ?? '',
          'silent': silent,
        });
      } catch (_) {}
    }
  }

  Future<void> requestPermissions() async {
    if (!isSupported) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestExactAlarmsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {}
  }

  /// Exact Prayer Time Azan Notification (حان الآن موعد الأذان)
  Future<void> scheduleExactAdhanNotification({
    required int id,
    required PrayerMoment prayer,
    required String city,
    required String formattedTime,
    required bool overlayOnAdhan,
    required AdhanVoice voice,
  }) async {
    if (!isSupported) return;
    try {
      if (prayer.time.isBefore(DateTime.now())) {
        return;
      }

      final bigTextStyle = BigTextStyleInformation(
        'الله أكبر، الله أكبر ۝ حان الآن موعد أذان صلاة ${prayer.name} حسب توقيت $city.\n'
        '«اللَّهُمَّ رَبَّ هَذِهِ الدَّعْوَةِ التَّامَّةِ، وَالصَّلَاةِ القَائِمَةِ، آتِ مُحَمَّداً الوَسِيلَةَ وَالفَضِيلَةَ، وَابْعَثْهُ مَقَاماً مَحْمُوداً الَّذِي وَعَدْتَهُ»',
        contentTitle:
            '🕌 حان موعد أذان ${prayer.name} (${voice.name}) | $formattedTime',
        summaryText: 'ذكرني • مواقيت الصلاة',
      );

      final androidDetails = AndroidNotificationDetails(
        voice.channelId,
        'أذان - ${voice.name}',
        channelDescription:
            'تنبيهات الأذان الكاملة بأعلى أولوية وصوت ${voice.name}',
        importance: Importance.max,
        priority: Priority.max,
        icon: 'ic_stat_zekrni',
        sound: RawResourceAndroidNotificationSound(voice.rawSoundName),
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 1000, 500, 1000, 500, 1000]),
        color: const Color(0xFF0D9488),
        category: AndroidNotificationCategory.alarm,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        fullScreenIntent: true,
        visibility: NotificationVisibility.public,
        ticker: 'حان الآن موعد أذان صلاة ${prayer.name}',
        styleInformation: bigTextStyle,
        actions: const [
          AndroidNotificationAction(
            'stop_adhan',
            '🔇 كتم الأذان',
            showsUserInterface: false,
            cancelNotification: true,
          ),
          AndroidNotificationAction(
            'open_prayer',
            '🕌 فتح التطبيق',
            showsUserInterface: true,
          ),
        ],
      );

      final iosDetails = DarwinNotificationDetails(
        sound: '${voice.rawSoundName}.caf',
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      );

      await _plugin.zonedSchedule(
        id: id,
        title: '🕌 حان موعد أذان ${prayer.name}',
        body: 'الله أكبر • حان الآن موعد صلاة ${prayer.name} بتوقيت $city',
        scheduledDate: tz.TZDateTime.from(prayer.time, tz.local),
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'adhan:${prayer.key}:${prayer.name}',
      );
    } catch (_) {}
  }

  /// Pre-Prayer Reminder Notification (التنبيه قبل الصلاة بالوقت المحدد)
  Future<void> schedulePrePrayerReminderNotification({
    required int id,
    required PrayerMoment prayer,
    required int minutesBefore,
    required String city,
  }) async {
    if (!isSupported || minutesBefore <= 0) return;
    try {
      final scheduled = prayer.time.subtract(Duration(minutes: minutesBefore));
      if (scheduled.isBefore(DateTime.now())) {
        return;
      }

      final bigTextStyle = BigTextStyleInformation(
        'متبقي $minutesBefore دقيقة على موعد أذان صلاة ${prayer.name} بتوقيت $city.\n'
        'استعد الآن للوضوء وإدراك تكبيرة الإحرام.',
        contentTitle:
            '⏳ اقتربت صلاة ${prayer.name} (باقي $minutesBefore دقيقة)',
        summaryText: 'ذكرني • تذكير قبل الصلاة',
      );

      final androidDetails = AndroidNotificationDetails(
        'prayer_times_reminder_$_appNotificationChannelVersion',
        'تذكير قبل الأذان',
        channelDescription: 'تنبيهات الاستعداد للصلاة قبل موعد الأذان',
        importance: Importance.high,
        priority: Priority.high,
        icon: 'ic_stat_zekrni',
        sound: const RawResourceAndroidNotificationSound(
          _appNotificationRawSound,
        ),
        playSound: true,
        color: const Color(0xFF0D9488),
        category: AndroidNotificationCategory.reminder,
        ticker: 'اقترب موعد أذان صلاة ${prayer.name}',
        styleInformation: bigTextStyle,
        actions: const [
          AndroidNotificationAction(
            'open_prayer',
            '🕌 فتح التطبيق',
            showsUserInterface: true,
          ),
        ],
      );

      const iosDetails = DarwinNotificationDetails(
        sound: _appNotificationIosSound,
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      await _plugin.zonedSchedule(
        id: id,
        title: '⏳ اقتربت صلاة ${prayer.name}',
        body:
            'باقي $minutesBefore دقيقة على موعد صلاة ${prayer.name} • استعد للوضوء',
        scheduledDate: tz.TZDateTime.from(scheduled, tz.local),
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'reminder:${prayer.key}:${prayer.name}',
      );
    } catch (_) {}
  }

  Future<void> cancelPrayerNotification(int id) async {
    if (!isSupported) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  Future<void> cancelAllPrayerNotifications() async {
    if (!isSupported) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// Periodic Daytime Dhikr Notifications (التذكير بالذكر النبوي والصلاة على النبي ﷺ)
  Future<void> schedulePeriodicDhikrNotifications({
    required PrayerPreferences preferences,
  }) async {
    if (!isSupported) return;
    await cancelDhikrNotifications();
    if (!preferences.dhikrReminderEnabled ||
        preferences.dhikrIntervalMinutes <= 0) {
      return;
    }

    final intervalMinutes = preferences.dhikrIntervalMinutes;
    final now = DateTime.now();
    var reminderId = 5000;
    var dhikrIndex = 0;

    final enabledReminders = defaultDhikrReminders
        .where((r) => preferences.enabledDhikrIds.contains(r.id))
        .toList();
    final itemsToUse = enabledReminders.isNotEmpty
        ? enabledReminders
        : defaultDhikrReminders;

    // Schedule daytime reminders for upcoming slots (limit to max 12 slots to prevent alarm backlog/flooding)
    const maxSlots = 12;
    var scheduledCount = 0;

    for (int dayOffset = 0; dayOffset < 2; dayOffset++) {
      final date = now.add(Duration(days: dayOffset));
      final startDay = DateTime(date.year, date.month, date.day, 8, 0);
      final endDay = DateTime(date.year, date.month, date.day, 22, 30);

      var scheduledTime = startDay;
      while (scheduledTime.isBefore(endDay)) {
        if (scheduledTime.isAfter(now.add(const Duration(seconds: 30)))) {
          final item = itemsToUse[dhikrIndex % itemsToUse.length];
          dhikrIndex++;

          await _scheduleSingleDhikrNotification(
            id: reminderId++,
            item: item,
            scheduledTime: scheduledTime,
            playVoice: preferences.dhikrVoiceEnabled,
          );
          scheduledCount++;

          if (scheduledCount >= maxSlots) break;
        }
        scheduledTime = scheduledTime.add(Duration(minutes: intervalMinutes));
      }
      if (scheduledCount >= maxSlots) break;
    }
  }

  Future<void> _scheduleSingleDhikrNotification({
    required int id,
    required DhikrReminderItem item,
    required DateTime scheduledTime,
    required bool playVoice,
  }) async {
    final rawSoundName = item.rawSoundName;
    final playDhikrSound =
        playVoice && rawSoundName != null && rawSoundName.isNotEmpty;
    final notificationSoundName = playDhikrSound
        ? rawSoundName
        : _appNotificationRawSound;
    final iosSoundName = playDhikrSound
        ? '$rawSoundName.caf'
        : _appNotificationIosSound;
    final bigTextStyle = BigTextStyleInformation(
      '${item.text}\n\n${item.virtue}',
      contentTitle: item.title,
      summaryText: 'ذكرني • تذكير بذكر الله',
    );

    final androidDetails = AndroidNotificationDetails(
      playDhikrSound
          ? 'daily_dhikr_${rawSoundName}_$_appNotificationChannelVersion'
          : 'daily_dhikr_notification_$_appNotificationChannelVersion',
      'التذكير بذكر الله والصلاة على النبي',
      channelDescription:
          'تنبيهات الأذكار العائمة والصلاة على النبي ﷺ أثناء اليوم',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: RawResourceAndroidNotificationSound(notificationSoundName),
      playSound: playVoice,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.reminder,
      audioAttributesUsage: AudioAttributesUsage.notification,
      ticker: item.title,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_adhkar',
          '✨ فتح الأذكار',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          'dismiss_dhikr',
          'تم الذكر',
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    );

    final iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: playVoice,
      sound: playVoice ? iosSoundName : null,
    );

    await _plugin.zonedSchedule(
      id: id,
      title: item.title,
      body: item.text,
      scheduledDate: tz.TZDateTime.from(scheduledTime, tz.local),
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: 'dhikr:${item.id}',
    );
  }

  Future<void> cancelDhikrNotifications() async {
    if (!isSupported) return;
    try {
      for (int id = 5000; id < 5050; id++) {
        await _plugin.cancel(id: id);
      }
    } catch (_) {}
  }

  /// Reschedules both Pre-Prayer Reminders, Exact Prayer Time Azans, and Periodic Dhikr
  Future<void> rescheduleAllPrayerNotifications({
    required List<PrayerDay> days,
    required PrayerPreferences preferences,
  }) async {
    if (!_isMobileSupported) return;
    await requestPermissions();
    await cancelAllPrayerNotifications();

    final timeFormat = DateFormat('hh:mm a', 'ar');
    var exactId = 1000;
    var reminderId = 3000;

    for (final day in days) {
      for (final prayer in day.prayers) {
        if (prayer.key == 'sunrise' ||
            preferences.enabledPrayers[prayer.key] != true) {
          continue;
        }

        // 1. ALWAYS schedule the exact Azan at prayer.time with selected voice:
        await scheduleExactAdhanNotification(
          id: exactId++,
          prayer: prayer,
          city: preferences.city,
          formattedTime: timeFormat.format(prayer.time),
          overlayOnAdhan: preferences.overlayOnAdhan,
          voice: preferences.selectedVoice,
        );

        // 2. Schedule Pre-Prayer Reminder if configured:
        if (preferences.reminderMinutes > 0) {
          await schedulePrePrayerReminderNotification(
            id: reminderId++,
            prayer: prayer,
            minutesBefore: preferences.reminderMinutes,
            city: preferences.city,
          );
        }
      }
    }

    // 3. Schedule Periodic Daytime Dhikr Reminders:
    await schedulePeriodicDhikrNotifications(preferences: preferences);

    // 4. Schedule Fasting Reminders (Monday, Thursday, and White Days):
    await scheduleFastingNotifications(days: days, preferences: preferences);

    // 5. Schedule Hourly Lock Screen Verses (Quranic Ayah or Hadith every hour):
    await scheduleHourlyLockScreenVerses(preferences: preferences);
  }

  /// Immediate test notification to verify audio, aesthetics, and actions
  Future<void> showTestAdhanNotification({
    required String prayerName,
    required String city,
    AdhanVoice? voice,
    bool showOverlay = true,
  }) async {
    if (!isSupported) return;
    await requestPermissions();

    final activeVoice = voice ?? supportedAdhanVoices.first;
    final nowTime = DateFormat('hh:mm a', 'ar').format(DateTime.now());

    if (Platform.isWindows) {
      await showWindowsNotification(
        id: 999,
        title: '🕌 حان موعد أذان $prayerName ($nowTime)',
        body:
            'الله أكبر • تجربة أذان صلاة $prayerName بتوقيت $city (${activeVoice.name})',
        payload: 'adhan:test:$prayerName',
        silent: false,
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
      return;
    }

    if (showOverlay) {
      try {
        final hasPermission = await AdhanOverlayManager.isPermissionGranted();
        if (hasPermission) {
          await AdhanOverlayManager.showAdhanOverlay(
            prayerName: prayerName,
            time: nowTime,
            city: city,
            notificationId: 999,
          );
        }
      } catch (_) {}
    }

    final bigTextStyle = BigTextStyleInformation(
      'الله أكبر، الله أكبر ۝ حان الآن موعد أذان صلاة $prayerName حسب توقيت $city.\n'
      '«اللَّهُمَّ رَبَّ هَذِهِ الدَّعْوَةِ التَّامَّةِ، وَالصَّلَاةِ القَائِمَةِ، آتِ مُحَمَّداً الوَسِيلَةَ وَالفَضِيلَةَ، وَابْعَثْهُ مَقَاماً مَحْمُوداً الَّذِي وَعَدْتَهُ»',
      contentTitle:
          '🕌 تجربة أذان $prayerName (${activeVoice.name}) | $nowTime',
      summaryText: 'ذكرني • تجربة الأذان',
    );

    final androidDetails = AndroidNotificationDetails(
      activeVoice.channelId,
      'أذان - ${activeVoice.name}',
      channelDescription:
          'تنبيهات الأذان الكاملة بأعلى أولوية وصوت ${activeVoice.name}',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: RawResourceAndroidNotificationSound(activeVoice.rawSoundName),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      fullScreenIntent: true,
      visibility: NotificationVisibility.public,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'stop_adhan',
          '🔇 كتم الأذان',
          showsUserInterface: false,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          'open_prayer',
          '🕌 فتح التطبيق',
          showsUserInterface: true,
        ),
      ],
    );

    await _plugin.show(
      id: 999,
      title: '🕌 حان موعد أذان $prayerName',
      body:
          'الله أكبر • تجربة أذان صلاة $prayerName بتوقيت $city (${activeVoice.name})',
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          sound: '${activeVoice.rawSoundName}.caf',
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: 'adhan:test:$prayerName',
    );
  }

  /// Immediate test notification for Dhikr
  Future<void> showTestDhikrNotification({
    DhikrReminderItem? item,
    bool showOverlay = false,
  }) async {
    if (!isSupported) return;
    await requestPermissions();

    final reminder = item ?? defaultDhikrReminders.first;

    if (Platform.isWindows) {
      await showWindowsNotification(
        id: 4999,
        title: reminder.title,
        body: '${reminder.text}\n${reminder.virtue}',
        payload: 'dhikr:${reminder.id}',
        silent: false,
        actions: const [
          WindowsAction(
            content: '✨ فتح الأذكار',
            arguments: 'open_adhkar',
          ),
        ],
      );
      return;
    }
    final rawSoundName = reminder.rawSoundName;
    final playDhikrSound = rawSoundName != null && rawSoundName.isNotEmpty;
    final notificationSoundName = playDhikrSound
        ? rawSoundName
        : _appNotificationRawSound;
    final iosSoundName = playDhikrSound
        ? '$rawSoundName.caf'
        : _appNotificationIosSound;

    if (showOverlay) {
      await AdhanOverlayManager.showDhikrOverlay(
        title: reminder.title,
        text: reminder.text,
        virtue: reminder.virtue,
      );
    }

    final bigTextStyle = BigTextStyleInformation(
      '${reminder.text}\n\n${reminder.virtue}',
      contentTitle: reminder.title,
      summaryText: 'ذكرني • تجربة التذكير بذكر الله',
    );

    final androidDetails = AndroidNotificationDetails(
      playDhikrSound
          ? 'daily_dhikr_${rawSoundName}_$_appNotificationChannelVersion'
          : 'daily_dhikr_notification_$_appNotificationChannelVersion',
      'التذكير بذكر الله والصلاة على النبي',
      channelDescription:
          'تنبيهات الأذكار العائمة والصلاة على النبي ﷺ أثناء اليوم',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: RawResourceAndroidNotificationSound(notificationSoundName),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.reminder,
      audioAttributesUsage: AudioAttributesUsage.notification,
      ticker: reminder.title,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_adhkar',
          '✨ فتح الأذكار',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          'dismiss_dhikr',
          'تم الذكر',
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    );

    await _plugin.show(
      id: 4999,
      title: reminder.title,
      body: reminder.text,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: iosSoundName,
        ),
      ),
      payload: 'dhikr:${reminder.id}',
    );
  }

  /// Cancels scheduled Sunnah fasting notifications
  Future<void> cancelFastingNotifications() async {
    if (!isSupported) return;
    try {
      for (int id = 6000; id < 6050; id++) {
        await _plugin.cancel(id: id);
      }
    } catch (_) {}
  }

  /// Schedules Sunnah fasting reminders:
  /// - Sunday evening after Maghrib: Reminder for Monday fasting
  /// - Wednesday evening after Maghrib: Reminder for Thursday fasting
  /// - Evenings of 12th, 13th, 14th Hijri: Reminder for White Days fasting
  Future<void> scheduleFastingNotifications({
    required List<PrayerDay> days,
    required PrayerPreferences preferences,
  }) async {
    if (!isSupported) return;
    await cancelFastingNotifications();
    if (!preferences.fastingReminderEnabled) return;

    var fastingId = 6000;
    HijriCalendar.setLocal('ar');

    for (final day in days) {
      final maghrib = day.prayers.where((p) => p.key == 'maghrib').firstOrNull;
      if (maghrib == null) continue;

      // Scheduled 20 minutes after Maghrib (when the next Islamic day begins)
      final triggerTime = maghrib.time.add(const Duration(minutes: 20));
      if (triggerTime.isBefore(DateTime.now())) continue;

      // Tomorrow date (the day to be fasted)
      final tomorrow = maghrib.time.add(const Duration(days: 1));
      final tomorrowHijri = HijriCalendar.fromDate(tomorrow);

      String? title;
      String? body;
      String? payload;

      // Check if tomorrow is Monday (maghrib on Sunday)
      if (maghrib.time.weekday == DateTime.sunday) {
        title = '🌙 تذكير: صيام غداً الإثنين سُنّة نبوية';
        body =
            '«تُعرض الأعمال يوم الإثنين والخميس، فأحب أن يُعرض عملي وأنا صائم» • لا تنسَ نية صيام الغد.';
        payload = 'fasting:monday';
      }
      // Check if tomorrow is Thursday (maghrib on Wednesday)
      else if (maghrib.time.weekday == DateTime.wednesday) {
        title = '🌙 تذكير: صيام غداً الخميس سُنّة نبوية';
        body =
            '«تُعرض الأعمال يوم الإثنين والخميس، فأحب أن يُعرض عملي وأنا صائم» • هنيئاً لمن نوى الصيام.';
        payload = 'fasting:thursday';
      }
      // Check if tomorrow is one of the White Days (13, 14, 15 Hijri, not in Ramadan)
      else if ((tomorrowHijri.hDay == 13 ||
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
        final bigTextStyle = BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: 'ذكرني • تذكير صيام السُنّة',
        );

        final androidDetails = AndroidNotificationDetails(
          'fasting_reminders_$_appNotificationChannelVersion',
          'تذكيرات صيام السُنّة النبوية',
          channelDescription:
              'تنبيهات مغرب الأحد والأربعاء وقبل الأيام البيض للتذكير بصيام السُنّة',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_zekrni',
          sound: const RawResourceAndroidNotificationSound(
            _appNotificationRawSound,
          ),
          playSound: true,
          color: const Color(0xFFD4AF37),
          category: AndroidNotificationCategory.reminder,
          ticker: title,
          styleInformation: bigTextStyle,
          actions: const [
            AndroidNotificationAction(
              'open_fasting',
              '🌙 فتح التطبيق',
              showsUserInterface: true,
            ),
          ],
        );

        const iosDetails = DarwinNotificationDetails(
          sound: _appNotificationIosSound,
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        );

        await _plugin.zonedSchedule(
          id: fastingId++,
          title: title,
          body: body,
          scheduledDate: tz.TZDateTime.from(triggerTime, tz.local),
          notificationDetails: NotificationDetails(
            android: androidDetails,
            iOS: iosDetails,
          ),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payload,
        );

        if (fastingId >= 6050) break;
      }
    }
  }

  /// Immediate test fasting reminder notification
  Future<void> showTestFastingNotification() async {
    if (!isSupported) return;
    await requestPermissions();

    const title = '🌙 تذكير: صيام غداً الإثنين سُنّة نبوية';
    const body =
        '«تُعرض الأعمال يوم الإثنين والخميس، فأحب أن يُعرض عملي وأنا صائم» • لا تنسَ تبييت نية الصيام تقرباً إلى الله تعالى.';

    if (Platform.isWindows) {
      await showWindowsNotification(
        id: 5999,
        title: title,
        body: body,
        payload: 'fasting:test',
        actions: const [
          WindowsAction(
            content: '🌙 فتح التطبيق',
            arguments: 'open_fasting',
          ),
        ],
      );
      return;
    }

    const bigTextStyle = BigTextStyleInformation(
      body,
      contentTitle: title,
      summaryText: 'ذكرني • تجربة تذكير صيام السُنّة',
    );

    final androidDetails = AndroidNotificationDetails(
      'fasting_reminders_$_appNotificationChannelVersion',
      'تذكيرات صيام السُنّة النبوية',
      channelDescription:
          'تنبيهات مغرب الأحد والأربعاء وقبل الأيام البيض للتذكير بصيام السُنّة',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: const RawResourceAndroidNotificationSound(
        _appNotificationRawSound,
      ),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFFD4AF37),
      category: AndroidNotificationCategory.reminder,
      ticker: title,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_fasting',
          '🌙 فتح التطبيق',
          showsUserInterface: true,
        ),
      ],
    );

    await _plugin.show(
      id: 5999,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: _appNotificationIosSound,
        ),
      ),
      payload: 'fasting:test',
    );
  }

  /// Hourly Lock Screen Quranic Ayah / Hadith Notifications (آية أو حديث كل ساعة على شاشة القفل)
  Future<void> scheduleHourlyLockScreenVerses({
    required PrayerPreferences preferences,
    bool showImmediate = true,
  }) async {
    if (!isSupported) return;
    await cancelLockScreenVerses();
    if (!preferences.lockScreenVerseEnabled) {
      return;
    }

    final now = DateTime.now();
    var slotId = 7001;
    const maxHourlySlots = 12; // Next 12 waking hours
    var scheduledCount = 0;

    // 1. Immediately post a verse so it appears on the lock screen right away
    if (showImmediate) {
      final immediateItem = getRandomLockScreenItem(
        contentType: preferences.lockScreenContentType,
      );
      await _showImmediateLockScreenVerseNotification(
        id: 7000,
        item: immediateItem,
      );
    }

    // 2. Schedule upcoming round hours
    final nextHour = DateTime(now.year, now.month, now.day, now.hour + 1, 0);

    for (int i = 0; i < 24; i++) {
      final scheduledTime = nextHour.add(Duration(hours: i));
      final hourOfDay = scheduledTime.hour;
      final isWakingHour = hourOfDay >= 7 && hourOfDay <= 23;

      if (isWakingHour &&
          scheduledTime.isAfter(now.add(const Duration(seconds: 30)))) {
        final item = getLockScreenItemForIndex(
          slotId,
          contentType: preferences.lockScreenContentType,
        );

        await _scheduleSingleLockScreenVerseNotification(
          id: slotId++,
          item: item,
          scheduledTime: scheduledTime,
        );
        scheduledCount++;

        if (scheduledCount >= maxHourlySlots) break;
      }
    }
  }

  Future<void> _showImmediateLockScreenVerseNotification({
    required int id,
    required LockScreenItem item,
  }) async {
    final bigTextStyle = BigTextStyleInformation(
      item.notificationBody,
      contentTitle: item.notificationTitle,
      summaryText: item.type == LockScreenItemType.quran
          ? 'ذكرني • آية وتدبر على شاشة القفل'
          : 'ذكرني • حديث نبوي على شاشة القفل',
    );

    final androidDetails = AndroidNotificationDetails(
      'lock_screen_verses_v2',
      'آية أو حديث كل ساعة (شاشة القفل)',
      channelDescription:
          'إظهار آية قرآنية كريمة أو حديث نبوي شريف كل ساعة على شاشة القفل للتأمل والتدبر',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: const RawResourceAndroidNotificationSound(_appNotificationRawSound),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      ticker: item.notificationTitle,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_lock_screen',
          '📖 فتح في التطبيق',
          showsUserInterface: true,
        ),
      ],
    );

    await _plugin.show(
      id: id,
      title: item.notificationTitle,
      body: item.notificationBody,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: _appNotificationIosSound,
        ),
      ),
      payload: item.payload,
    );
  }

  Future<void> _scheduleSingleLockScreenVerseNotification({
    required int id,
    required LockScreenItem item,
    required DateTime scheduledTime,
  }) async {
    final bigTextStyle = BigTextStyleInformation(
      item.notificationBody,
      contentTitle: item.notificationTitle,
      summaryText: item.type == LockScreenItemType.quran
          ? 'ذكرني • آية وتدبر على شاشة القفل'
          : 'ذكرني • حديث نبوي على شاشة القفل',
    );

    final androidDetails = AndroidNotificationDetails(
      'lock_screen_verses_v2',
      'آية أو حديث كل ساعة (شاشة القفل)',
      channelDescription:
          'إظهار آية قرآنية كريمة أو حديث نبوي شريف كل ساعة على شاشة القفل للتأمل والتدبر',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: const RawResourceAndroidNotificationSound(_appNotificationRawSound),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      ticker: item.notificationTitle,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_lock_screen',
          '📖 فتح في التطبيق',
          showsUserInterface: true,
        ),
      ],
    );

    const iosDetails = DarwinNotificationDetails(
      sound: _appNotificationIosSound,
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.active,
    );

    await _plugin.zonedSchedule(
      id: id,
      title: item.notificationTitle,
      body: item.notificationBody,
      scheduledDate: tz.TZDateTime.from(scheduledTime, tz.local),
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: item.payload,
    );
  }

  Future<void> cancelLockScreenVerses() async {
    if (!isSupported) return;
    try {
      for (int id = 7000; id < 7025; id++) {
        await _plugin.cancel(id: id);
      }
    } catch (_) {}
  }

  /// Immediate test notification for Lock Screen Ayah / Hadith
  Future<void> showTestLockScreenNotification({
    LockScreenItem? item,
    String contentType = 'both',
  }) async {
    if (!isSupported) return;
    await requestPermissions();

    final testItem = item ?? getRandomLockScreenItem(contentType: contentType);

    if (Platform.isWindows) {
      await showWindowsNotification(
        id: 6999,
        title: testItem.notificationTitle,
        body: testItem.notificationBody,
        payload: testItem.payload,
        actions: const [
          WindowsAction(
            content: '📖 فتح في التطبيق',
            arguments: 'open_lock_screen',
          ),
        ],
      );
      return;
    }
    final bigTextStyle = BigTextStyleInformation(
      testItem.notificationBody,
      contentTitle: testItem.notificationTitle,
      summaryText: testItem.type == LockScreenItemType.quran
          ? 'ذكرني • تجربة آية على شاشة القفل'
          : 'ذكرني • تجربة حديث على شاشة القفل',
    );

    final androidDetails = AndroidNotificationDetails(
      'lock_screen_verses_v2',
      'آية أو حديث كل ساعة (شاشة القفل)',
      channelDescription:
          'إظهار آية قرآنية كريمة أو حديث نبوي شريف كل ساعة على شاشة القفل للتأمل والتدبر',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'ic_stat_zekrni',
      sound: const RawResourceAndroidNotificationSound(_appNotificationRawSound),
      playSound: true,
      enableVibration: true,
      color: const Color(0xFF0D9488),
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      ticker: testItem.notificationTitle,
      styleInformation: bigTextStyle,
      actions: const [
        AndroidNotificationAction(
          'open_lock_screen',
          '📖 فتح في التطبيق',
          showsUserInterface: true,
        ),
      ],
    );

    await _plugin.show(
      id: 6999,
      title: testItem.notificationTitle,
      body: testItem.notificationBody,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: _appNotificationIosSound,
        ),
      ),
      payload: testItem.payload,
    );
  }

  void _setPendingRoute(String? route) {
    if (route == null || route.isEmpty) {
      return;
    }
    _pendingRoute = route;
    notifyListeners();
  }
}
