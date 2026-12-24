# بنية التقنية الحديثة ERP

## الحالة والهيكل الفعلي

اكتملت المراحل 1–9 من التطبيق والخادم، ونجحت فحوص `ERP CI` السبعة على الفرع `main` (`2882b7b`).

### تطبيق Flutter (`lib/`)

```text
lib/
  main.dart                 نقطة الدخول وتشغيل التطبيق
  app/                      التطبيق، السمة، والتنقل
  core/                     money.dart، invoice_calc.dart، validators.dart
  shared/                   مكونات الواجهة المشتركة
  data/                     طبقة البيانات والمستودعات والخدمات (21 ملفاً)
    - قواعد Drift/SQLite للويب وسطح المكتب والهاتف
    - المستودعات: accounting، invoices، messaging، operations، parties، products، reports
    - خدمات النسخ الاحتياطي والتشفير (Argon2id + AES-256-GCM) وتحليل التقارير
  features/                 الميزات (12 مجلداً):
                            dashboard، customers، suppliers، products،
                            invoices، accounting، projects، maintenance،
                            reports، whatsapp، settings، placeholder
  printing/                 توليد PDF والطباعة
  sync/                     المزامنة مع الخادم
  whatsapp/                 القوالب وسجل المراسلات
```

### الخادم (`server/`)

```text
server/
  lib/
    api.dart                  نقاط نهاية Dart/Shelf API
    database.dart             إدارة قاعدة SQLite
    tables.dart               تعريف الجداول
    report_analysis_client.dart  عميل تحليل التقارير
  bin/                        نقطة تشغيل الخادم
  gemini/                     عامل Python لتحليل التقارير
  Dockerfile                  إعداد حاوية النشر
  railway.json                إعداد النشر على Railway
  .env.example                نموذج متغيرات البيئة
```

### الاختبارات (`test/`)

- `test/` يحتوي على 11 ملف اختبار تغطي وحدات التطبيق والبيانات والمنطق المحاسبي.

### البناء والتوقيع (Android)

- يقرأ `android/app/build.gradle.kts` ملف `android/key.properties` عند وجوده لتوقيع إصدارات الإنتاج، ويرجع إلى توقيع `debug` عند غيابه (`PR #11`).

## قرارات ثابتة من البداية

- المبالغ أعداد صحيحة بأصغر وحدة للعملة، لا `double`.
- كل سجل مفتاحه `UUID`، ولا حذف فعلي للسجلات المالية (أرشفة أو قيد عكسي).
- أسعار بنود الفاتورة تُنسخ داخل الفاتورة ولا تُقرأ من دليل الأصناف.
- كل فاتورة معتمدة تولّد قيداً محاسبياً من المرحلة 4.
- الواجهة لا تتعامل مع قاعدة البيانات مباشرة، بل عبر المستودعات.

## المراحل

1 البيئة والمشروع · 2 الهوية ولوحة التحكم · 3 البيانات والعملاء والموردون والأصناف · 4 الفواتير والطباعة · 5 الصندوق والمحاسبة · 6 المشاريع والصيانة · 7 WhatsApp · 8 المزامنة والنسخ والأمان · 9 التقارير والإنتاج

جميع المراحل (1–9) مكتملة وموثّقة مع نجاح فحوص `ERP CI` السبعة على `main` (`2882b7b`).
