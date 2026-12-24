import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/group_khatma_models.dart';

/// لينك الدعوة للختمة: zakerny://khatma/CODE
///
/// الرابط بيوصل من أندرويد عبر قناة منفصلة عن قناة الودجت، وبيرجّع الكود
/// للتطبيق. لو الرابط مش متاح على جهاز أو نظام، الكود نفسه بديل دائم.
class KhatmaLinkService {
  static const String scheme = 'zakerny';
  static const MethodChannel _channel = MethodChannel(
    'com.zakerny.app/khatma_link',
  );

  static String linkFor(String code) => '$scheme://khatma/$code';

  static String shareMessage(GroupKhatma khatma) {
    final code = khatma.code;
    final buffer = StringBuffer()
      ..writeln(
        'انضم لختمة القرآن الجماعية «${khatma.title}» على تطبيق ذكرني.',
      );
    if (khatma.hasDedication) {
      buffer.writeln(khatma.dedication);
    }
    buffer
      ..writeln()
      ..writeln('كود الختمة: $code')
      ..writeln('اللينك: ${linkFor(code)}')
      ..writeln()
      ..writeln(
        'لو تطبيق «ذكرني» مش على جهازك: نزّله، وافتح «الختمة الجماعية» من '
        'الصفحة الرئيسية، واختار «انضم بكود»، واكتب الكود $code.',
      );
    return buffer.toString().trim();
  }

  /// يستخرج الكود من لينك أو من نص دعوة كامل، ويرجّع null لو مفيش كود صالح.
  static String? codeFromText(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;

    final link = RegExp(
      'zakerny://khatma/([A-Za-z0-9]{6})',
      caseSensitive: false,
    ).firstMatch(text);
    if (link != null) return _normalize(link.group(1)!);

    final token = RegExp(
      r'(?<![A-Za-z0-9])([A-HJ-NP-Za-hj-np-z2-9]{6})(?![A-Za-z0-9])',
    ).firstMatch(text);
    if (token != null) return _normalize(token.group(1)!);

    return null;
  }

  static String? _normalize(String candidate) {
    final cleaned = candidate.toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    return cleaned.length == 6 ? cleaned : null;
  }

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  /// كود وصل مع فتح التطبيق من لينك (لو التطبيق كان مقفول).
  static Future<String?> initialCode() async {
    if (!_isAndroid) return null;
    try {
      final uri = await _channel.invokeMethod<String>('getInitialUri');
      return codeFromText(uri);
    } catch (_) {
      return null;
    }
  }

  /// كود وصل والتطبيق شغّال بالفعل.
  static void listen(void Function(String code) onCode) {
    if (!_isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onUri' && call.arguments is String) {
        final code = codeFromText(call.arguments as String);
        if (code != null) onCode(code);
      }
      return null;
    });
  }
}
