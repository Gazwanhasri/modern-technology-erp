# التقنية الحديثة ERP – Modern Technology ERP

تطبيق Flutter لنظامي Windows وAndroid. البنية والمراحل: `docs/ARCHITECTURE.md`.

## التشغيل
    flutter pub get
    flutter analyze
    flutter test
    flutter run -d windows     # على Windows، يتطلب Visual Studio مع Desktop development with C++
    flutter run                # على جهاز Android موصول
    flutter build apk --release
    flutter build windows --release

## فحص بيئة Windows
    powershell -ExecutionPolicy Bypass -File tools\check_env.ps1

نسخة الويب تُستخدم للمعاينة أثناء التطوير فقط. ملف APK الحالي موقّع بمفتاح تجريبي.
