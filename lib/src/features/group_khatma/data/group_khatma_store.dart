import '../../../core/storage/app_local_store.dart';

/// تخزين محلي بسيط: اسم العرض وكودات الختمات اللي المستخدم دخلها.
///
/// الحساب مجهول (Anonymous Auth)، فالاسم بيتسأل مرة واحدة وبيتخزن على الجهاز،
/// وقائمة الختمات كذلك، لأن مفيش حساب حقيقي يتزامن بين الأجهزة.
class GroupKhatmaStore {
  GroupKhatmaStore(this._store);

  final AppLocalStore _store;

  static const String _nameKey = 'group_khatma_display_name';
  static const String _codesKey = 'group_khatma_codes';
  static const String _summaryKey = 'group_khatma_summaries';

  String get displayName => (_store.getString(_nameKey) ?? '').trim();

  bool get hasDisplayName => displayName.isNotEmpty;

  Future<void> setDisplayName(String name) =>
      _store.setString(_nameKey, name.trim());

  List<String> get joinedCodes {
    return _store
        .getJsonList(_codesKey)
        .map((item) => (item['code'] as String? ?? '').toUpperCase())
        .where((code) => code.isNotEmpty)
        .toList();
  }

  Future<void> rememberCode(String code) async {
    final normalized = code.toUpperCase();
    final codes = joinedCodes;
    if (codes.contains(normalized)) return;
    await _store.setJsonList(_codesKey, <Map<String, dynamic>>[
      <String, dynamic>{'code': normalized},
      ...codes.map((c) => <String, dynamic>{'code': c}),
    ]);
  }

  Future<void> forgetCode(String code) async {
    final normalized = code.toUpperCase();
    final codes = joinedCodes.where((c) => c != normalized);
    await _store.setJsonList(
      _codesKey,
      codes.map((c) => <String, dynamic>{'code': c}).toList(),
    );
  }

  /// آخر تقدم شافه المستخدم لكل ختمة، عشان قائمة الختمات تفضل ببلاش بدون
  /// قراءة الثلاثين جزء من جديد في كل مرة.
  Map<String, dynamic>? summaryFor(String code) {
    final normalized = code.toUpperCase();
    for (final item in _store.getJsonList(_summaryKey)) {
      if ((item['code'] as String? ?? '').toUpperCase() == normalized) {
        return item;
      }
    }
    return null;
  }

  Future<void> saveSummary({
    required String code,
    required String title,
    required int doneCount,
    required int claimedCount,
  }) async {
    final normalized = code.toUpperCase();
    final others = _store
        .getJsonList(_summaryKey)
        .where(
          (item) => (item['code'] as String? ?? '').toUpperCase() != normalized,
        )
        .toList();
    await _store.setJsonList(_summaryKey, <Map<String, dynamic>>[
      <String, dynamic>{
        'code': normalized,
        'title': title,
        'done': doneCount,
        'claimed': claimedCount,
        'at': DateTime.now().toIso8601String(),
      },
      ...others,
    ]);
  }
}
