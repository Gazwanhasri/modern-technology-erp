# التقنية الحديثة ERP

تطبيق Flutter للهواتف وسطح المكتب والويب، مع خادم مستقل مبني باستخدام Dart وShelf. يحفظ التطبيق بياناته محلياً باستخدام Drift وSQLite.

## البدء

من جذر المستودع، باستخدام إصدار Flutter المحدد في `.github/workflows/ci.yml`:

```sh
flutter pub get
flutter analyze lib test
flutter test
flutter run
```

يمكن تشغيل سطح المكتب على Windows باستخدام `flutter run -d windows` بعد تثبيت أدوات تطوير سطح المكتب. لمعاينة الويب استخدم `flutter run -d chrome`.

## الخادم

```sh
cd server
dart pub get
dart analyze
dart test
dart run bin/server.dart
```

راجع [دليل النشر](docs/DEPLOYMENT.md) لإعداد متغيرات التشغيل والتخزين. يوضح [دليل Postman](docs/POSTMAN.md) استيراد المجموعة والبيئات.

## بنية المشروع

| المسار | المحتوى |
| --- | --- |
| `lib/app/` و`lib/ui/` | تشغيل التطبيق والتنقل ومكونات الواجهة |
| `lib/features/` | شاشات الميزات |
| `lib/data/` | جداول Drift ومستودعات البيانات والخدمات |
| `lib/core/` و`lib/shared/` | أدوات ومكونات مشتركة |
| `lib/sync/` | خدمات المزامنة |
| `server/` | خادم API واختباراته وعامل تحليل التقارير |
| `test/` | اختبارات التطبيق |
| `docs/` | أدلة البنية والتطوير والنشر وPostman |

## التطوير والتحقق

راجع [دليل التطوير](docs/DEVELOPMENT_AR.md) لأوامر التنسيق وتوليد Drift وتشغيل اختبارات العامل. يوضح [دليل البنية](docs/ARCHITECTURE.md) حدود المكونات والقرارات المتبعة.

يوضح [دليل المزامنة التلقائية](docs/SYNC_AR.md) طريقة التشغيل وحدود دمج البيانات.

تُنفّذ فحوص المنصات والبناء في سير عمل ERP CI عند فتح طلب سحب إلى `main`. يحتفظ المستودع بملفات Drift المولّدة المطلوبة للتشغيل.
