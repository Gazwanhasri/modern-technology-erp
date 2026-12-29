# دليل الدمج والتنفيذ المحلي — التقنية الحديثة ERP

هذه الحزمة تحتوي على الملفات الجديدة والمُحسَّنة جاهزة للنسخ فوق مجلد مشروعك:

## 1. الحزم المطلوبة (اختياري حسب الميزة)
أضفها في `pubspec.yaml` فقط عند الحاجة:
- `flutter_contacts` (استيراد جهات الاتصال على Android)
- `image_picker` (صور قبل/بعد للمشاريع)
- `url_launcher` (روابط الخريطة وواتساب إن لم تكن مضافة مسبقاً)

## 2. خطوات التنفيذ بالترتيب
```bash
# 1. فرع نظيف
git checkout -b feat/solar-workflow-and-sync

# 2. بعد نسخ ملفات الحزمة إلى مشروعك وتحديث AppDatabase بالجداول الجديدة:
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 3. التنسيق والفحص والاختبار
dart format lib test
flutter analyze
flutter test

# 4. فحص الخادم
cd server && dart analyze && dart test && cd ..

# 5. الرفع إلى GitHub
git status
git add .
git commit -m "feat: hardened signing, one-click sync, solar workflow, and animated UI"
git push -u origin feat/solar-workflow-and-sync
```

## 3. تنظيف إضافي مقترح قبل الرفع
- دمج `lib/whatsapp/` مع `lib/features/whatsapp/` لإزالة الازدواجية.
- حذف `lib/features/placeholder/` إن لم يكن مستورداً في أي مكان.
- في `.github/workflows/ci.yml`: أضف `-PallowDebugReleaseSigning=true` لخطوة `android-compile`.
