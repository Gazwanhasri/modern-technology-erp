import 'dart:convert';

import 'package:modern_tech_erp_api/api.dart';
import 'package:modern_tech_erp_api/database.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late ApiDatabase db;
  late Handler handler;

  setUp(() {
    db = ApiDatabase.inMemory();
    handler = buildApiHandler(
      ApiContext(db: db, apiKeyHash: hashToken('test-key')),
    );
  });

  tearDown(() async => db.close());

  Future<Response> call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key = 'test-key',
    Map<String, String>? headers,
  }) async {
    final requestHeaders = <String, String>{
      'authorization': ?key == null ? null : 'Bearer $key',
      ...?headers,
    };
    final request = Request(
      method,
      Uri.parse('http://localhost$path'),
      headers: requestHeaders,
      body: body == null ? null : jsonEncode(body),
    );
    return handler(request);
  }

  Future<Map<String, dynamic>> jsonBody(Response r) async =>
      jsonDecode(await r.readAsString()) as Map<String, dynamic>;

  Map<String, dynamic> reportBody({bool includePersonalData = false}) {
    final metrics = <String, dynamic>{
      'salesTotalMinor': 120000,
      'salesPaidMinor': 90000,
      'purchasesTotalMinor': 50000,
      'purchasesPaidMinor': 30000,
      'salesCount': 3,
      'purchasesCount': 2,
      'openInvoicesCount': 2,
      'overdueCount': 1,
      'monthly': [
        {
          'year': DateTime.now().year,
          'month': DateTime.now().month,
          'salesMinor': 120000,
          'purchasesMinor': 50000,
        },
      ],
      'lowStockCount': 1,
      'activeProjects': 2,
      'openMaintenance': 1,
    };
    if (includePersonalData) metrics['customerNames'] = ['اسم سري'];
    return {'range': 'thisMonth', 'metrics': metrics};
  }

  test('health بلا مصادقة', () async {
    final r = await call('GET', '/health', key: null);
    expect(r.statusCode, 200);
    final b = await jsonBody(r);
    expect(b['status'], 'ok');
  });

  test('بدون مفتاح يرفض 401', () async {
    final r = await call('GET', '/api/v1/customers', key: null);
    expect(r.statusCode, 401);
    final b = await jsonBody(r);
    expect(b['error']['code'], 'unauthorized');
  });

  test('إنشاء عميل وقراءته وتعديله وأرشفته واسترجاعه', () async {
    final created = await call(
      'POST',
      '/api/v1/customers',
      body: {
        'name': 'شركة الأفق',
        'phone': '+966500000000',
        'openingBalanceMinor': 15000,
      },
    );
    expect(created.statusCode, 201);
    final createdBody = await jsonBody(created);
    final id = createdBody['data']['id'] as String;
    expect(createdBody['data']['name'], 'شركة الأفق');
    expect(createdBody['data']['openingBalanceMinor'], 15000);

    final fetched = await call('GET', '/api/v1/customers/$id');
    expect(fetched.statusCode, 200);

    final updated = await call(
      'PUT',
      '/api/v1/customers/$id',
      body: {'name': 'شركة الأفق المحدودة'},
    );
    expect(updated.statusCode, 200);
    expect((await jsonBody(updated))['data']['name'], 'شركة الأفق المحدودة');

    final list = await call('GET', '/api/v1/customers?q=أفق');
    expect(list.statusCode, 200);
    expect((await jsonBody(list))['data'], hasLength(1));

    final deleted = await call('DELETE', '/api/v1/customers/$id');
    expect(deleted.statusCode, 204);

    final archivedList = await call('GET', '/api/v1/customers?archived=true');
    expect((await jsonBody(archivedList))['data'], hasLength(1));

    final restored = await call('POST', '/api/v1/customers/$id/restore');
    expect(restored.statusCode, 200);
    expect((await jsonBody(restored))['data']['archivedAt'], isNull);
  });

  test('تحقق: اسم فارغ يرفض 400 مع تفاصيل الحقول', () async {
    final r = await call('POST', '/api/v1/customers', body: {'name': ''});
    expect(r.statusCode, 400);
    final b = await jsonBody(r);
    expect(b['error']['code'], 'validation_error');
    expect(b['error']['fields']['name'], isNotNull);
  });

  test('غير موجود يرفض 404', () async {
    final r = await call('GET', '/api/v1/customers/غير-موجود');
    expect(r.statusCode, 404);
  });

  test('موردون وأصناف: دورة كاملة', () async {
    final supplier = await call(
      'POST',
      '/api/v1/suppliers',
      body: {'name': 'مورد الشمس', 'openingBalanceMinor': 5000},
    );
    expect(supplier.statusCode, 201);

    final product = await call(
      'POST',
      '/api/v1/products',
      body: {
        'name': 'لوح شمسي 550W',
        'sku': 'PV-550',
        'unit': 'حبة',
        'salePriceMinor': 85000,
        'costPriceMinor': 70000,
        'stockMilli': 12000,
      },
    );
    expect(product.statusCode, 201);
    final pb = await jsonBody(product);
    expect(pb['data']['sku'], 'PV-550');
    expect(pb['data']['stockMilli'], 12000);
  });

  test('فاتورة بيع مع مخزون ودفعة وإلغاء', () async {
    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل الفاتورة'},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;
    final prod = await call(
      'POST',
      '/api/v1/products',
      body: {'name': 'لوح شمسي', 'stockMilli': 10000, 'salePriceMinor': 85000},
    );
    final prodId = (await jsonBody(prod))['data']['id'] as String;
    final inv = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'sale',
        'partyId': custId,
        'partyName': 'عميل الفاتورة',
        'items': [
          {
            'name': 'لوح شمسي',
            'productId': prodId,
            'quantityMilli': 3000,
            'unitPriceMinor': 85000,
          },
        ],
        'paidMinor': 100000,
      },
    );
    expect(inv.statusCode, 201);
    final invBody = await jsonBody(inv);
    expect(invBody['data']['totalMinor'], 255000);
    expect(invBody['data']['status'], 'partial');
    expect(invBody['data']['number'], startsWith('INV-'));
    final invId = invBody['data']['id'] as String;
    final prodAfter = await call('GET', '/api/v1/products/$prodId');
    expect((await jsonBody(prodAfter))['data']['stockMilli'], 7000);
    final pay = await call(
      'POST',
      '/api/v1/invoices/$invId/payments',
      body: {'amountMinor': 155000},
    );
    expect((await jsonBody(pay))['data']['status'], 'paid');
    final cancel = await call('POST', '/api/v1/invoices/$invId/cancel');
    expect((await jsonBody(cancel))['data']['status'], 'cancelled');
    final prodRestored = await call('GET', '/api/v1/products/$prodId');
    expect((await jsonBody(prodRestored))['data']['stockMilli'], 10000);
  });

  test('منتج بسعر سالب يرفض 400', () async {
    final r = await call(
      'POST',
      '/api/v1/products',
      body: {'name': 'x', 'salePriceMinor': -5},
    );
    expect(r.statusCode, 400);
  });

  test('محاسبة: فاتورة بيع تولّد قيدًا متوازنًا وصندوقًا وميزان مراجعة', () async {
    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل المحاسبة', 'openingBalanceMinor': 7000},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;
    final inv = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'sale',
        'partyId': custId,
        'partyName': 'عميل المحاسبة',
        'items': [
          {'name': 'خدمة', 'quantityMilli': 2000, 'unitPriceMinor': 10000},
        ],
        'taxMinor': 3000,
        'paidMinor': 5000,
      },
    );
    expect(inv.statusCode, 201);
    final invId = (await jsonBody(inv))['data']['id'] as String;

    // القيود: قيد الفاتورة متوازن
    final entriesRes = await call('GET', '/api/v1/journal-entries');
    expect(entriesRes.statusCode, 200);
    final entries = (await jsonBody(entriesRes))['data'] as List;
    final saleEntry = entries.firstWhere((e) => e['invoiceId'] == invId);
    final lines = saleEntry['lines'] as List;
    final debits = lines.fold<int>(0, (s, l) => s + (l['debitMinor'] as int));
    final credits = lines.fold<int>(0, (s, l) => s + (l['creditMinor'] as int));
    expect(debits, 23000);
    expect(credits, 23000);

    // الصندوق: دفعة أولى 5000 واردة
    final cashRes = await call('GET', '/api/v1/cash');
    final cashBody = await jsonBody(cashRes);
    expect(cashBody['summary']['balanceMinor'], 5000);
    expect(cashBody['summary']['totalInMinor'], 5000);

    // دفعة لاحقة 4000
    final pay = await call(
      'POST',
      '/api/v1/invoices/$invId/payments',
      body: {'amountMinor': 4000},
    );
    expect(pay.statusCode, 200);
    final cash2 = await jsonBody(await call('GET', '/api/v1/cash'));
    expect(cash2['summary']['balanceMinor'], 9000);

    // ميزان المراجعة متوازن
    final trial = await jsonBody(await call('GET', '/api/v1/trial-balance'));
    final trialRows = trial['data'] as List;
    expect(trialRows.fold<int>(0, (s, r) => s + (r['balanceMinor'] as int)), 0);
    final byCode = {for (final r in trialRows) r['code']: r['balanceMinor']};
    expect(byCode['1001'], 9000); // الصندوق
    // ذمم العملاء: افتتاحي 7000 + متبقي فاتورة 18000 − دفعة لاحقة 4000 = 21000
    expect(byCode['1101'], 21000);
    expect(byCode['4001'], -20000); // الإيرادات
    expect(byCode['2201'], -3000); // الضريبة
    expect(byCode['3001'], -7000); // رأس المال مقابل الافتتاحي

    // كشف حساب العميل: افتتاحي 7000 + فاتورة 18000 − دفعة 4000 = 21000
    final stmtRes = await call('GET', '/api/v1/statements/sale/$custId');
    expect(stmtRes.statusCode, 200);
    final stmt = (await jsonBody(stmtRes))['data'];
    expect(stmt['openingBalanceMinor'], 7000);
    expect(stmt['closingBalanceMinor'], 21000);
    expect((stmt['lines'] as List), hasLength(2));

    // إلغاء الفاتورة يعكس القيود والصندوق
    final cancel = await call('POST', '/api/v1/invoices/$invId/cancel');
    expect(cancel.statusCode, 200);
    final trial2 = await jsonBody(await call('GET', '/api/v1/trial-balance'));
    final byCode2 = {
      for (final r in trial2['data'] as List) r['code']: r['balanceMinor'],
    };
    expect(byCode2['1001'], 0);
    // يبقى الافتتاحي 7000 فقط (قيود الفاتورة عُكست، الافتتاحي قيد مستقل)
    expect(byCode2['1101'], 7000);
    expect(byCode2['3001'], -7000);
    expect(byCode2['4001'], 0);
    // كشف الحساب بعد الإلغاء: الافتتاحي + فاتورة + دفعة + عكساهما = 7000
    final stmt2 = (await jsonBody(
      await call('GET', '/api/v1/statements/sale/$custId'),
    ))['data'];
    expect(stmt2['closingBalanceMinor'], 7000);
  });

  test('صندوق يدوي: وارد وصادر وتحقق من البيانات', () async {
    final bad = await call(
      'POST',
      '/api/v1/cash',
      body: {'direction': 'sideways', 'amountMinor': -1},
    );
    expect(bad.statusCode, 400);

    final inn = await call(
      'POST',
      '/api/v1/cash',
      body: {
        'direction': 'in',
        'amountMinor': 9000,
        'category': 'إيراد خدمات',
        'description': 'خدمة نقدية',
      },
    );
    expect(inn.statusCode, 201);
    final out = await call(
      'POST',
      '/api/v1/cash',
      body: {
        'direction': 'out',
        'amountMinor': 2500,
        'category': 'إيجار',
        'description': 'إيجار الشهر',
      },
    );
    expect(out.statusCode, 201);
    final cash = await jsonBody(await call('GET', '/api/v1/cash'));
    expect(cash['summary']['balanceMinor'], 6500);
    expect(cash['summary']['count'], 2);
  });

  test('كشف مورد وتجاوز دفع وتعديل رصيد افتتاحي', () async {
    final sup = await call(
      'POST',
      '/api/v1/suppliers',
      body: {'name': 'مورد الكشف', 'openingBalanceMinor': 5000},
    );
    final supId = (await jsonBody(sup))['data']['id'] as String;

    final inv = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'purchase',
        'partyId': supId,
        'partyName': 'مورد الكشف',
        'items': [
          {'name': 'بضاعة', 'quantityMilli': 1000, 'unitPriceMinor': 20000},
        ],
        'paidMinor': 8000,
      },
    );
    expect(inv.statusCode, 201);
    final invId = (await jsonBody(inv))['data']['id'] as String;

    // كشف المورد: افتتاحي 5000 + فاتورة 12000 (المتبقي) = 17000 مستحق له
    final stmt = (await jsonBody(
      await call('GET', '/api/v1/statements/purchase/$supId'),
    ))['data'];
    expect(stmt['closingBalanceMinor'], 17000);
    expect((stmt['lines'] as List), hasLength(1));

    // تجاوز المتبقي مرفوض 400
    final over = await call(
      'POST',
      '/api/v1/invoices/$invId/payments',
      body: {'amountMinor': 12001},
    );
    expect(over.statusCode, 400);

    // دفعة أولى تتجاوز إجمالي الفاتورة مرفوضة 400
    final overInit = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'purchase',
        'partyId': supId,
        'partyName': 'مورد الكشف',
        'items': [
          {'name': 'بضاعة', 'quantityMilli': 1000, 'unitPriceMinor': 1000},
        ],
        'paidMinor': 99999,
      },
    );
    expect(overInit.statusCode, 400);

    // تعديل الافتتاحي 5000 ← 9000 يضيف قيد فرق 4000 فقط
    final upd = await call(
      'PUT',
      '/api/v1/suppliers/$supId',
      body: {'name': 'مورد الكشف', 'openingBalanceMinor': 9000},
    );
    expect(upd.statusCode, 200);
    final stmt2 = (await jsonBody(
      await call('GET', '/api/v1/statements/purchase/$supId'),
    ))['data'];
    expect(stmt2['openingBalanceMinor'], 9000);
    expect(stmt2['closingBalanceMinor'], 21000);

    // إلغاء فاتورة الشراء يعكس قيدها في الكشف
    final cancel = await call('POST', '/api/v1/invoices/$invId/cancel');
    expect(cancel.statusCode, 200);
    final stmt3 = (await jsonBody(
      await call('GET', '/api/v1/statements/purchase/$supId'),
    ))['data'];
    expect(stmt3['closingBalanceMinor'], 9000);
  });

  test('مشاريع وصيانة: دورة كاملة مع فواتير مرتبطة', () async {
    // مشروع
    final proj = await call(
      'POST',
      '/api/v1/projects',
      body: {
        'name': 'منظومة شمسية',
        'budgetMinor': 100000,
        'customerName': 'عميل المشروع',
      },
    );
    expect(proj.statusCode, 201);
    final projId = (await jsonBody(proj))['data']['id'] as String;

    final task = await call(
      'POST',
      '/api/v1/projects/$projId/tasks',
      body: {'title': 'المعاينة'},
    );
    expect(task.statusCode, 201);
    final taskId = (await jsonBody(task))['data']['id'] as String;
    final done = await call(
      'POST',
      '/api/v1/projects/$projId/tasks/$taskId',
      body: {'isDone': true},
    );
    expect(done.statusCode, 200);

    final exp = await call(
      'POST',
      '/api/v1/projects/$projId/expenses',
      body: {'title': 'نقل', 'amountMinor': 7000},
    );
    expect(exp.statusCode, 201);

    // عميل وفاتورة شراء مرتبطة
    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل الربط'},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;
    final inv = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'purchase',
        'partyId': custId,
        'partyName': 'عميل الربط',
        'items': [
          {'name': 'لوح', 'quantityMilli': 1000, 'unitPriceMinor': 30000},
        ],
      },
    );
    final invId = (await jsonBody(inv))['data']['id'] as String;
    final link = await call(
      'POST',
      '/api/v1/projects/$projId/invoices',
      body: {'invoiceId': invId},
    );
    expect(link.statusCode, 201);

    final detail = await jsonBody(
      await call('GET', '/api/v1/projects/$projId'),
    );
    final summary = detail['summary'] as Map<String, dynamic>;
    expect(summary['tasksDone'], 1);
    expect(summary['progressPercent'], 100);
    expect(summary['purchaseInvoicesMinor'], 30000);
    expect(summary['directExpensesMinor'], 7000);
    expect(summary['totalCostMinor'], 37000);

    // حالة غير صالحة مرفوضة
    final badStatus = await call(
      'POST',
      '/api/v1/projects/$projId/status',
      body: {'status': 'flying'},
    );
    expect(badStatus.statusCode, 400);

    // صيانة
    final order = await call(
      'POST',
      '/api/v1/maintenance',
      body: {
        'device': 'عاكس شمسي',
        'customerName': 'عميل الربط',
        'estimatedCostMinor': 15000,
      },
    );
    expect(order.statusCode, 201);
    final orderBody = (await jsonBody(order))['data'];
    expect(orderBody['number'], startsWith('MNT-'));
    final orderId = orderBody['id'] as String;

    final part = await call(
      'POST',
      '/api/v1/maintenance/$orderId/parts',
      body: {
        'name': 'مروحة تبريد',
        'quantityMilli': 1000,
        'unitPriceMinor': 8000,
      },
    );
    expect(part.statusCode, 201);
    expect((await jsonBody(part))['data']['lineTotalMinor'], 8000);

    // خصم المخزون عند تسجيل قطعة مرتبطة بصنف، ومنع تجاوز المتاح
    final prod = await call(
      'POST',
      '/api/v1/products',
      body: {'name': 'مروحة مخزون', 'stockMilli': 3000, 'costPriceMinor': 8000},
    );
    final prodId = (await jsonBody(prod))['data']['id'] as String;
    final stockPart = await call(
      'POST',
      '/api/v1/maintenance/$orderId/parts',
      body: {
        'name': 'مروحة مخزون',
        'productId': prodId,
        'quantityMilli': 1000,
        'unitPriceMinor': 8000,
      },
    );
    expect(stockPart.statusCode, 201);
    final productsList =
        (await jsonBody(await call('GET', '/api/v1/products')))['data'] as List;
    final stocked = productsList.firstWhere((p) => p['id'] == prodId);
    expect(stocked['stockMilli'], 2000);
    final over = await call(
      'POST',
      '/api/v1/maintenance/$orderId/parts',
      body: {
        'name': 'مروحة مخزون',
        'productId': prodId,
        'quantityMilli': 9000,
        'unitPriceMinor': 8000,
      },
    );
    expect(over.statusCode, 400);

    final diag = await call(
      'POST',
      '/api/v1/maintenance/$orderId/diagnosis',
      body: {'diagnosis': 'تلف المروحة', 'laborCostMinor': 5000},
    );
    expect(diag.statusCode, 200);

    final mDetail = await jsonBody(
      await call('GET', '/api/v1/maintenance/$orderId'),
    );
    expect(mDetail['summary']['partsMinor'], 16000);
    expect(mDetail['summary']['totalMinor'], 21000);

    final st = await call(
      'POST',
      '/api/v1/maintenance/$orderId/status',
      body: {'status': 'delivered'},
    );
    expect(st.statusCode, 200);
    // مُسلَّم لا يتغير
    final badMove = await call(
      'POST',
      '/api/v1/maintenance/$orderId/status',
      body: {'status': 'inRepair'},
    );
    expect(badMove.statusCode, 400);

    // مشروع غير موجود 404
    final missing = await call('GET', '/api/v1/projects/غير-موجود');
    expect(missing.statusCode, 404);
  });

  test('مراسلات WhatsApp: قوالب وسجل رسائل مع تنقية الهاتف', () async {
    final tpl = await call(
      'POST',
      '/api/v1/message-templates',
      body: {'name': 'تذكير', 'body': 'مرحبًا {name}', 'category': 'تذكير'},
    );
    expect(tpl.statusCode, 201);
    final tplId = (await jsonBody(tpl))['data']['id'] as String;

    final bad = await call(
      'POST',
      '/api/v1/message-templates',
      body: {'name': 'ناقص'},
    );
    expect(bad.statusCode, 400);

    final upd = await call(
      'PUT',
      '/api/v1/message-templates/$tplId',
      body: {'name': 'تذكير دفع', 'body': 'مرحبًا {name} تذكير'},
    );
    expect(upd.statusCode, 200);
    expect((await jsonBody(upd))['data']['name'], 'تذكير دفع');

    final msg = await call(
      'POST',
      '/api/v1/messages',
      body: {
        'templateId': tplId,
        'recipientName': 'أحمد',
        'recipientPhone': '0771234567',
        'body': 'مرحبًا أحمد',
        'referenceType': 'invoice',
        'referenceId': 'inv-1',
      },
    );
    expect(msg.statusCode, 201);
    expect((await jsonBody(msg))['data']['recipientPhone'], '967771234567');

    final badPhone = await call(
      'POST',
      '/api/v1/messages',
      body: {'recipientPhone': '12', 'body': 'x'},
    );
    expect(badPhone.statusCode, 400);

    final list =
        (await jsonBody(
              await call('GET', '/api/v1/messages?phone=+967771234567'),
            ))['data']
            as List;
    expect(list, hasLength(1));

    final del = await call('DELETE', '/api/v1/message-templates/$tplId');
    expect(del.statusCode, 200);
    final afterDel =
        (await jsonBody(await call('GET', '/api/v1/message-templates')))['data']
            as List;
    expect(afterDel.where((t) => t['id'] == tplId), isEmpty);
  });

  test('نسخ احتياطي ومزامنة وأمان: فحص مفتاح وحالة وتصدير واستيراد', () async {
    final check = await call('GET', '/api/v1/auth/check');
    expect(check.statusCode, 200);
    expect((await jsonBody(check))['data']['authenticated'], isTrue);

    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل النسخ'},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;

    final status = await jsonBody(await call('GET', '/api/v1/sync/status'));
    expect(status['data']['schemaVersion'], 6);
    expect(status['data']['tables']['customers'], greaterThanOrEqualTo(1));
    expect(status['data']['totalRows'], greaterThanOrEqualTo(1));
    final baseRevision = status['data']['revision'] as int;

    final exported =
        (await jsonBody(await call('GET', '/api/v1/backup/export')))['data']
            as Map<String, dynamic>;
    expect(exported['format'], 'modern-tech-erp-backup');
    final exportedCustomers = exported['tables']['customers'] as List;
    expect(exportedCustomers.where((c) => c['id'] == custId), hasLength(1));

    // استيراد نفس النسخة يدمج دون تكرار
    final imported = await call(
      'POST',
      '/api/v1/backup/import',
      body: {...exported, 'baseRevision': baseRevision},
    );
    expect(imported.statusCode, 200);
    final importData = (await jsonBody(imported))['data'];
    expect(importData['imported'], greaterThanOrEqualTo(1));
    expect(importData['serverRevision'], baseRevision);
    final afterImport =
        (await jsonBody(await call('GET', '/api/v1/customers')))['data']
            as List;
    expect(afterImport.where((c) => c['id'] == custId), hasLength(1));

    final missingRevision = await call(
      'POST',
      '/api/v1/backup/import',
      body: exported,
    );
    expect(missingRevision.statusCode, 428);

    // نسخة بصيغة خاطئة تُرفض 400
    final badImport = await call(
      'POST',
      '/api/v1/backup/import',
      body: {'format': 'other', 'formatVersion': 1, 'tables': {}},
    );
    expect(badImport.statusCode, 400);
  });

  test('نسخة مبنية على revision قديم تُرفض دون استبدال تعديل أحدث', () async {
    final created = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل قبل التعديل'},
    );
    final customerId = (await jsonBody(created))['data']['id'] as String;
    final status = await jsonBody(await call('GET', '/api/v1/sync/status'));
    final staleRevision = status['data']['revision'] as int;
    final oldBackup =
        (await jsonBody(await call('GET', '/api/v1/backup/export')))['data']
            as Map<String, dynamic>;

    final updated = await call(
      'PUT',
      '/api/v1/customers/$customerId',
      body: {'name': 'قيمة أحدث على الخادم'},
    );
    expect(updated.statusCode, 200);
    final revisionAfterUpdate =
        (await jsonBody(
              await call('GET', '/api/v1/sync/status'),
            ))['data']['revision']
            as int;
    expect(revisionAfterUpdate, greaterThan(staleRevision));

    final rejected = await call(
      'POST',
      '/api/v1/backup/import',
      body: {...oldBackup, 'baseRevision': staleRevision},
    );
    expect(rejected.statusCode, 409);

    final current = (await jsonBody(
      await call('GET', '/api/v1/customers/$customerId'),
    ))['data'];
    expect(current['name'], 'قيمة أحدث على الخادم');
    final revisionAfterConflict =
        (await jsonBody(
              await call('GET', '/api/v1/sync/status'),
            ))['data']['revision']
            as int;
    expect(revisionAfterConflict, revisionAfterUpdate);
  });

  test(
    'استيرادان متزامنان من revision واحد: واحد ينجح والآخر تعارض 409',
    () async {
      final created = await call(
        'POST',
        '/api/v1/customers',
        body: {'name': 'عميل تزامن متزامن'},
      );
      final customerId = (await jsonBody(created))['data']['id'] as String;
      final exportResponse = await jsonBody(
        await call('GET', '/api/v1/backup/export'),
      );
      final backup = Map<String, dynamic>.from(exportResponse['data'] as Map);
      final baseRevision = exportResponse['serverRevision'] as int;

      Map<String, dynamic> variant(String name) {
        final payload = jsonDecode(jsonEncode(backup)) as Map<String, dynamic>;
        final tables = payload['tables'] as Map<String, dynamic>;
        final customers = (tables['customers'] as List).cast<Map>();
        final customer = customers.singleWhere(
          (row) => row['id'] == customerId,
        );
        customer['name'] = name;
        payload['baseRevision'] = baseRevision;
        return payload;
      }

      final results = await Future.wait([
        call('POST', '/api/v1/backup/import', body: variant('تعديل متزامن أ')),
        call('POST', '/api/v1/backup/import', body: variant('تعديل متزامن ب')),
      ]);
      expect(results.map((result) => result.statusCode).toList()..sort(), [
        200,
        409,
      ]);
      final revisionAfter =
          (await jsonBody(
                await call('GET', '/api/v1/sync/status'),
              ))['data']['revision']
              as int;
      expect(revisionAfter, baseRevision + 1);
    },
  );

  test('استيراد نسخة بعمود أو جدول مجهول يُرفض 400 دون كتابة', () async {
    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل الحماية'},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;
    final exported =
        (await jsonBody(await call('GET', '/api/v1/backup/export')))['data']
            as Map<String, dynamic>;

    // عمود خارج القائمة المسموحة (محاولة حقن عبر مفتاح)
    final evilColumn = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
    final rows = (evilColumn['tables'] as Map)['customers'] as List;
    (rows.single as Map)['name) VALUES (1); DROP TABLE customers; --'] = 'x';
    final rejectedColumn = await call(
      'POST',
      '/api/v1/backup/import',
      body: evilColumn,
    );
    expect(rejectedColumn.statusCode, 400);

    // جدول غير معروف
    final evilTable = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
    (evilTable['tables'] as Map)['users'] = <dynamic>[];
    final rejectedTable = await call(
      'POST',
      '/api/v1/backup/import',
      body: evilTable,
    );
    expect(rejectedTable.statusCode, 400);

    // معرف غير نصي
    final badId = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
    ((badId['tables'] as Map)['customers'] as List).single['id'] = 42;
    final rejectedId = await call('POST', '/api/v1/backup/import', body: badId);
    expect(rejectedId.statusCode, 400);

    // لم يتغير شيء: العميل الأصلي ما زال موجودًا والجدول سليم
    final after =
        (await jsonBody(await call('GET', '/api/v1/customers')))['data']
            as List;
    expect(after.where((c) => c['id'] == custId), hasLength(1));
  });

  test('تحليل Gemini غير المهيأ يعيد 503 ولا يستدعي مزودًا', () async {
    final response = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
    );
    expect(response.statusCode, 503);
    expect((await jsonBody(response))['error']['code'], 'ai_not_configured');
  });

  test('تحليل Gemini يقبل المؤشرات المجمعة فقط ويعيد ملاحظة منظّمة', () async {
    Map<String, dynamic>? received;
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        allowedOrigins: {'https://reports.example'},
        reportAnalyzer: (payload) async {
          received = payload;
          return {
            'summary': 'المبيعات أعلى من المشتريات في الفترة.',
            'insights': [
              {
                'title': 'مقارنة الفترة',
                'evidence': 'المبيعات 120000 والمشتريات 50000.',
                'recommendation': 'راجع انتظام المبيعات والسيولة.',
                'priority': 'medium',
              },
            ],
          };
        },
      ),
    );

    final personalData = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(includePersonalData: true),
      headers: {'origin': 'https://reports.example'},
    );
    expect(personalData.statusCode, 400);
    expect(received, isNull);

    final response = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
      headers: {'origin': 'https://reports.example'},
    );
    expect(response.statusCode, 200);
    expect(
      response.headers['access-control-allow-origin'],
      'https://reports.example',
    );
    expect(response.headers['cache-control'], 'no-store');
    expect(received!.keys.toSet(), {'range', 'metrics'});
    expect((received!['metrics'] as Map).keys, contains('salesTotalMinor'));
    expect(
      (received!['metrics'] as Map).keys,
      isNot(contains('customerNames')),
    );
    final data = (await jsonBody(response))['data'];
    expect(data['analysis']['insights'], hasLength(1));
    expect(data['range'], 'thisMonth');
  });

  test('تحليل Gemini يطبق الحد بالساعة ويمنع الاستجابة غير المطابقة', () async {
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        aiMaxRequestsPerHour: 1,
        reportAnalyzer: (_) async => {'summary': 'ملخص', 'insights': []},
      ),
    );
    final first = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
    );
    expect(first.statusCode, 200);
    final limited = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
    );
    expect(limited.statusCode, 429);

    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        reportAnalyzer: (_) async => {'summary': 'ملخص غير مكتمل'},
      ),
    );
    final invalid = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
    );
    expect(invalid.statusCode, 502);
  });

  test('تحليل Gemini يحد حجم الطلب إلى 16KB', () async {
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        reportAnalyzer: (_) async => {'summary': 'لن يستدعى', 'insights': []},
      ),
    );
    final oversized = Request(
      'POST',
      Uri.parse('http://localhost/api/v1/report-analyses'),
      headers: {'authorization': 'Bearer test-key'},
      body: List.filled(16 * 1024 + 1, 'x').join(),
    );
    final response = await handler(oversized);
    expect(response.statusCode, 413);
  });

  test('تحليل التشخيص يحتاج المصادقة وGemini المهيأ', () async {
    final unauthorized = await call(
      'POST',
      '/api/v1/diagnostics/analyze',
      key: null,
      body: {
        'issues': [
          {
            'component': 'server_connection',
            'code': 'server_unreachable',
            'severity': 'error',
          },
        ],
      },
    );
    expect(unauthorized.statusCode, 401);

    final notConfigured = await call(
      'POST',
      '/api/v1/diagnostics/analyze',
      body: {
        'issues': [
          {
            'component': 'server_connection',
            'code': 'server_unreachable',
            'severity': 'error',
          },
        ],
      },
    );
    expect(notConfigured.statusCode, 503);
    expect(
      (await jsonBody(notConfigured))['error']['code'],
      'ai_not_configured',
    );
  });

  test('تحليل التشخيص يقبل الرموز المحددة فقط ويعيد خطوات منظمة', () async {
    Map<String, dynamic>? received;
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        diagnosticAnalyzer: (payload) async {
          received = payload;
          return {
            'summary':
                'تعذر الوصول إلى الخادم؛ السبب غير مؤكد من هذا الفحص وحده.',
            'actions': [
              {
                'step': 'تحقق من تشغيل خدمة API وعنوانها، ثم أعد الفحص.',
                'priority': 'medium',
              },
            ],
          };
        },
      ),
    );
    final issue = {
      'component': 'server_connection',
      'code': 'server_http_error',
      'severity': 'error',
      'httpStatus': 503,
    };

    final injection = await call(
      'POST',
      '/api/v1/diagnostics/analyze',
      body: {
        'issues': [
          {...issue, 'rawError': 'secret value'},
        ],
      },
    );
    expect(injection.statusCode, 400);
    expect(received, isNull);

    final response = await call(
      'POST',
      '/api/v1/diagnostics/analyze',
      body: {
        'issues': [issue],
      },
    );
    expect(response.statusCode, 200);
    expect(response.headers['cache-control'], 'no-store');
    expect(received, {
      'issues': [issue],
    });
    final data = (await jsonBody(response))['data'];
    expect(data['summary'], contains('غير مؤكد'));
    expect(data['actions'], hasLength(1));
  });

  test(
    'تحليل التشخيص يرفض نصوص URL ورسائل الاستثناءات ومعرّفات غير معروفة',
    () async {
      var called = false;
      handler = buildApiHandler(
        ApiContext(
          db: db,
          apiKeyHash: hashToken('test-key'),
          diagnosticAnalyzer: (_) async {
            called = true;
            return {
              'summary': 'ملخص',
              'actions': [
                {'step': 'أعد الفحص.', 'priority': 'low'},
              ],
            };
          },
        ),
      );
      for (final invalid in [
        {
          'component': 'server_connection',
          'code': 'server_unreachable',
          'severity': 'error',
          'message': 'customer@example.test',
        },
        {
          'component': 'server_connection',
          'code': 'unknown_error',
          'severity': 'error',
        },
        {
          'component': 'server_connection',
          'code': 'server_http_error',
          'severity': 'error',
          'httpStatus': 200,
        },
      ]) {
        final response = await call(
          'POST',
          '/api/v1/diagnostics/analyze',
          body: {
            'issues': [invalid],
          },
        );
        expect(response.statusCode, 400);
      }
      expect(called, isFalse);
    },
  );

  test('حصة Gemini مشتركة بين تحليل التقارير والتشخيص', () async {
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        aiMaxRequestsPerHour: 1,
        reportAnalyzer: (_) async => {'summary': 'ملخص', 'insights': []},
        diagnosticAnalyzer: (_) async => {
          'summary': 'ملخص',
          'actions': [
            {'step': 'تحقق من الخادم.', 'priority': 'low'},
          ],
        },
      ),
    );
    final report = await call(
      'POST',
      '/api/v1/report-analyses',
      body: reportBody(),
    );
    expect(report.statusCode, 200);

    final diagnostics = await call(
      'POST',
      '/api/v1/diagnostics/analyze',
      body: {
        'issues': [
          {
            'component': 'server_connection',
            'code': 'server_unreachable',
            'severity': 'error',
          },
        ],
      },
    );
    expect(diagnostics.statusCode, 429);
  });

  test('CORS يستجيب لمصدر مسموح ويرفض مصدرًا غير مسموح', () async {
    handler = buildApiHandler(
      ApiContext(
        db: db,
        apiKeyHash: hashToken('test-key'),
        allowedOrigins: {'https://reports.example'},
      ),
    );
    final allowed = await handler(
      Request(
        'OPTIONS',
        Uri.parse('http://localhost/api/v1/report-analyses'),
        headers: {
          'origin': 'https://reports.example',
          'access-control-request-method': 'POST',
        },
      ),
    );
    expect(allowed.statusCode, 204);
    expect(
      allowed.headers['access-control-allow-origin'],
      'https://reports.example',
    );

    final denied = await handler(
      Request(
        'OPTIONS',
        Uri.parse('http://localhost/api/v1/report-analyses'),
        headers: {
          'origin': 'https://untrusted.example',
          'access-control-request-method': 'POST',
        },
      ),
    );
    expect(denied.statusCode, 403);
  });

  test('تقارير: ملخص مالي وشهري وكبار أطراف ومخزون منخفض', () async {
    final cust = await call(
      'POST',
      '/api/v1/customers',
      body: {'name': 'عميل التقارير'},
    );
    final custId = (await jsonBody(cust))['data']['id'] as String;
    final sup = await call(
      'POST',
      '/api/v1/suppliers',
      body: {'name': 'مورد التقارير'},
    );
    final supId = (await jsonBody(sup))['data']['id'] as String;

    await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'sale',
        'partyId': custId,
        'partyName': 'عميل التقارير',
        'items': [
          {'name': 'خدمة', 'quantityMilli': 2000, 'unitPriceMinor': 100000},
        ],
        'paidMinor': 120000,
      },
    );
    final purchase = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'purchase',
        'partyId': supId,
        'partyName': 'مورد التقارير',
        'items': [
          {'name': 'بضاعة', 'quantityMilli': 1000, 'unitPriceMinor': 90000},
        ],
        'paidMinor': 30000,
      },
    );
    final purchaseId = (await jsonBody(purchase))['data']['id'] as String;

    // فاتورة ملغاة يجب ألا تدخل في أي رقم
    final doomed = await call(
      'POST',
      '/api/v1/invoices',
      body: {
        'kind': 'sale',
        'partyId': custId,
        'partyName': 'عميل التقارير',
        'items': [
          {'name': 'ملغاة', 'quantityMilli': 1000, 'unitPriceMinor': 999000},
        ],
      },
    );
    final doomedId = (await jsonBody(doomed))['data']['id'] as String;
    await call('POST', '/api/v1/invoices/$doomedId/cancel');

    await call(
      'POST',
      '/api/v1/products',
      body: {'name': 'صنف منخفض', 'stockMilli': 500, 'costPriceMinor': 50000},
    );
    await call(
      'POST',
      '/api/v1/products',
      body: {'name': 'صنف متوفر', 'stockMilli': 50000, 'costPriceMinor': 10000},
    );

    // الملخص المالي لهذا الشهر
    final summaryRes = await call(
      'GET',
      '/api/v1/reports/summary?range=thisMonth',
    );
    expect(summaryRes.statusCode, 200);
    final summary =
        (await jsonBody(summaryRes))['data'] as Map<String, dynamic>;
    expect(summary['range'], 'thisMonth');
    expect(summary['salesTotalMinor'], 200000);
    expect(summary['salesPaidMinor'], 120000);
    expect(summary['dueFromCustomersMinor'], 80000);
    expect(summary['salesCount'], 1);
    expect(summary['purchasesTotalMinor'], 90000);
    expect(summary['dueToSuppliersMinor'], 60000);

    // الشهر الماضي فارغ
    final lastMonth = (await jsonBody(
      await call('GET', '/api/v1/reports/summary?range=lastMonth'),
    ))['data'];
    expect(lastMonth['salesTotalMinor'], 0);

    // الشهري: آخر نقطة هي الشهر الحالي
    final monthly =
        (await jsonBody(
              await call('GET', '/api/v1/reports/monthly?months=6'),
            ))['data']
            as List;
    expect(monthly, hasLength(6));
    final now = DateTime.now();
    expect(monthly.last['year'], now.year);
    expect(monthly.last['month'], now.month);
    expect(monthly.last['salesMinor'], 200000);
    expect(monthly.last['purchasesMinor'], 90000);

    // كبار العملاء والموردين
    final topCustomers =
        (await jsonBody(
              await call('GET', '/api/v1/reports/top-parties?kind=sale'),
            ))['data']
            as List;
    expect(topCustomers, hasLength(1));
    expect(topCustomers.single['totalMinor'], 200000);
    expect(topCustomers.single['remainingMinor'], 80000);
    final topSuppliers =
        (await jsonBody(
              await call('GET', '/api/v1/reports/top-parties?kind=purchase'),
            ))['data']
            as List;
    expect(topSuppliers.single['partyName'], 'مورد التقارير');

    // نوع غير صالح يرفض 400
    final badKind = await call(
      'GET',
      '/api/v1/reports/top-parties?kind=aliens',
    );
    expect(badKind.statusCode, 400);

    // المخزون المنخفض: صنف واحد فقط بقيمة 25000
    final lowStock =
        (await jsonBody(await call('GET', '/api/v1/reports/low-stock')))['data']
            as List;
    expect(lowStock, hasLength(1));
    expect(lowStock.single['name'], 'صنف منخفض');
    expect(lowStock.single['valueMinor'], 25000);

    // بلا مصادقة: 401
    final unauth = await call('GET', '/api/v1/reports/summary', key: null);
    expect(unauth.statusCode, 401);

    // إبقاء purchaseId مستخدمًا حتى لا يتحول الاختبار لفحص تحذير فقط
    expect(purchaseId, isNotEmpty);
  });
}
