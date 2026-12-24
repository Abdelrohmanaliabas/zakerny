import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// خطأ مقروء للمستخدم في كل عمليات الختمة الجماعية.
class KhatmaException implements Exception {
  KhatmaException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// مجموعة الأجزاء المطلوبة محجوزة بالفعل عند شخص آخر.
class KhatmaRangeTakenException extends KhatmaException {
  KhatmaRangeTakenException(this.takenJuz)
    : super('الأجزاء ${takenJuz.join('، ')} محجوزة بالفعل. اختر غيرها.');

  final List<int> takenJuz;
}

/// تهيئة Firebase وتسجيل الدخول المجهول مرة واحدة لكل تشغيل.
///
/// كل المنطق في التطبيق نفسه: لا Cloud Functions ولا خطة مدفوعة. الحماية
/// تعتمد على قواعد Firestore الموجودة في firestore.rules بجذر المشروع.
class KhatmaBackend {
  KhatmaBackend._();

  static final KhatmaBackend instance = KhatmaBackend._();

  /// حروف الكود: بدون 0/O و1/I لتجنب اللبس عند قراءته بالتليفون.
  static const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const int codeLength = 6;

  final Random _random = Random.secure();

  FirebaseFirestore? _db;
  String? _uid;
  String? _errorMessage;
  Future<void>? _initFuture;

  FirebaseFirestore get db {
    final database = _db;
    if (database == null) {
      throw KhatmaException('خدمة الختمة الجماعية غير جاهزة بعد.');
    }
    return database;
  }

  String get uid {
    final currentUid = _uid;
    if (currentUid == null) {
      throw KhatmaException('خدمة الختمة الجماعية غير جاهزة بعد.');
    }
    return currentUid;
  }

  bool get isReady => _db != null && _uid != null;

  /// سبب تعذّر التشغيل، أو null لو كل شيء تمام.
  String? get errorMessage => _errorMessage;

  CollectionReference<Map<String, dynamic>> get khatmas =>
      db.collection('khatmas');

  DocumentReference<Map<String, dynamic>> khatmaDoc(String code) =>
      khatmas.doc(code.trim().toUpperCase());

  CollectionReference<Map<String, dynamic>> partsOf(String code) =>
      khatmaDoc(code).collection('parts');

  CollectionReference<Map<String, dynamic>> membersOf(String code) =>
      khatmaDoc(code).collection('members');

  /// يرجّع رسالة الخطأ إن فشل الإعداد، أو null عند النجاح.
  Future<String?> ensureReady() {
    _initFuture ??= _init();
    return _initFuture!.then((_) => _errorMessage);
  }

  Future<void> _init() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final auth = FirebaseAuth.instance;
      var user = auth.currentUser;
      if (user == null) {
        final credential = await auth.signInAnonymously();
        user = credential.user;
      }
      if (user == null) {
        _errorMessage = 'تعذر تسجيل الدخول المجهول إلى Firebase.';
        return;
      }
      _uid = user.uid;
      _db = FirebaseFirestore.instance;
    } on FirebaseException catch (error) {
      _errorMessage = _describe(error);
    } catch (_) {
      _errorMessage =
          'خدمة الختمة الجماعية تحتاج إعداد Firebase أولًا (google-services.json).';
    }
  }

  String _describe(FirebaseException error) {
    switch (error.code) {
      case 'auth/operation-not-allowed':
      case 'auth/admin-restricted-operation':
        return 'تسجيل الدخول المجهول غير مُفعَّل في Firebase Authentication.';
      case 'auth/network-request-failed':
        return 'لا يوجد اتصال بالإنترنت.';
      case 'core/no-app':
      case 'core/not-initialized':
        return 'ملف إعداد Firebase (google-services.json) غير موجود بعد.';
      case 'permission-denied':
        return 'صلاحيات Firestore غير مناسبة. راجع قواعد الأمان.';
      default:
        return error.message ?? 'تعذر الاتصال بـ Firebase (${error.code}).';
    }
  }

  /// كود جديد عشوائي، ويعيد المحاولة لو كان محجوزًا.
  Future<String> reserveNewCode({int attempts = 8}) async {
    for (var attempt = 0; attempt < attempts; attempt++) {
      final code = _generateCode();
      final snapshot = await khatmaDoc(code).get();
      if (!snapshot.exists) return code;
    }
    throw KhatmaException('تعذر توليد كود جديد، جرّب تاني.');
  }

  String _generateCode() {
    final buffer = StringBuffer();
    for (var i = 0; i < codeLength; i++) {
      buffer.write(codeAlphabet[_random.nextInt(codeAlphabet.length)]);
    }
    return buffer.toString();
  }

  /// كود صالح للبحث: 6 حروف/أرقام من نفس الأبجدية.
  static String? normalizeCode(String input) {
    final cleaned = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.length != codeLength) return null;
    return cleaned;
  }
}
