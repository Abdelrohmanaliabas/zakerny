import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/group_khatma_models.dart';
import 'khatma_backend.dart';

/// كل عمليات القراءة والكتابة للختمة الجماعية.
///
/// الحجز بيتم داخل transaction على مستندات الأجزاء نفسها، فأي محاولتين
/// متزامنتين لنفس الجزء واحدة منهما فقط تنجح، والتانية بتتراجع تلقائيًا.
class GroupKhatmaRepository {
  GroupKhatmaRepository({KhatmaBackend? backend})
    : _backend = backend ?? KhatmaBackend.instance;

  final KhatmaBackend _backend;

  Future<String?> ensureReady() => _backend.ensureReady();

  String get uid => _backend.uid;

  // ---------------------------------------------------------------- إنشاء

  Future<GroupKhatma> createKhatma({
    required String title,
    required String dedication,
    required String ownerName,
  }) async {
    await _ensureReadyOrThrow();
    final cleanTitle = title.trim().isEmpty
        ? 'ختمة القرآن الكريم'
        : title.trim();
    final cleanName = ownerName.trim().isEmpty
        ? 'منشئ الختمة'
        : ownerName.trim();

    for (var attempt = 0; attempt < 5; attempt++) {
      final code = await _backend.reserveNewCode();
      final ref = _backend.khatmaDoc(code);
      try {
        await _backend.db.runTransaction((transaction) async {
          final snapshot = await transaction.get(ref);
          if (snapshot.exists) {
            throw _CodeTakenException();
          }
          transaction.set(ref, <String, dynamic>{
            'code': code,
            'title': cleanTitle,
            'dedication': dedication.trim(),
            'ownerUid': _backend.uid,
            'ownerName': cleanName,
            'createdAt': FieldValue.serverTimestamp(),
          });
        });
      } on _CodeTakenException {
        continue;
      }

      await _backend.membersOf(code).doc(_backend.uid).set(<String, dynamic>{
        'uid': _backend.uid,
        'name': cleanName,
        'joinedAt': FieldValue.serverTimestamp(),
      });

      final snapshot = await ref.get();
      return GroupKhatma.fromSnapshot(snapshot);
    }
    throw KhatmaException('تعذر إنشاء الختمة، جرّب تاني.');
  }

  // ---------------------------------------------------------------- انضمام

  Future<GroupKhatma> joinByCode({
    required String code,
    required String name,
  }) async {
    await _ensureReadyOrThrow();
    final normalized = KhatmaBackend.normalizeCode(code);
    if (normalized == null) {
      throw KhatmaException('الكود لازم يكون ٦ حروف أو أرقام.');
    }
    final snapshot = await _backend.khatmaDoc(normalized).get();
    if (!snapshot.exists) {
      throw KhatmaException('مفيش ختمة بالكود ده. راجع الكود مع صاحبها.');
    }
    final cleanName = name.trim().isEmpty ? 'قارئ' : name.trim();
    await _backend
        .membersOf(normalized)
        .doc(_backend.uid)
        .set(<String, dynamic>{
          'uid': _backend.uid,
          'name': cleanName,
          'joinedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
    return GroupKhatma.fromSnapshot(snapshot);
  }

  // ---------------------------------------------------------------- قراءة

  Future<GroupKhatma?> fetchKhatma(String code) async {
    await _ensureReadyOrThrow();
    final snapshot = await _backend.khatmaDoc(code).get();
    if (!snapshot.exists) return null;
    return GroupKhatma.fromSnapshot(snapshot);
  }

  Stream<GroupKhatma?> watchKhatma(String code) {
    return _backend
        .khatmaDoc(code)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.exists ? GroupKhatma.fromSnapshot(snapshot) : null,
        );
  }

  Stream<Map<int, KhatmaPart>> watchParts(String code) {
    return _backend.partsOf(code).snapshots().map((snapshot) {
      final parts = <int, KhatmaPart>{};
      for (final doc in snapshot.docs) {
        final part = KhatmaPart.fromSnapshot(doc);
        if (part.juz > 0) parts[part.juz] = part;
      }
      return parts;
    });
  }

  Stream<List<KhatmaMember>> watchMembers(String code) {
    return _backend.membersOf(code).snapshots().map((snapshot) {
      final members = snapshot.docs.map(KhatmaMember.fromSnapshot).toList();
      members.sort((a, b) => a.name.compareTo(b.name));
      return members;
    });
  }

  // ---------------------------------------------------------------- الحجز

  Future<List<int>> claimRange({
    required String code,
    required int fromJuz,
    required int toJuz,
    required String name,
  }) async {
    await _ensureReadyOrThrow();
    final start = fromJuz.clamp(1, GroupKhatma.totalParts);
    final end = toJuz.clamp(1, GroupKhatma.totalParts);
    if (end < start) {
      throw KhatmaException('نهاية النطاق لازم تكون بعد بدايته.');
    }
    final cleanName = name.trim().isEmpty ? 'قارئ' : name.trim();
    final khatmaRef = _backend.khatmaDoc(code);
    final partsRef = _backend.partsOf(code);
    final memberRef = _backend.membersOf(code).doc(_backend.uid);

    return _backend.db.runTransaction<List<int>>((transaction) async {
      final khatmaSnapshot = await transaction.get(khatmaRef);
      if (!khatmaSnapshot.exists) {
        throw KhatmaException('الختمة مش موجودة.');
      }

      final taken = <int>[];
      for (var juz = start; juz <= end; juz++) {
        final snapshot = await transaction.get(partsRef.doc('$juz'));
        if (snapshot.exists) taken.add(juz);
      }
      if (taken.isNotEmpty) {
        throw KhatmaRangeTakenException(taken);
      }

      final memberSnapshot = await transaction.get(memberRef);

      for (var juz = start; juz <= end; juz++) {
        transaction.set(partsRef.doc('$juz'), <String, dynamic>{
          // نص مش رقم: القواعد تقدر تقارن المعرّف بالقيمة، فمستحيل مستند
          // الجزء يقول إنه جزء تاني.
          'juz': '$juz',
          'uid': _backend.uid,
          'name': cleanName,
          'done': false,
          'claimedAt': FieldValue.serverTimestamp(),
        });
      }
      if (!memberSnapshot.exists) {
        transaction.set(memberRef, <String, dynamic>{
          'uid': _backend.uid,
          'name': cleanName,
          'joinedAt': FieldValue.serverTimestamp(),
        });
      }
      return List<int>.generate(end - start + 1, (index) => start + index);
    });
  }

  Future<void> releasePart({required String code, required int juz}) async {
    await _ensureReadyOrThrow();
    await _backend.partsOf(code).doc('$juz').delete();
  }

  Future<void> setPartDone({
    required String code,
    required int juz,
    required bool done,
  }) async {
    await _ensureReadyOrThrow();
    await _backend.partsOf(code).doc('$juz').update(<String, dynamic>{
      'done': done,
      'doneAt': done ? FieldValue.serverTimestamp() : null,
    });
  }

  Future<void> _ensureReadyOrThrow() async {
    final error = await _backend.ensureReady();
    if (error != null) throw KhatmaException(error);
  }
}

class _CodeTakenException implements Exception {
  const _CodeTakenException();
}
