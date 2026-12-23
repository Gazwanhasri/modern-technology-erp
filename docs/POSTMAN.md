# دليل Postman وواجهة API — التقنية الحديثة ERP

## ما تم بناؤه

خادم API حقيقي مستقل في `server/` (Dart + Shelf + SQLite عبر Drift) يقدّم نفس بيانات المرحلة 3 عبر HTTP، مع مصادقة وتحقق واستجابات خطأ موحّدة. مجموعة Postman وبيئتان جاهزتان للاستيراد والتشغيل مباشرة.

## الملفات

| الملف | الوصف |
|---|---|
| `docs/postman/modern-tech-erp.postman_collection.json` | المجموعة الكاملة: الصحة، العملاء، الموردون، الأصناف، الأخطاء والمصادقة |
| `docs/postman/local.postman_environment.json` | بيئة محلية: `baseUrl=http://localhost:8080` |
| `docs/postman/production.postman_environment.json` | قالب إنتاج: ضع رابط Railway ومفتاح الإنتاج |

## الاستيراد والتشغيل (5 دقائق)

1. شغّل الخادم محليًا:
   `cd server && dart pub get && PORT=8080 API_KEY=dev-key-change-me dart run bin/server.dart`
   (عند تغيير الجداول شغّل أولًا: `dart run build_runner build`)
2. في Postman: **Import** ثم اختر ملف المجموعة وملف البيئة المحلية.
3. اختر البيئة «التقنية الحديثة — محلي» من أعلى اليسار.
4. شغّل طلبات مجلد «العملاء» بالترتيب: إنشاء ← قائمة ← بحث ← واحد ← تعديل ← أرشفة ← استرجاع. المعرّفات تُحفظ تلقائيًا في `customerId` وغيره بفضل سكربتات الاختبار المرفقة بكل طلب.
5. تحقق أن كل طلب أخضر (Tests ناجحة) في تبويب Test Results.

## المصادقة

كل مسارات `/api/v1/*` تتطلب مفتاحًا. أرسله بأي طريقة:

- `Authorization: Bearer <API_KEY>`
- `X-Api-Key: <API_KEY>`

المفتاح يُقارن بتجزئة SHA-256 بمقارنة ثابتة التوقيت. في الإنتاج اضبط `API_KEY` قويًا في Railway ولا تشاركه.

## المسارات

| المسار | الطريقة | الوصف |
|---|---|---|
| `/health` | GET | فحص الصحة (بلا مصادقة) |
| `/api/v1/customers` | GET | قائمة (`?q=` بحث، `?archived=true` للأرشيف) |
| `/api/v1/customers` | POST | إنشاء (201) |
| `/api/v1/customers/{id}` | GET / PUT / DELETE | قراءة / تعديل / أرشفة (204) |
| `/api/v1/customers/{id}/restore` | POST | استرجاع من الأرشيف |
| `/api/v1/suppliers...` | نفس النمط | الموردون |
| `/api/v1/products...` | نفس النمط | الأصناف |

## قواعد البيانات

- المبالغ أعداد صحيحة بأصغر وحدة للعملة: `openingBalanceMinor: 15000` تعني 150.00، و`salePriceMinor: 85000` تعني 850.00.
- الكميات بالألف: `stockMilli: 12000` تعني 12 حبة.
- الحذف أرشفة فقط (`archivedAt`)، والاسترجاع عبر `/restore`.

## استجابات الخطأ الموحّدة

```json
{
  "error": {
    "code": "validation_error",
    "message": "بيانات غير صالحة",
    "fields": { "name": "الاسم مطلوب" }
  }
}
```

الأكواد: `401 unauthorized`، `400 validation_error`، `404 not_found`، `500 internal_error`.

## النشر على Railway

1. في مشروع Railway نفسه أنشئ خدمة جديدة من مستودع `modern-technology-erp`.
2. اضبط **Root Directory = `server`** (أو Dockerfile Path = `server/Dockerfile`).
3. المتغيرات: `API_KEY` = مفتاح قوي من اختيارك، و`PORT` يضبطه Railway تلقائيًا. اختياري: `DATABASE_PATH=/data/erp.db` مع Volume على `/data` لبقاء البيانات بين عمليات النشر.
4. بعد النشر انسخ رابط الخدمة إلى بيئة Postman «إنتاج» في `baseUrl` وضع نفس المفتاح في `apiKey` ثم شغّل المجموعة.

## الاختبارات

- الخادم: `cd server && dart test` (7 اختبارات تكامل: صحة، مصادقة، دورة عميل كاملة، تحقق، 404، موردون/أصناف، سعر سالب).
- التطبيق: `flutter analyze` نظيف وبناء الويب ناجح. اختبارات الواجهة (`flutter test`) تتعطل في بيئة التطوير الحالية بانهيار محرك الاختبار نفسه حتى على مشروع جديد، وليس بسبب الكود — شغّلها على جهازك (`flutter test`) للتأكد.

## ملاحظات إنتاجية لاحقة

- أضف Volume دائمًا لملف SQLite في الإنتاج أو انقل إلى PostgreSQL عند نمو البيانات.
- المرحلة 8 في `docs/ARCHITECTURE.md` (المزامنة والنسخ والأمان) ستربط تطبيق Flutter بهذا الـ API فعليًا بدل التخزين المحلي فقط.
