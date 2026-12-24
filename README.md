# التقنية الحديثة ERP – Modern Technology ERP

تطبيق Flutter لنظامي Windows وAndroid مع نسخة ويب للمعاينة وخادم API مستقل. البنية والمراحل: `docs/ARCHITECTURE.md`.

## حالة التنفيذ

- المرحلتان 1–2: البيئة، الهوية البصرية، التنقل، لوحة التحكم، الإعدادات (مظهر فاتح/داكن).
- المرحلة 3 (منجزة): قاعدة Drift/SQLite محلية، العملاء والموردون والأصناف (بحث، إضافة، تحرير، أرشفة/استعادة)، المبالغ أعداد صحيحة بأصغر وحدة، مفاتيح UUID.
- المرحلة 4 (منجزة): فواتير البيع والشراء (بنود ديناميكية، خصم وضريبة)، تحديث المخزون وحركاته تلقائيًا، تسجيل الدفعات، إلغاء الفاتورة وعكس المخزون، طباعة PDF عربية RTL بخط Tajawal، ولوحة تحكم بمؤشرات حقيقية ورسم مبيعات/مشتريات آخر 7 أيام.
- المرحلة 5 (منجزة): محاسبة مزدوجة (شجرة حسابات نظامية، قيود متوازنة تُنشأ تلقائيًا من الفواتير والدفعات والأرصدة الافتتاحية، عكس القيود عند الإلغاء)، صندوق بحركات واردة/صادرة، ميزان مراجعة، وكشوف حساب للعملاء والموردين. منع تجاوز الدفع لإجمالي الفاتورة.
- المرحلة 6 (منجزة): المشاريع (حالات محكومة، بنود تقدم، مصروفات مباشرة، ربط فواتير، ملخص مالي وهامش ومتابعة ميزانية) والصيانة (أرقام MNT متسلسلة، دورة حالة، تشخيص وعمالة وقطع، ربط بفاتورة بيع، تنبيه متأخرات).
- المرحلة 7 (منجزة): مراسلات WhatsApp عبر روابط wa.me الرسمية — قوالب عربية جاهزة وقابلة للتحرير بمتغيرات، تنقية أرقام دولية، سجل مراسلات مرتبط بالفواتير والصيانة، وأزرار إرسال سياقية في تفاصيل الفاتورة وطلب الصيانة. الإرسال التلقائي عبر WhatsApp Business API يحتاج حساب Meta (خارج النطاق الحالي).
- المرحلة 8 (منجزة مع إصلاحات): مزامنة ونسخ وأمان — إعدادات خادم محلية (عنوان + مفتاح API) مع فحص اتصال ورفع نسخة كاملة، ومزامنة تلقائية عند فتح التطبيق ترفع نسخة كاملة في الخلفية عند تفعيلها. أضيفت استعادة يدوية من الخادم مع تحقق النسخة وتأكيد المستخدم؛ تدمج بالمعرفات دون حذف السجلات المحلية الغائبة، وتحدّث السجلات المتطابقة بقيم الخادم. التحقق صارم بقائمة أعمدة مسموحة مع توحيد أسماء الأعمدة بين صيغة النسخة وأسماء SQLite الفعلية. مسارات خادم `/auth/check` و`/sync/status` و`/backup/export|import`، وحد أقصى 10MB لجسم الطلب (413). **حدود صادقة**: لا توجد مزامنة تفاضلية أو معالجة تلقائية للتعارضات؛ صدّر نسخة محلية قبل الاستعادة إذا كانت لديك تغييرات أحدث.
- المرحلة 9 (منجزة): التقارير والإنتاج — صفحة تقارير بفلتر فترة (اليوم/أسبوع/شهر/سنة/الكل): ملخص مالي ومستحقات، رسم مبيعات ومشتريات آخر 6 أشهر، كبار العملاء والموردين، تنبيه مخزون منخفض، وعدادات عمليات جارية؛ الفواتير الملغاة مستبعدة دائمًا. مسارات خادم `/api/v1/reports/summary|monthly|top-parties|low-stock`. ملفات نشر مكتملة (Dockerfile للواجهة والخادم، `server/railway.json`، `server/.env.example`) ودليل نشر في `docs/DEPLOYMENT.md`.
- خادم API (منجز): Dart/Shelf + SQLite في `server/` — نفس العمليات عبر HTTP مع مصادقة بمفتاح API، بما فيها مسارات المحاسبة والصندوق والكشوف.
- Postman (منجز): مجموعة وبيئتان جاهزتان في `docs/postman/` — انظر `docs/POSTMAN.md`.
- حالة الاختبارات وCI: اجتازت اختبارات Flutter (إلى جانب تحليل Flutter، وبناء الويب وWindows وAndroid، واختبارات Dart API الـ24، واختبارات عامل Gemini الـ5، وOpenAPI lint، وبناء Docker) جميع فحوص ERP CI السبعة بنجاح على طلب السحب #2 (بإجمالي 8/8 فحوص مع Gitar). المتبقي خارج النطاق الحالي: مزامنة تفاضلية وحل تعارضات تلقائي، إرسال WhatsApp تلقائي عبر Business API (يحتاج حساب Meta)، إعداد نشر Railway الفعلي ومفتاحه والتخزين الدائم — راجع القضايا المفتوحة #3 إلى #9 لمتابعة ما تبقى للإطلاق والميزات المستقبلية.

## التشغيل

    flutter pub get
    flutter analyze
    flutter test
    flutter run -d windows     # على Windows، يتطلب Visual Studio مع Desktop development with C++
    flutter run                # على جهاز Android موصول
    flutter build apk --release
    flutter build windows --release
    flutter build web --release --no-web-resources-cdn --no-wasm-dry-run

## فحص بيئة Windows

    powershell -ExecutionPolicy Bypass -File tools\check_env.ps1

يشغّل `.github/workflows/ci.yml` التحليل والاختبارات وبناء الويب والخادم، مع فحوص ترجمة Windows وAndroid عند الدفع إلى `main` أو فتح Pull Request. بناء Android في CI للتحقق فقط، ولا يُنتج إصدارًا موقّعًا بمفتاح إنتاجي.

نسخة الويب تُستخدم للمعاينة أثناء التطوير فقط. ملف APK الحالي موقّع بمفتاح تجريبي.

## خادم الـ API

    cd server
    dart pub get
    dart run build_runner build   # توليد كود Drift عند تغيير الجداول
    dart test                     # اختبارات التكامل
    PORT=8080 API_KEY=dev-key-change-me dart run bin/server.dart

المسارات: `GET /health`، و`/api/v1/customers|suppliers|products` (GET/POST/PUT/DELETE + `POST .../restore`)، و`/api/v1/invoices` (GET/POST، و`GET .../{id}` مع البنود، و`POST .../{id}/payments` لتسجيل دفعة، و`POST .../{id}/cancel` للإلغاء وعكس المخزون)، ومسارات المحاسبة: `GET /api/v1/accounts`، و`GET /api/v1/journal-entries`، و`GET|POST /api/v1/cash`، و`GET /api/v1/trial-balance`، و`GET /api/v1/statements/{sale|purchase}/{partyId}`، ومسارات المشاريع والصيانة: `/api/v1/projects` (مع `.../tasks` و`.../expenses` و`.../invoices` و`.../status`) و`/api/v1/maintenance` (مع `.../parts` و`.../diagnosis` و`.../invoice` و`.../status`)، ومسارات المراسلات: `/api/v1/message-templates` (GET/POST/PUT/DELETE) و`/api/v1/messages` (GET مع `?phone=`، POST)، ومسارات النسخ والمزامنة: `GET /api/v1/auth/check`، و`GET /api/v1/sync/status`، و`GET /api/v1/backup/export`، و`POST /api/v1/backup/import`، ومسارات التقارير: `GET /api/v1/reports/summary` (`?range=today|thisWeek|thisMonth|lastMonth|thisYear|all`)، و`GET /api/v1/reports/monthly` (`?months=`)، و`GET /api/v1/reports/top-parties` (`?kind=sale|purchase&range=&limit=`)، و`GET /api/v1/reports/low-stock` (`?thresholdMilli=`). المصادقة: `Authorization: Bearer <API_KEY>` أو `X-Api-Key`. الحذف أرشفة. التفاصيل: `docs/POSTMAN.md`.

## Postman

استورد `docs/postman/modern-tech-erp.postman_collection.json` وبيئة `docs/postman/local.postman_environment.json`، ثم شغّل الطلبات بالترتيب. انظر `docs/POSTMAN.md` للخطوات الكاملة.

## النشر على Railway

- خدمة الواجهة: الجذر الحالي بـ Dockerfile (بناء ويب وتقديم ثابت).
- خدمة الـ API: خدمة جديدة من نفس المستودع بمسار جذر `server` وملف `server/Dockerfile`، مع متغيرات `API_KEY` (قوي) و`PORT` (يضبطه Railway تلقائيًا) و`DATABASE_PATH=/data/erp.db` على Volume دائم إن أردت بقاء البيانات.
- الدليل الكامل خطوة بخطوة والحدود المعروفة: `docs/DEPLOYMENT.md`.
