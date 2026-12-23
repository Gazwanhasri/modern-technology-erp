import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';

const _uuid = Uuid();

/// خطأ API موحّد يُحوَّل إلى استجابة JSON بالصيغة القياسية.
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, {this.fields});

  final int status;
  final String code;
  final String message;
  final Map<String, String>? fields;

  @override
  String toString() => 'ApiException($status, $code, $message)';
}

/// إنشاء تجزئة ثابتة التوقيت للمقارنة الآمنة للمفاتيح.
String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

bool tokenMatches(String provided, String expectedHash) {
  final providedHash = hashToken(provided);
  var diff = 0;
  final a = providedHash.codeUnits;
  final b = expectedHash.codeUnits;
  final len = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < len; i++) {
    final av = i < a.length ? a[i] : 0;
    final bv = i < b.length ? b[i] : 0;
    diff |= av ^ bv;
  }
  return diff == 0 && a.length == b.length;
}

/// سياق معالج الطلب: القاعدة ومفتاح المصادقة المتوقع.
class ApiContext {
  ApiContext({required this.db, required this.apiKeyHash});

  final ApiDatabase db;
  final String apiKeyHash;
}

/// بناء معالج Shelf كامل لمسارات الـ API.
Handler buildApiHandler(ApiContext ctx) {
  final router = Router();

  router.get('/health', (Request request) async {
    return _ok({'status': 'ok', 'service': 'modern-tech-erp-api'});
  });

  // ---------- العملاء ----------
  router.get('/api/v1/customers', (Request request) async {
    _requireAuth(request, ctx);
    final archived = _boolQuery(request, 'archived');
    final q = _stringQuery(request, 'q');
    final rows = await _listCustomers(ctx.db, archived: archived);
    return _ok({
      'data': rows
          .where((r) => _matchesQuery(q, [r.name, r.phone, r.email]))
          .map(_customerJson)
          .toList(),
    });
  });

  router.post('/api/v1/customers', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseParty(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.customers)
        .insert(
          CustomersCompanion.insert(
            id: id,
            name: draft.name,
            phone: Value(draft.phone),
            email: Value(draft.email),
            address: Value(draft.address),
            notes: Value(draft.notes),
            openingBalanceMinor: Value(draft.openingBalanceMinor),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getCustomer(ctx.db, id);
    return _created({'data': _customerJson(row)});
  });

  router.get('/api/v1/customers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getCustomer(ctx.db, id);
    return _ok({'data': _customerJson(row)});
  });

  router.put('/api/v1/customers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseParty(body);
    await _getCustomer(ctx.db, id);
    await (ctx.db.update(
      ctx.db.customers,
    )..where((t) => t.id.equals(id))).write(
      CustomersCompanion(
        name: Value(draft.name),
        phone: Value(draft.phone),
        email: Value(draft.email),
        address: Value(draft.address),
        notes: Value(draft.notes),
        openingBalanceMinor: Value(draft.openingBalanceMinor),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getCustomer(ctx.db, id);
    return _ok({'data': _customerJson(row)});
  });

  router.delete('/api/v1/customers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getCustomer(ctx.db, id);
    await (ctx.db.update(
      ctx.db.customers,
    )..where((t) => t.id.equals(id))).write(
      CustomersCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    // DELETE يعني أرشفة؛ الاسترجاع عبر POST .../restore
    return _noContent();
  });

  router.post('/api/v1/customers/<id>/restore', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getCustomer(ctx.db, id);
    await (ctx.db.update(
      ctx.db.customers,
    )..where((t) => t.id.equals(id))).write(
      CustomersCompanion(
        archivedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getCustomer(ctx.db, id);
    return _ok({'data': _customerJson(row)});
  });

  // ---------- الموردون ----------
  router.get('/api/v1/suppliers', (Request request) async {
    _requireAuth(request, ctx);
    final archived = _boolQuery(request, 'archived');
    final q = _stringQuery(request, 'q');
    final rows = await _listSuppliers(ctx.db, archived: archived);
    return _ok({
      'data': rows
          .where((r) => _matchesQuery(q, [r.name, r.phone, r.email]))
          .map(_supplierJson)
          .toList(),
    });
  });

  router.post('/api/v1/suppliers', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseParty(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: id,
            name: draft.name,
            phone: Value(draft.phone),
            email: Value(draft.email),
            address: Value(draft.address),
            notes: Value(draft.notes),
            openingBalanceMinor: Value(draft.openingBalanceMinor),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getSupplier(ctx.db, id);
    return _created({'data': _supplierJson(row)});
  });

  router.get('/api/v1/suppliers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getSupplier(ctx.db, id);
    return _ok({'data': _supplierJson(row)});
  });

  router.put('/api/v1/suppliers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseParty(body);
    await _getSupplier(ctx.db, id);
    await (ctx.db.update(
      ctx.db.suppliers,
    )..where((t) => t.id.equals(id))).write(
      SuppliersCompanion(
        name: Value(draft.name),
        phone: Value(draft.phone),
        email: Value(draft.email),
        address: Value(draft.address),
        notes: Value(draft.notes),
        openingBalanceMinor: Value(draft.openingBalanceMinor),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getSupplier(ctx.db, id);
    return _ok({'data': _supplierJson(row)});
  });

  router.delete('/api/v1/suppliers/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getSupplier(ctx.db, id);
    await (ctx.db.update(
      ctx.db.suppliers,
    )..where((t) => t.id.equals(id))).write(
      SuppliersCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return _noContent();
  });

  router.post('/api/v1/suppliers/<id>/restore', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getSupplier(ctx.db, id);
    await (ctx.db.update(
      ctx.db.suppliers,
    )..where((t) => t.id.equals(id))).write(
      SuppliersCompanion(
        archivedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getSupplier(ctx.db, id);
    return _ok({'data': _supplierJson(row)});
  });

  // ---------- الأصناف ----------
  router.get('/api/v1/products', (Request request) async {
    _requireAuth(request, ctx);
    final archived = _boolQuery(request, 'archived');
    final q = _stringQuery(request, 'q');
    final rows = await _listProducts(ctx.db, archived: archived);
    return _ok({
      'data': rows
          .where((r) => _matchesQuery(q, [r.name, r.sku]))
          .map(_productJson)
          .toList(),
    });
  });

  router.post('/api/v1/products', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseProduct(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.products)
        .insert(
          ProductsCompanion.insert(
            id: id,
            name: draft.name,
            sku: Value(draft.sku),
            unit: Value(draft.unit),
            salePriceMinor: Value(draft.salePriceMinor),
            costPriceMinor: Value(draft.costPriceMinor),
            stockMilli: Value(draft.stockMilli),
            notes: Value(draft.notes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getProduct(ctx.db, id);
    return _created({'data': _productJson(row)});
  });

  router.get('/api/v1/products/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getProduct(ctx.db, id);
    return _ok({'data': _productJson(row)});
  });

  router.put('/api/v1/products/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseProduct(body);
    await _getProduct(ctx.db, id);
    await (ctx.db.update(ctx.db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        name: Value(draft.name),
        sku: Value(draft.sku),
        unit: Value(draft.unit),
        salePriceMinor: Value(draft.salePriceMinor),
        costPriceMinor: Value(draft.costPriceMinor),
        stockMilli: Value(draft.stockMilli),
        notes: Value(draft.notes),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getProduct(ctx.db, id);
    return _ok({'data': _productJson(row)});
  });

  router.delete('/api/v1/products/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getProduct(ctx.db, id);
    await (ctx.db.update(ctx.db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return _noContent();
  });

  router.post('/api/v1/products/<id>/restore', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getProduct(ctx.db, id);
    await (ctx.db.update(ctx.db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        archivedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getProduct(ctx.db, id);
    return _ok({'data': _productJson(row)});
  });

  // ---------- الفواتير ----------
  router.get('/api/v1/invoices', (Request request) async {
    _requireAuth(request, ctx);
    final kind = _stringQuery(request, 'kind');
    final q = _stringQuery(request, 'q');
    final query = ctx.db.select(ctx.db.invoices)
      ..orderBy([(t) => OrderingTerm.desc(t.issuedAt)]);
    if (kind == 'sale' || kind == 'purchase') {
      query.where((t) => t.kind.equals(kind));
    }
    final rows = await query.get();
    final filtered = rows
        .where((r) => _matchesQuery(q, [r.number, r.partyName]))
        .toList();
    return _ok({'data': filtered.map(_invoiceJson).toList()});
  });

  router.post('/api/v1/invoices', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseInvoice(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    final subtotal = draft.lines.fold<int>(0, (s, l) => s + l.lineTotal);
    final total = subtotal - draft.discountMinor + draft.taxMinor;
    if (total < 0) {
      throw ApiException(
        400,
        'validation_error',
        'إجمالي الفاتورة سالب',
        fields: {'totalMinor': 'لا يمكن أن يكون سالبًا'},
      );
    }
    final prefix = draft.kind == 'sale' ? 'INV' : 'PUR';
    final countRow =
        await (ctx.db.selectOnly(ctx.db.invoices)
              ..addColumns([ctx.db.invoices.id.count()])
              ..where(ctx.db.invoices.kind.equals(draft.kind)))
            .getSingle();
    final n = (countRow.read(ctx.db.invoices.id.count()) ?? 0) + 1;
    final number = '$prefix-${n.toString().padLeft(4, '0')}';
    final status = draft.paidMinor >= total && total > 0
        ? 'paid'
        : (draft.paidMinor > 0 ? 'partial' : 'open');
    await ctx.db.transaction(() async {
      await ctx.db
          .into(ctx.db.invoices)
          .insert(
            InvoicesCompanion.insert(
              id: id,
              number: number,
              kind: draft.kind,
              partyId: draft.partyId,
              partyName: draft.partyName,
              issuedAt: now,
              dueAt: Value(draft.dueAt),
              status: Value(status),
              subtotalMinor: Value(subtotal),
              discountMinor: Value(draft.discountMinor),
              taxMinor: Value(draft.taxMinor),
              totalMinor: Value(total),
              paidMinor: Value(draft.paidMinor),
              notes: Value(draft.notes),
              createdAt: now,
              updatedAt: now,
            ),
          );
      for (final line in draft.lines) {
        await ctx.db
            .into(ctx.db.invoiceItems)
            .insert(
              InvoiceItemsCompanion.insert(
                id: _uuid.v4(),
                invoiceId: id,
                productId: Value(line.productId),
                name: line.name,
                unit: Value(line.unit),
                quantityMilli: line.quantityMilli,
                unitPriceMinor: line.unitPriceMinor,
                lineTotalMinor: line.lineTotal,
              ),
            );
        if (line.productId != null) {
          final delta = draft.kind == 'sale'
              ? -line.quantityMilli
              : line.quantityMilli;
          final prod = await (ctx.db.select(
            ctx.db.products,
          )..where((tb) => tb.id.equals(line.productId!))).getSingleOrNull();
          if (prod != null) {
            await (ctx.db.update(
              ctx.db.products,
            )..where((tb) => tb.id.equals(line.productId!))).write(
              ProductsCompanion(
                stockMilli: Value(prod.stockMilli + delta),
                updatedAt: Value(now),
              ),
            );
            await ctx.db
                .into(ctx.db.stockMovements)
                .insert(
                  StockMovementsCompanion.insert(
                    id: _uuid.v4(),
                    productId: line.productId!,
                    invoiceId: Value(id),
                    deltaMilli: delta,
                    reason: draft.kind,
                    createdAt: now,
                  ),
                );
          }
        }
      }
    });
    final row = await _getInvoice(ctx.db, id);
    final items = await _invoiceItems(ctx.db, id);
    return _created({
      'data': _invoiceJson(row),
      'items': items.map(_invoiceItemJson).toList(),
    });
  });

  router.get('/api/v1/invoices/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getInvoice(ctx.db, id);
    final items = await _invoiceItems(ctx.db, id);
    return _ok({
      'data': _invoiceJson(row),
      'items': items.map(_invoiceItemJson).toList(),
    });
  });

  router.post('/api/v1/invoices/<id>/payments', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final amount = body['amountMinor'];
    if (amount is! int || amount <= 0) {
      throw ApiException(
        400,
        'validation_error',
        'المبلغ غير صالح',
        fields: {'amountMinor': 'يجب أن يكون عددًا صحيحًا موجبًا'},
      );
    }
    final row = await _getInvoice(ctx.db, id);
    final paid = row.paidMinor + amount;
    final status = paid >= row.totalMinor && row.totalMinor > 0
        ? 'paid'
        : 'partial';
    await (ctx.db.update(ctx.db.invoices)..where((t) => t.id.equals(id))).write(
      InvoicesCompanion(
        paidMinor: Value(paid),
        status: Value(status),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final updated = await _getInvoice(ctx.db, id);
    return _ok({'data': _invoiceJson(updated)});
  });

  router.post('/api/v1/invoices/<id>/cancel', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final row = await _getInvoice(ctx.db, id);
    if (row.cancelledAt != null) return _ok({'data': _invoiceJson(row)});
    final now = DateTime.now();
    await ctx.db.transaction(() async {
      final items = await _invoiceItems(ctx.db, id);
      for (final item in items) {
        final pid = item.productId;
        if (pid == null) continue;
        final delta = row.kind == 'sale'
            ? item.quantityMilli
            : -item.quantityMilli;
        final prod = await (ctx.db.select(
          ctx.db.products,
        )..where((tb) => tb.id.equals(pid))).getSingleOrNull();
        if (prod != null) {
          await (ctx.db.update(
            ctx.db.products,
          )..where((tb) => tb.id.equals(pid))).write(
            ProductsCompanion(
              stockMilli: Value(prod.stockMilli + delta),
              updatedAt: Value(now),
            ),
          );
          await ctx.db
              .into(ctx.db.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: _uuid.v4(),
                  productId: pid,
                  invoiceId: Value(id),
                  deltaMilli: delta,
                  reason: 'cancel',
                  createdAt: now,
                ),
              );
        }
      }
      await (ctx.db.update(
        ctx.db.invoices,
      )..where((t) => t.id.equals(id))).write(
        InvoicesCompanion(
          cancelledAt: Value(now),
          status: const Value('cancelled'),
          updatedAt: Value(now),
        ),
      );
    });
    final updated = await _getInvoice(ctx.db, id);
    return _ok({'data': _invoiceJson(updated)});
  });

  return (request) async {
    try {
      final response = await router.call(request);
      if (response.statusCode == 404) {
        return _errorJson(
          404,
          'not_found',
          'المسار غير موجود: ${request.method} ${request.url.path}',
        );
      }
      return response;
    } on ApiException catch (e) {
      return _errorFrom(e);
    } catch (e) {
      return _errorJson(500, 'internal_error', 'خطأ داخلي في الخادم');
    }
  };
}

// ---------- المصادقة ----------

void _requireAuth(Request request, ApiContext ctx) {
  final header = request.headers['authorization'] ?? '';
  final apiKeyHeader = request.headers['x-api-key'] ?? '';
  String? token;
  if (header.startsWith('Bearer ')) {
    token = header.substring(7).trim();
  } else if (apiKeyHeader.isNotEmpty) {
    token = apiKeyHeader.trim();
  }
  if (token == null || token.isEmpty || !tokenMatches(token, ctx.apiKeyHash)) {
    throw ApiException(401, 'unauthorized', 'مفتاح API غير صالح أو مفقود');
  }
}

// ---------- قراءة والتحقق ----------

Future<Map<String, dynamic>> _readJsonObject(Request request) async {
  final raw = await request.readAsString();
  if (raw.trim().isEmpty) {
    throw ApiException(400, 'validation_error', 'جسم الطلب فارغ', fields: {});
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    throw ApiException(400, 'validation_error', 'JSON غير صالح', fields: {});
  }
  if (decoded is! Map<String, dynamic>) {
    throw ApiException(
      400,
      'validation_error',
      'يجب أن يكون الجسم كائن JSON',
      fields: {},
    );
  }
  return decoded;
}

class _PartyDraft {
  _PartyDraft({
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.notes,
    required this.openingBalanceMinor,
  });
  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? notes;
  final int openingBalanceMinor;
}

class _ProductDraft {
  _ProductDraft({
    required this.name,
    this.sku,
    required this.unit,
    required this.salePriceMinor,
    required this.costPriceMinor,
    required this.stockMilli,
    this.notes,
  });
  final String name;
  final String? sku;
  final String unit;
  final int salePriceMinor;
  final int costPriceMinor;
  final int stockMilli;
  final String? notes;
}

String? _optString(Map<String, dynamic> body, String key) {
  final v = body[key];
  if (v == null) return null;
  if (v is! String) return null;
  final s = v.trim();
  return s.isEmpty ? null : s;
}

_PartyDraft _parseParty(Map<String, dynamic> body) {
  final errors = <String, String>{};
  final name = _optString(body, 'name');
  if (name == null) errors['name'] = 'الاسم مطلوب';
  if (name != null && name.length > 200) {
    errors['name'] = 'تجاوز الحد الأقصى (200 حرفًا)';
  }
  final phone = _optString(body, 'phone');
  if (phone != null && phone.length > 30) {
    errors['phone'] = 'تجاوز الحد الأقصى (30 حرفًا)';
  }
  final email = _optString(body, 'email');
  if (email != null && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
    errors['email'] = 'بريد إلكتروني غير صالح';
  }
  var balance = 0;
  final rawBalance = body['openingBalanceMinor'];
  if (rawBalance != null) {
    if (rawBalance is int) {
      balance = rawBalance;
    } else {
      errors['openingBalanceMinor'] = 'يجب أن يكون عددًا صحيحًا';
    }
  }
  if (errors.isNotEmpty) {
    throw ApiException(
      400,
      'validation_error',
      'بيانات غير صالحة',
      fields: errors,
    );
  }
  return _PartyDraft(
    name: name!,
    phone: phone,
    email: email,
    address: _optString(body, 'address'),
    notes: _optString(body, 'notes'),
    openingBalanceMinor: balance,
  );
}

_ProductDraft _parseProduct(Map<String, dynamic> body) {
  final errors = <String, String>{};
  final name = _optString(body, 'name');
  if (name == null) errors['name'] = 'الاسم مطلوب';
  if (name != null && name.length > 200) {
    errors['name'] = 'تجاوز الحد الأقصى (200 حرفًا)';
  }
  final sku = _optString(body, 'sku');
  if (sku != null && sku.length > 100) {
    errors['sku'] = 'تجاوز الحد الأقصى (100 حرفًا)';
  }
  final unitRaw = _optString(body, 'unit');
  final unit = (unitRaw == null || unitRaw.isEmpty) ? 'حبة' : unitRaw;
  int intField(String key, {int def = 0}) {
    final v = body[key];
    if (v == null) return def;
    if (v is int) return v;
    errors[key] = 'يجب أن يكون عددًا صحيحًا';
    return def;
  }

  final sale = intField('salePriceMinor');
  final cost = intField('costPriceMinor');
  final stock = intField('stockMilli');
  if (!errors.containsKey('salePriceMinor') && sale < 0) {
    errors['salePriceMinor'] = 'لا يمكن أن يكون سالبًا';
  }
  if (!errors.containsKey('costPriceMinor') && cost < 0) {
    errors['costPriceMinor'] = 'لا يمكن أن يكون سالبًا';
  }
  if (!errors.containsKey('stockMilli') && stock < 0) {
    errors['stockMilli'] = 'لا يمكن أن يكون سالبًا';
  }
  if (errors.isNotEmpty) {
    throw ApiException(
      400,
      'validation_error',
      'بيانات غير صالحة',
      fields: errors,
    );
  }
  return _ProductDraft(
    name: name!,
    sku: sku,
    unit: unit,
    salePriceMinor: sale,
    costPriceMinor: cost,
    stockMilli: stock,
    notes: _optString(body, 'notes'),
  );
}

bool _boolQuery(Request request, String key) {
  final v = request.url.queryParameters[key];
  return v == 'true' || v == '1';
}

String _stringQuery(Request request, String key) =>
    (request.url.queryParameters[key] ?? '').trim();

bool _matchesQuery(String q, List<String?> fields) {
  if (q.isEmpty) return true;
  final needle = q.trim().toLowerCase();
  if (needle.isEmpty) return true;
  return fields.any((f) {
    if (f == null) return false;
    final hay = f.trim().toLowerCase();
    if (hay.contains(needle)) return true;
    // مطابقة جزئية على مستوى الكلمات للمصطلحات العربية القصيرة
    for (final w in hay.split(RegExp(r'\s+'))) {
      if (w.length >= 2 && needle.contains(w)) return true;
      if (needle.length >= 2 && w.contains(needle)) return true;
    }
    return false;
  });
}

// ---------- الوصول للقاعدة ----------

Future<List<Customer>> _listCustomers(
  ApiDatabase db, {
  required bool archived,
}) {
  final q = db.select(db.customers)
    ..where((t) => archived ? t.archivedAt.isNotNull() : t.archivedAt.isNull())
    ..orderBy([(t) => OrderingTerm.asc(t.name)]);
  return q.get();
}

Future<List<Supplier>> _listSuppliers(
  ApiDatabase db, {
  required bool archived,
}) {
  final q = db.select(db.suppliers)
    ..where((t) => archived ? t.archivedAt.isNotNull() : t.archivedAt.isNull())
    ..orderBy([(t) => OrderingTerm.asc(t.name)]);
  return q.get();
}

Future<List<Product>> _listProducts(ApiDatabase db, {required bool archived}) {
  final q = db.select(db.products)
    ..where((t) => archived ? t.archivedAt.isNotNull() : t.archivedAt.isNull())
    ..orderBy([(t) => OrderingTerm.asc(t.name)]);
  return q.get();
}

Future<Customer> _getCustomer(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.customers,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) throw ApiException(404, 'not_found', 'العميل غير موجود');
  return row;
}

Future<Supplier> _getSupplier(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.suppliers,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) throw ApiException(404, 'not_found', 'المورد غير موجود');
  return row;
}

Future<Product> _getProduct(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.products,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) throw ApiException(404, 'not_found', 'الصنف غير موجود');
  return row;
}

// ---------- التسلسل والاستجابات ----------

// ---------- الفواتير: تحقق وتسلسل ----------

class _InvoiceLine {
  _InvoiceLine({
    required this.name,
    this.productId,
    required this.unit,
    required this.quantityMilli,
    required this.unitPriceMinor,
  });
  final String name;
  final String? productId;
  final String unit;
  final int quantityMilli;
  final int unitPriceMinor;
  int get lineTotal => (quantityMilli * unitPriceMinor + 500) ~/ 1000;
}

class _InvoiceDraft {
  _InvoiceDraft({
    required this.kind,
    required this.partyId,
    required this.partyName,
    required this.lines,
    required this.discountMinor,
    required this.taxMinor,
    required this.paidMinor,
    this.dueAt,
    this.notes,
  });
  final String kind;
  final String partyId;
  final String partyName;
  final List<_InvoiceLine> lines;
  final int discountMinor;
  final int taxMinor;
  final int paidMinor;
  final DateTime? dueAt;
  final String? notes;
}

_InvoiceDraft _parseInvoice(Map<String, dynamic> body) {
  final errors = <String, String>{};
  final kindRaw = _optString(body, 'kind');
  final kind = (kindRaw == 'purchase') ? 'purchase' : 'sale';
  final partyId = _optString(body, 'partyId');
  if (partyId == null) errors['partyId'] = 'معرّف الطرف مطلوب';
  final partyName = _optString(body, 'partyName');
  if (partyName == null) errors['partyName'] = 'اسم الطرف مطلوب';
  int intField(String key, {int def = 0}) {
    final v = body[key];
    if (v == null) return def;
    if (v is int) return v;
    errors[key] = 'يجب أن يكون عددًا صحيحًا';
    return def;
  }

  final discount = intField('discountMinor');
  final tax = intField('taxMinor');
  final paid = intField('paidMinor');
  DateTime? due;
  final dueRaw = _optString(body, 'dueAt');
  if (dueRaw != null) {
    due = DateTime.tryParse(dueRaw);
    if (due == null) errors['dueAt'] = 'تاريخ غير صالح';
  }
  final linesRaw = body['items'];
  final lines = <_InvoiceLine>[];
  if (linesRaw is! List || linesRaw.isEmpty) {
    errors['items'] = 'الفاتورة تحتاج بندًا واحدًا على الأقل';
  } else {
    for (var i = 0; i < linesRaw.length; i++) {
      final raw = linesRaw[i];
      if (raw is! Map) {
        errors['items[$i]'] = 'بند غير صالح';
        continue;
      }
      final m = raw.map((k, v) => MapEntry(k.toString(), v));
      final name = _optString(m, 'name');
      if (name == null) errors['items[$i].name'] = 'اسم البند مطلوب';
      final q = m['quantityMilli'];
      final p = m['unitPriceMinor'];
      if (q is! int || q <= 0)
        errors['items[$i].quantityMilli'] = 'كمية غير صالحة';
      if (p is! int || p < 0)
        errors['items[$i].unitPriceMinor'] = 'سعر غير صالح';
      if (name != null && q is int && p is int) {
        lines.add(
          _InvoiceLine(
            name: name,
            productId: _optString(m, 'productId'),
            unit: _optString(m, 'unit') ?? 'حبة',
            quantityMilli: q,
            unitPriceMinor: p,
          ),
        );
      }
    }
  }
  if (errors.isNotEmpty)
    throw ApiException(
      400,
      'validation_error',
      'بيانات غير صالحة',
      fields: errors,
    );
  return _InvoiceDraft(
    kind: kind,
    partyId: partyId!,
    partyName: partyName!,
    lines: lines,
    discountMinor: discount,
    taxMinor: tax,
    paidMinor: paid,
    dueAt: due,
    notes: _optString(body, 'notes'),
  );
}

Future<Invoice> _getInvoice(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.invoices,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) throw ApiException(404, 'not_found', 'الفاتورة غير موجودة');
  return row;
}

Future<List<InvoiceItem>> _invoiceItems(ApiDatabase db, String invoiceId) =>
    (db.select(
      db.invoiceItems,
    )..where((t) => t.invoiceId.equals(invoiceId))).get();

Map<String, dynamic> _invoiceJson(Invoice inv) => {
  'id': inv.id,
  'number': inv.number,
  'kind': inv.kind,
  'partyId': inv.partyId,
  'partyName': inv.partyName,
  'issuedAt': inv.issuedAt.toUtc().toIso8601String(),
  'dueAt': inv.dueAt?.toUtc().toIso8601String(),
  'status': inv.status,
  'subtotalMinor': inv.subtotalMinor,
  'discountMinor': inv.discountMinor,
  'taxMinor': inv.taxMinor,
  'totalMinor': inv.totalMinor,
  'paidMinor': inv.paidMinor,
  'remainingMinor': inv.totalMinor - inv.paidMinor,
  'notes': inv.notes,
  'createdAt': inv.createdAt.toUtc().toIso8601String(),
  'updatedAt': inv.updatedAt.toUtc().toIso8601String(),
  'cancelledAt': inv.cancelledAt?.toUtc().toIso8601String(),
};
Map<String, dynamic> _invoiceItemJson(InvoiceItem it) => {
  'id': it.id,
  'invoiceId': it.invoiceId,
  'productId': it.productId,
  'name': it.name,
  'unit': it.unit,
  'quantityMilli': it.quantityMilli,
  'unitPriceMinor': it.unitPriceMinor,
  'lineTotalMinor': it.lineTotalMinor,
};

Map<String, dynamic> _customerJson(Customer c) => {
  'id': c.id,
  'name': c.name,
  'phone': c.phone,
  'email': c.email,
  'address': c.address,
  'notes': c.notes,
  'openingBalanceMinor': c.openingBalanceMinor,
  'createdAt': c.createdAt.toUtc().toIso8601String(),
  'updatedAt': c.updatedAt.toUtc().toIso8601String(),
  'archivedAt': c.archivedAt?.toUtc().toIso8601String(),
};

Map<String, dynamic> _supplierJson(Supplier s) => {
  'id': s.id,
  'name': s.name,
  'phone': s.phone,
  'email': s.email,
  'address': s.address,
  'notes': s.notes,
  'openingBalanceMinor': s.openingBalanceMinor,
  'createdAt': s.createdAt.toUtc().toIso8601String(),
  'updatedAt': s.updatedAt.toUtc().toIso8601String(),
  'archivedAt': s.archivedAt?.toUtc().toIso8601String(),
};

Map<String, dynamic> _productJson(Product p) => {
  'id': p.id,
  'name': p.name,
  'sku': p.sku,
  'unit': p.unit,
  'salePriceMinor': p.salePriceMinor,
  'costPriceMinor': p.costPriceMinor,
  'stockMilli': p.stockMilli,
  'notes': p.notes,
  'createdAt': p.createdAt.toUtc().toIso8601String(),
  'updatedAt': p.updatedAt.toUtc().toIso8601String(),
  'archivedAt': p.archivedAt?.toUtc().toIso8601String(),
};

Response _json(int status, Object body) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Response _ok(Map<String, dynamic> body) => _json(200, body);
Response _created(Map<String, dynamic> body) => _json(201, body);
Response _noContent() =>
    Response(204, headers: {'content-type': 'application/json'});

Response _errorJson(
  int status,
  String code,
  String message, {
  Map<String, String>? fields,
}) {
  final error = <String, dynamic>{'code': code, 'message': message};
  if (fields != null && fields.isNotEmpty) {
    error['fields'] = fields;
  }
  final body = <String, dynamic>{'error': error};
  return _json(status, body);
}

Response _errorFrom(ApiException e) =>
    _errorJson(e.status, e.code, e.message, fields: e.fields);
