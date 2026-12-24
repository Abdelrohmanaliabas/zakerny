import 'package:cloud_firestore/cloud_firestore.dart';

/// نماذج الختمة الجماعية: ختمة يشترك فيها مجموعة أشخاص، كل واحد يحجز أجزاءً
/// من الثلاثين جزءًا ويعلّم عليها عند إتمام القراءة.
class GroupKhatma {
  const GroupKhatma({
    required this.code,
    required this.title,
    required this.ownerUid,
    required this.ownerName,
    this.dedication = '',
    this.createdAt,
  });

  /// كود الختمة وهو نفسه معرّف المستند في Firestore.
  final String code;
  final String title;

  /// نص اختياري للختمة على روح متوفى، مثال: «على روح الحاج محمد».
  final String dedication;
  final String ownerUid;
  final String ownerName;
  final DateTime? createdAt;

  static const int totalParts = 30;

  bool get hasDedication => dedication.trim().isNotEmpty;

  String get displayTitle => hasDedication ? '$title · $dedication' : title;

  factory GroupKhatma.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return GroupKhatma(
      code: doc.id,
      title: (data['title'] as String?)?.trim().isNotEmpty == true
          ? (data['title'] as String).trim()
          : 'ختمة القرآن الكريم',
      dedication: (data['dedication'] as String?)?.trim() ?? '',
      ownerUid: data['ownerUid'] as String? ?? '',
      ownerName: (data['ownerName'] as String?)?.trim().isNotEmpty == true
          ? (data['ownerName'] as String).trim()
          : 'منشئ الختمة',
      createdAt: _toDate(data['createdAt']),
    );
  }

  static DateTime? _toDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

/// حجز جزء واحد من الختمة: من حجزه وهل تمت قراءته.
class KhatmaPart {
  const KhatmaPart({
    required this.juz,
    required this.uid,
    required this.name,
    required this.done,
    this.claimedAt,
    this.doneAt,
  });

  final int juz;
  final String uid;
  final String name;
  final bool done;
  final DateTime? claimedAt;
  final DateTime? doneAt;

  factory KhatmaPart.fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawJuz = data['juz'];
    return KhatmaPart(
      juz: rawJuz is num
          ? rawJuz.toInt()
          : int.tryParse('$rawJuz') ?? int.tryParse(doc.id) ?? 0,
      uid: data['uid'] as String? ?? '',
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? (data['name'] as String).trim()
          : 'قارئ',
      done: data['done'] as bool? ?? false,
      claimedAt: GroupKhatma._toDate(data['claimedAt']),
      doneAt: GroupKhatma._toDate(data['doneAt']),
    );
  }
}

/// عضو في الختمة، يُسجَّل عند الإنشاء أو الانضمام بالكود.
class KhatmaMember {
  const KhatmaMember({required this.uid, required this.name, this.joinedAt});

  final String uid;
  final String name;
  final DateTime? joinedAt;

  factory KhatmaMember.fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return KhatmaMember(
      uid: data['uid'] as String? ?? doc.id,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? (data['name'] as String).trim()
          : 'قارئ',
      joinedAt: GroupKhatma._toDate(data['joinedAt']),
    );
  }
}

/// حساب الحالة المجمّعة للختمة من الأجزاء المحجوزة.
class KhatmaProgress {
  const KhatmaProgress({required this.parts, required this.memberCount});

  final Map<int, KhatmaPart> parts;
  final int memberCount;

  static const int total = GroupKhatma.totalParts;

  int get claimedCount => parts.length;
  int get doneCount => parts.values.where((p) => p.done).length;
  int get remainingCount => total - doneCount;
  bool get isComplete => doneCount >= total;
  double get fraction => total == 0 ? 0 : doneCount / total;

  List<int> get freeJuz {
    final result = <int>[];
    for (var juz = 1; juz <= total; juz++) {
      if (!parts.containsKey(juz)) result.add(juz);
    }
    return result;
  }

  List<KhatmaPart> partsOf(String uid) {
    final owned = parts.values.where((p) => p.uid == uid).toList();
    owned.sort((a, b) => a.juz.compareTo(b.juz));
    return owned;
  }

  /// كل الأجزاء المحجوزة لمستخدم واحد مجمّعة في نطاقات متصلة، مثال: [٣–٥، ٩].
  List<List<int>> rangesOf(String uid) {
    final owned = partsOf(uid).map((p) => p.juz).toList();
    final ranges = <List<int>>[];
    for (final juz in owned) {
      if (ranges.isNotEmpty && ranges.last.last == juz - 1) {
        ranges.last.add(juz);
      } else {
        ranges.add(<int>[juz]);
      }
    }
    return ranges;
  }
}

/// أسماء الأجزاء بالعربية من الأول إلى الثلاثين.
const List<String> kJuzNames = <String>[
  'الأول',
  'الثاني',
  'الثالث',
  'الرابع',
  'الخامس',
  'السادس',
  'السابع',
  'الثامن',
  'التاسع',
  'العاشر',
  'الحادي عشر',
  'الثاني عشر',
  'الثالث عشر',
  'الرابع عشر',
  'الخامس عشر',
  'السادس عشر',
  'السابع عشر',
  'الثامن عشر',
  'التاسع عشر',
  'العشرون',
  'الحادي والعشرون',
  'الثاني والعشرون',
  'الثالث والعشرون',
  'الرابع والعشرون',
  'الخامس والعشرون',
  'السادس والعشرون',
  'السابع والعشرون',
  'الثامن والعشرون',
  'التاسع والعشرون',
  'الثلاثون',
];

String juzLabel(int juz) => juz >= 1 && juz <= kJuzNames.length
    ? 'الجزء ${kJuzNames[juz - 1]}'
    : 'الجزء $juz';
