# دليل Postman وواجهة API — التقنية الحديثة ERP

## ما تم بناؤه

خادم API حقيقي مستقل في `server/` (Dart + Shelf + SQLite عبر Drift) يقدّم بيانات المراحل 3 و4 و5 عبر HTTP، مع مصادقة وتحقق واستجابات خطأ موحّدة. مجموعة Postman وبيئتان جاهزتان للاستيراد والتشغيل مباشرة. يشمل ذلك الفواتير: إنشاء فاتورة بيع/شراء مع بنودها وتحديث المخزون ذريًا، تسجيل الدفعات، والإلغاء مع عكس حركات المخزون والقيود المحاسبية، إضافة إلى المحاسبة المزدوجة والصندوق وميزان المراجعة وكشوف الحساب.

## الملفات

| الملف | الوصف |
|---|---|
| `docs/postman/modern-tech-erp.postman_collection.json` | المجموعة الكاملة: الصحة، العملاء، الموردون، الأصناف، الفواتير، المحاسبة والصندوق، المشاريع والصيانة، المراسلات WhatsApp، النسخ والمزامنة، التقارير، الأخطاء والمصادقة |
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
6. مجلد «الفواتير»: أنشئ صنفًا وعميلًا أولًا، ثم شغّل «إنشاء فاتورة بيع» (يُحفظ `invoiceId` تلقائيًا) ← «تفاصيل فاتورة» ← «تسجيل دفعة» ← «قائمة الفواتير» ← «إلغاء فاتورة» للتحقق من عكس المخزون.
7. مجلد «المحاسبة والصندوق»: «قائمة الحسابات» (9 حسابات نظامية) ← «تسجيل حركة صندوق واردة» ← «قائمة الصندوق والملخص» ← «القيود المحاسبية» ← «ميزان المراجعة» (المجموع صفر) ← «كشف حساب عميل».
8. مجلد «المشاريع والصيانة»: «إنشاء مشروع» ← «إضافة بند تقدم» ← «إتمام بند» ← «مصروف مباشر» ← «ربط فاتورة بالمشروع» ← «تفاصيل مشروع والملخص المالي»، ثم «استلام طلب صيانة» ← «إضافة قطعة» ← «تشخيص وعمالة» ← «تفاصيل صيانة» ← «تغيير حالة».
9. مجلد «المراسلات WhatsApp»: «إنشاء قالب رسالة» ← «تعديل قالب» ← «تسجيل رسالة مرسلة» (يتحقق من تنقية الرقم) ← «قائمة السجل» ← «سجل رقم معين» ← «رقم غير صالح يرفض 400» ← «أرشفة قالب».
10. مجلد «النسخ والمزامنة»: «فحص المفتاح» ← «حالة المزامنة» ← «تصدير نسخة احتياطية» ← «استيراد نسخة احتياطية» ← «نسخة بصيغة خاطئة ترفض 400». يدعم التطبيق الآن استعادة النسخة المصدّرة يدويًا من الإعدادات بعد تأكيد المستخدم.
11. مجلد «التقارير»: «الملخص المالي» (`?range=thisMonth`) ← «المبيعات الشهرية» (`?months=6`) ← «كبار العملاء» ← «كبار الموردين» ← «المخزون المنخفض». الفواتير الملغاة مستبعدة من كل الأرقام.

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
| `/api/v1/invoices` | GET | قائمة الفواتير (`?kind=sale\|purchase`، `?q=` بحث بالرقم أو اسم الطرف) |
| `/api/v1/invoices` | POST | إنشاء فاتورة مع بنودها وتحديث المخزون (201) |
| `/api/v1/invoices/{id}` | GET | تفاصيل الفاتورة مع البنود |
| `/api/v1/invoices/{id}/payments` | POST | تسجيل دفعة: `{ "amountMinor": 50000 }` |
| `/api/v1/invoices/{id}/cancel` | POST | إلغاء الفاتورة وعكس حركات المخزون والقيود والصندوق |
| `/api/v1/accounts` | GET | شجرة الحسابات النظامية التسعة |
| `/api/v1/journal-entries` | GET | القيود المحاسبية مع بنودها (تُنشأ تلقائيًا من الفواتير والدفعات والأرصدة الافتتاحية) |
| `/api/v1/cash` | GET | الحركات النقدية مع الملخص (`balanceMinor`/`totalInMinor`/`totalOutMinor`) |
| `/api/v1/cash` | POST | حركة صندوق يدوية: `{ "direction": "in", "amountMinor": 15000, "category": "...", "description": "..." }` |
| `/api/v1/trial-balance` | GET | ميزان المراجعة: رصيد كل حساب (المجموع صفر دائمًا) |
| `/api/v1/statements/{sale\|purchase}/{partyId}` | GET | كشف حساب طرف مع الرصيد الافتتاحي والختامي |
| `/api/v1/projects` | GET / POST | قائمة المشاريع (`?q=`، `?archived=true`) / إنشاء |
| `/api/v1/projects/{id}` | GET / PUT / DELETE | تفاصيل مع الملخص المالي / تعديل / أرشفة |
| `/api/v1/projects/{id}/status` | POST | تغيير الحالة: `{ "status": "active" }` |
| `/api/v1/projects/{id}/tasks` | GET / POST | بنود التقدم وإضافتها |
| `/api/v1/projects/{id}/tasks/{taskId}` | POST | إتمام بند: `{ "isDone": true }` |
| `/api/v1/projects/{id}/expenses` | GET / POST | المصروفات المباشرة |
| `/api/v1/projects/{id}/invoices` | POST | ربط فاتورة: `{ "invoiceId": "..." }` |
| `/api/v1/maintenance` | GET / POST | طلبات الصيانة (`?q=`، `?archived=true`) / استلام جهاز |
| `/api/v1/maintenance/{id}` | GET / DELETE | تفاصيل مع الملخص / أرشفة |
| `/api/v1/maintenance/{id}/status` | POST | تغيير الحالة (received…delivered) |
| `/api/v1/maintenance/{id}/diagnosis` | POST | التشخيص والعمالة |
| `/api/v1/maintenance/{id}/parts` | GET / POST | القطع المستخدمة |
| `/api/v1/maintenance/{id}/invoice` | POST | ربط فاتورة بيع: `{ "invoiceId": "..." }` |
| `/api/v1/message-templates` | GET / POST | قوالب الرسائل (`?archived=true`) / إنشاء |
| `/api/v1/message-templates/{id}` | PUT / DELETE | تعديل / أرشفة |
| `/api/v1/messages` | GET / POST | سجل الرسائل (`?phone=` للتصفية) / تسجيل رسالة مع تنقية الرقم |
| `/api/v1/auth/check` | GET | التحقق من صحة مفتاح API |
| `/api/v1/sync/status` | GET | إصدار المخطط، revision الخادم، وعدد صفوف كل جدول |
| `/api/v1/backup/export` | GET | تصدير نسخة JSON كاملة بصيغة `modern-tech-erp-backup` وإرجاع `serverRevision` بجانب `data` |
| `/api/v1/backup/import` | POST | استيراد نسخة كاملة مع `baseRevision` إلزامي؛ يرفض النسخة القديمة بـ `409 sync_conflict` (حد الجسم 10MB) |
| `/api/v1/reports/summary` | GET | ملخص مالي (`?range=today\|thisWeek\|thisMonth\|lastMonth\|thisYear\|all`) |
| `/api/v1/reports/monthly` | GET | مبيعات ومشتريات شهرية (`?months=` افتراضي 6) |
| `/api/v1/reports/top-parties` | GET | كبار الأطراف (`?kind=sale\|purchase&range=&limit=`) |
| `/api/v1/reports/low-stock` | GET | مخزون منخفض (`?thresholdMilli=` افتراضي 1000) |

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

الأكواد: `401 unauthorized`، `400 validation_error`، `404 not_found`،
`409 sync_conflict` (تغير revision منذ baseline)، `428 sync_revision_required`
(`baseRevision` مفقود)، `500 internal_error`.

## النشر على Railway

1. في مشروع Railway نفسه أنشئ خدمة جديدة من مستودع `modern-technology-erp`.
2. اضبط **Root Directory = `server`** (أو Dockerfile Path = `server/Dockerfile`).
3. المتغيرات: `API_KEY` = مفتاح قوي من اختيارك، و`PORT` يضبطه Railway تلقائيًا. اختياري: `DATABASE_PATH=/data/erp.db` مع Volume على `/data` لبقاء البيانات بين عمليات النشر.
4. بعد النشر انسخ رابط الخدمة إلى بيئة Postman «إنتاج» في `baseUrl` وضع نفس المفتاح في `apiKey` ثم شغّل المجموعة.

## الاختبارات

- الخادم: `cd server && dart analyze && dart test` (17 اختبار تكامل؛ تشمل فحص revision ورفض النسخة القديمة والتأكد من بقاء تعديل الخادم الأحدث).
- التطبيق: `flutter analyze lib test` نظيف. في Sandbox الحالي تعطل `flutter test` أثناء تحميل ملفات الاختبار بخطأ `Shell subprocess crashed with segmentation fault`، لذلك لا تُحسب هذه النتيجة نجاحًا؛ يلزم نجاح CI بعد آخر تغيير.

## ملاحظات إنتاجية لاحقة

- أضف Volume دائمًا لملف SQLite في الإنتاج أو انقل إلى PostgreSQL عند نمو البيانات.
- تطبيق Flutter يرفع نسخة كاملة يدويًا أو تلقائيًا عند الفتح، ولا يبدأ الرفع إلى خادم غير فارغ بلا baseline. بعد الاستعادة اليدوية، يُحفظ revision فقط عقب تأكيد الدمج المحلي. تعارض revision يوقف الرفع ويظهر للمستخدم؛ لا توجد مزامنة تفاضلية أو دمج تلقائي للتعديلات المتعارضة. الاستعادة تستبدل حقول السجلات المتطابقة بقيم الخادم؛ احتفظ بنسخة محلية قبلها.
- النشر الكامل موثق في `docs/DEPLOYMENT.md`.
