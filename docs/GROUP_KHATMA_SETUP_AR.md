# إعداد Firebase للختمة الجماعية (خطوات مرة واحدة)

الختمة الجماعية بتشتغل على Firebase (مجاني بالكامل، بدون بطاقة وبدون Cloud Functions).
الكود جاهز ومظبوط، والفاضل بس الخطوات دي في لوحة Firebase، وبعدها تحط ملف واحد في المشروع.

## 1. اعمل مشروع Firebase

1. افتح <https://console.firebase.google.com> واضغط **Add project**.
2. اسم المشروع: `zakerny` (أو أي اسم).
3. Google Analytics: **تقدر تقفلها** (مش مستخدمة، والاختيار مجاني في الحالتين).
4. **Create project**.

## 2. ضيف تطبيق أندرويد

1. من صفحة المشروع اضغط أيقونة أندرويد **Add app → Android**.
2. **Android package name**: `com.zakerny.app` — لازم يكون بالحرف ده بالظبط.
3. App nickname: `zakerny`.
4. **Debug signing certificate SHA-1**: سيبه فاضي (مش محتاجينه، إحنا مش بنستخدم تسجيل دخول بجوجل).
5. **Register app** → **Download google-services.json**.
6. حط الملف هنا بالظبط: `android/app/google-services.json`
   (الملف ده متضاف في `.gitignore`، فمش هيتعملّه commit على الريبو العام.)

## 3. فعّل الدخول المجهول

1. من القائمة الجانبية: **Build → Authentication → Get started**.
2. تبويب **Sign-in method** → **Anonymous** → **Enable** → **Save**.

## 4. اعمل Firestore

1. **Build → Firestore Database → Create database**.
2. اختار **Production mode** (مش test mode).
3. Location: اختار `eur3 (europe-west)` — الأقرب لمصر. (الاختيار ده ما بيتغيرش بعد كده.)

## 5. الصق قواعد الأمان

1. في Firestore اضغط تبويب **Rules**.
2. امسح اللي موجود، والصق كل محتوى ملف `firestore.rules` اللي في جذر المشروع.
3. **Publish**.

## 6. شغّل التطبيق

```powershell
cd C:\projects\zakerny
flutter pub get
flutter run
```

بعد كده: الرئيسية → **الختمة الجماعية** → **اعمل ختمة** → هيطلع كود 6 حروف → ابعت الكود
لأصحابك، وكل واحد يدخل **انضم بكود**.

## لو حصلت مشكلة

| الرسالة | السبب والحل |
| --- | --- |
| «الختمة الجماعية محتاجة إعداد Firebase» | `google-services.json` مش موجود في `android/app/` أو اسم الباكدج مختلف. |
| «تسجيل الدخول المجهول غير مُفعَّل» | خطوة 3 ما اتعملتش. |
| `permission-denied` | القواعد مش متعملها Publish، أو لصقت قواعد تانية. |
| التطبيق بيفتح وبعدين بيقفل عند فتح الختمة | `flutter clean` ثم `flutter pub get` ثم `flutter run` (بعد إضافة Firebase). |

ملاحظة: أي تعديل في `google-services.json` أو `pubspec.yaml` محتاج `flutter clean` مرة واحدة.
