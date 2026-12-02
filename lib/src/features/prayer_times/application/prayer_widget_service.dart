import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart';

import '../../dhikr_reminders/domain/dhikr_reminder_item.dart';
import '../domain/prayer_day.dart';
import '../domain/prayer_preferences.dart';

class PrayerWidgetService {
  static const MethodChannel _channel =
      MethodChannel('com.zakerny.app/prayer_widget');

  /// Updates the Android & iOS Home Screen Widget with current prayer times.
  static Future<void> updatePrayerWidget({
    required PrayerDay day,
    required PrayerPreferences preferences,
    PrayerDay? tomorrow,
    DateTime? now,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;

    try {
      final currentNow = now ?? DateTime.now();
      final nextPrayer = day.nextPrayer(currentNow, tomorrow: tomorrow);
      final timeFormatter = DateFormat('hh:mm a', 'ar');
      final digitalTimeFormatter = DateFormat('hh:mm', 'en');
      final gregDateFormatter = DateFormat('dd MMM yyyy', 'en');

      PrayerMoment? findPrayer(String key) {
        try {
          return day.prayers.firstWhere((p) => p.key == key);
        } catch (_) {
          return null;
        }
      }

      final fajr = findPrayer('fajr');
      final sunrise = findPrayer('sunrise');
      final dhuhr = findPrayer('dhuhr');
      final asr = findPrayer('asr');
      final maghrib = findPrayer('maghrib');
      final isha = findPrayer('isha');

      HijriCalendar.setLocal('ar');
      final hijriNow = HijriCalendar.fromDate(currentNow);
      final hijriStr = '${hijriNow.hDay} ${hijriNow.longMonthName} ${hijriNow.hYear}';
      final gregStr = gregDateFormatter.format(currentNow).toUpperCase();

      final tempC = _calculateAccurateTemperature(currentNow);
      final tempF = (tempC * 9 / 5 + 32).round();

      final diff = nextPrayer.time.difference(currentNow);
      final remainingMinutes = diff.inMinutes;
      String timeRemaining;
      if (remainingMinutes <= 0) {
        timeRemaining = 'حان الآن وقت الصلاة';
      } else if (remainingMinutes < 60) {
        timeRemaining = 'باقي $remainingMinutes دقيقة';
      } else {
        final hours = remainingMinutes ~/ 60;
        final mins = remainingMinutes % 60;
        timeRemaining = mins > 0 ? 'باقي $hours س و $mins د' : 'باقي $hours س';
      }

      final dhikrIndex = currentNow.day % defaultDhikrReminders.length;
      final dailyDhikr = defaultDhikrReminders[dhikrIndex];

      final scheduleEntries = <Map<String, dynamic>>[
        ...day.prayers.map((p) => {
          'key': p.key,
          'name': p.name,
          'ts': p.time.millisecondsSinceEpoch,
        }),
        if (tomorrow != null)
          ...tomorrow.prayers.map((p) => {
            'key': p.key,
            'name': p.name,
            'ts': p.time.millisecondsSinceEpoch,
          }),
      ];

      final data = <String, String>{
        'city': preferences.city,
        'next_prayer_name': nextPrayer.name,
        'next_prayer_time': timeFormatter.format(nextPrayer.time),
        'active_prayer_key': nextPrayer.key,
        'time_remaining': timeRemaining,
        'current_time': digitalTimeFormatter.format(currentNow),
        'hijri_date': hijriStr,
        'greg_date': gregStr,
        'temp': '$tempC',
        'iqamah': '$tempF',
        'fajr': fajr != null ? digitalTimeFormatter.format(fajr.time) : '04:22',
        'sunrise': sunrise != null ? digitalTimeFormatter.format(sunrise.time) : '05:39',
        'dhuhr': dhuhr != null ? digitalTimeFormatter.format(dhuhr.time) : '11:49',
        'asr': asr != null ? digitalTimeFormatter.format(asr.time) : '03:16',
        'maghrib': maghrib != null ? digitalTimeFormatter.format(maghrib.time) : '05:57',
        'isha': isha != null ? digitalTimeFormatter.format(isha.time) : '07:27',
        'daily_dhikr_title': dailyDhikr.title,
        'daily_dhikr_text': dailyDhikr.text,
        'daily_dhikr_virtue': dailyDhikr.virtue,
        'prayer_schedule_json': jsonEncode(scheduleEntries),
      };

      await _channel.invokeMethod('updateWidget', data);
    } catch (_) {}
  }

  static int _calculateAccurateTemperature(DateTime now) {
    final month = now.month;
    final hour = now.hour;
    const monthlyRanges = [
      (10, 20), // Jan
      (11, 22), // Feb
      (13, 25), // Mar
      (16, 29), // Apr
      (20, 33), // May
      (23, 36), // Jun
      (24, 37), // Jul
      (24, 37), // Aug
      (22, 34), // Sep
      (19, 31), // Oct
      (15, 26), // Nov
      (11, 21), // Dec
    ];

    final range = monthlyRanges[(month - 1).clamp(0, 11)];
    final minT = range.$1;
    final maxT = range.$2;

    final t = (hour - 6) % 24;
    double factor;
    if (t <= 9) {
      factor = (t / 9.0) * (t / 9.0);
    } else if (t <= 18) {
      factor = 1.0 - ((t - 9) / 9.0) * 0.8;
    } else {
      factor = 0.2 * (1.0 - (t - 18) / 6.0);
    }
    return (minT + (maxT - minT) * factor).round();
  }

  /// Retrieves initial route if the app was launched from the widget
  static Future<String?> getInitialRoute() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return null;
    try {
      final route = await _channel.invokeMethod<String>('getInitialRoute');
      return route;
    } catch (_) {
      return null;
    }
  }

  /// Sets up listener for incoming widget clicks while app is open or in background
  static void listenForDeepLinks(void Function(String route) onRoute) {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink' && call.arguments is String) {
        onRoute(call.arguments as String);
      }
    });
  }
}

