import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/storage/app_local_store.dart';
import '../data/lock_screen_items.dart';
import '../domain/lock_screen_config.dart';

class LockScreenWallpaperService {
  LockScreenWallpaperService(this._store);

  static const String _storeKey = 'lock_screen_wallpaper_config_v1';
  static const MethodChannel _channel = MethodChannel(
    'com.zakerny.app/prayer_widget',
  );

  final AppLocalStore _store;

  LockScreenConfig loadConfig() {
    return LockScreenConfig.fromJsonString(_store.getString(_storeKey));
  }

  Future<void> saveConfig(
    LockScreenConfig config, {
    bool refreshStaticNow = false,
  }) async {
    await _store.setString(_storeKey, config.toJsonString());
    if (kIsWeb || !Platform.isAndroid) return;

    final items = buildItemPool(config.contentType);
    final payload = <String, dynamic>{
      'bgMode': config.bgMode,
      'presetAsset': config.presetAsset,
      'layoutStyle': config.layoutStyle,
      'showPrayers': config.showPrayerTimes,
      'verticalOffset': config.verticalOffsetRatio,
      'scrimOpacity': config.topScrimOpacity,
      'fontScale': config.fontScale,
      'manualSeed': config.manualSeed,
      'autoStaticEnabled': config.autoStaticEnabled,
      'itemsJson': jsonEncode(items.map((e) => e.toNativeJson()).toList()),
      'refreshStaticNow': refreshStaticNow,
    };

    try {
      await _channel.invokeMethod('saveLockScreenConfig', payload);
    } catch (_) {}
  }

  Future<bool> applyStaticLockWallpaper(LockScreenConfig config) async {
    final nextConfig = config.copyWith(autoStaticEnabled: true);
    await saveConfig(nextConfig, refreshStaticNow: false);
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'applyLockScreenStaticWallpaper',
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> disableAutoStaticUpdate(LockScreenConfig config) async {
    final nextConfig = config.copyWith(autoStaticEnabled: false);
    await saveConfig(nextConfig, refreshStaticNow: false);
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('disableLockScreenAutoUpdate');
    } catch (_) {}
  }

  Future<bool> openLiveWallpaperChooser(LockScreenConfig config) async {
    await saveConfig(config, refreshStaticNow: false);
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openLiveWallpaperChooser');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> pickCustomImage() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('pickLockScreenImage');
    } catch (_) {
      return null;
    }
  }

  Future<String?> getCustomImagePath() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getCustomLockScreenImagePath');
    } catch (_) {
      return null;
    }
  }

  static List<LockScreenItem> buildItemPool(String contentType) {
    if (contentType == 'quran') {
      return curatedQuranVerses;
    } else if (contentType == 'hadith') {
      return curatedHadiths;
    } else {
      final maxLen = curatedQuranVerses.length > curatedHadiths.length
          ? curatedQuranVerses.length
          : curatedHadiths.length;
      final merged = <LockScreenItem>[];
      for (var i = 0; i < maxLen; i++) {
        if (i < curatedQuranVerses.length) {
          merged.add(curatedQuranVerses[i]);
        }
        if (i < curatedHadiths.length) {
          merged.add(curatedHadiths[i]);
        }
      }
      return merged;
    }
  }

  static LockScreenItem resolveCurrentItem(LockScreenConfig config) {
    final pool = buildItemPool(config.contentType);
    if (pool.isEmpty) {
      return curatedQuranVerses.first;
    }
    final hourSlot = DateTime.now().millisecondsSinceEpoch ~/ 3600000;
    final idx = ((hourSlot + config.manualSeed) % pool.length + pool.length) %
        pool.length;
    return pool[idx];
  }
}
