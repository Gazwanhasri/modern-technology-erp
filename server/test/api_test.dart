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
      if (key != null) 'authorization': 'Bearer $key',
      if (headers != null) ...headers,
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
}
