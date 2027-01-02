# دليل التطوير المحلي

## التطبيق

من جذر المستودع شغّل:

```sh
flutter pub get
dart format lib test
flutter analyze lib test
flutter test
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run
```

لبناء Windows أو Android استخدم `flutter build windows --release` أو `flutter build apk --release` بعد تجهيز أدوات المنصة.

## الخادم

```sh
cd server
dart pub get
dart analyze
dart test
dart build cli -o build/ci
```

لاختبارات عامل التقارير، ثبّت متطلبات `gemini/requirements.txt` في بيئة Python مستقلة، ثم نفّذ من مجلد `server/gemini` الأمر `python -m unittest -v`.

## ملفات Drift

عند تغيير تعريفات الجداول، شغّل `dart run build_runner build` من جذر الحزمة المعنية بعد جلب اعتمادياتها. راجع تغييرات الملفات المولّدة واختبر الحزمة قبل اعتمادها.

## تنظيم التغييرات

احتفظ بالملفات المؤقتة ومخرجات البناء خارج Git. راجع مراجع الملفات قبل حذفها، وحدّث الاستيرادات والوثائق عند نقل الملفات. استخدم فرعاً مستقلاً وافتح طلب سحب للمراجعة.
