import 'dart:convert';

import 'package:adhan_dart/adhan_dart.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/location/city_detector.dart';
import '../../../core/storage/app_local_store.dart';
import '../domain/prayer_day.dart';
import '../domain/prayer_preferences.dart';

class PrayerRepository {
  PrayerRepository(this._store);

  static const _prefsKey = 'prayer_preferences';
  final AppLocalStore _store;

  // Screens call getPreferences() and timesFor() from build(); the home screen
  // does it once per second for its countdown. Decoding the preference JSON and
  // running the adhan solar calculation on every one of those calls is pure
  // repeat work, so both are memoised. The preference cache is validated
  // against the raw stored string, so a write from any other repository
  // instance is still picked up immediately.
  String? _prefsRaw;
  PrayerPreferences? _prefsCache;

  static const _maxCachedDays = 8;
  static final Map<String, PrayerDay> _dayCache = <String, PrayerDay>{};

  PrayerPreferences getPreferences() {
    final raw = _store.getString(_prefsKey);
    if (raw != null && raw == _prefsRaw && _prefsCache != null) {
      return _prefsCache!;
    }
    final prefs = raw == null
        ? PrayerPreferences.defaults()
        : PrayerPreferences.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
    _prefsRaw = raw;
    _prefsCache = prefs;
    return prefs;
  }

  Future<void> savePreferences(PrayerPreferences prefs) {
    _prefsRaw = null;
    _prefsCache = null;
    return _store.setJson(_prefsKey, prefs.toJson());
  }

  Future<PrayerPreferences> useCurrentLocation(
    PrayerPreferences current,
  ) async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('لم يتم منح إذن الموقع');
    }
    final position = await Geolocator.getCurrentPosition();
    final detectedCity = await CityDetector.detectCity(
      position.latitude,
      position.longitude,
    );
    return current.copyWith(
      city: detectedCity,
      latitude: position.latitude,
      longitude: position.longitude,
      useCurrentLocation: true,
    );
  }

  PrayerDay timesFor(DateTime date, PrayerPreferences prefs) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final cacheKey = '${normalizedDate.year}-${normalizedDate.month}-'
        '${normalizedDate.day}|${prefs.latitude}|${prefs.longitude}|'
        '${prefs.calculationMethod}|${prefs.madhab}';
    final cached = _dayCache[cacheKey];
    if (cached != null) return cached;
    final params = switch (prefs.calculationMethod) {
      'egyptian' => CalculationMethodParameters.egyptian(),
      'ummAlQura' => CalculationMethodParameters.ummAlQura(),
      _ => CalculationMethodParameters.muslimWorldLeague(),
    };
    params.madhab = prefs.madhab == 'hanafi' ? Madhab.hanafi : Madhab.shafi;
    final times = PrayerTimes(
      date: normalizedDate,
      coordinates: Coordinates(prefs.latitude, prefs.longitude),
      calculationParameters: params,
    );
    final day = PrayerDay(
      prayers: [
        PrayerMoment(key: 'fajr', name: 'الفجر', time: times.fajr.toLocal()),
        PrayerMoment(
          key: 'sunrise',
          name: 'الشروق',
          time: times.sunrise.toLocal(),
        ),
        PrayerMoment(key: 'dhuhr', name: 'الظهر', time: times.dhuhr.toLocal()),
        PrayerMoment(key: 'asr', name: 'العصر', time: times.asr.toLocal()),
        PrayerMoment(
          key: 'maghrib',
          name: 'المغرب',
          time: times.maghrib.toLocal(),
        ),
        PrayerMoment(key: 'isha', name: 'العشاء', time: times.isha.toLocal()),
      ],
    );
    if (_dayCache.length >= _maxCachedDays) {
      _dayCache.remove(_dayCache.keys.first);
    }
    _dayCache[cacheKey] = day;
    return day;
  }
}
