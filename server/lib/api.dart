import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'report_analysis_client.dart';

const _uuid = Uuid();

/// أكواد الحسابات النظامية (نفس تطبيق Flutter).
class _Acct {
  _Acct._();
  static const cash = '1001';
  static const receivables = '1101';
  static const inventory = '1201';
  static const payables = '2101';
  static const taxPayable = '2201';
  static const revenue = '4001';
  static const expenses = '5101';
  static const openingEquity = '3001';
  static const defaults = <(String, String, String)>[
    (cash, 'الصندوق', 'asset'),
    (receivables, 'ذمم العملاء', 'asset'),
    (inventory, 'المخزون', 'asset'),
    (payables, 'ذمم الموردين', 'liability'),
    (taxPayable, 'ضريبة مستحقة الدفع', 'liability'),
    (revenue, 'إيرادات المبيعات', 'revenue'),
    ('5001', 'تكلفة البضاعة المباعة', 'expense'),
    (expenses, 'مصروفات تشغيلية', 'expense'),
    ('3001', 'رأس المال والأرصدة الافتتاحية', 'equity'),
  ];
}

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

typedef ReportAnalyzer = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> payload,
);

typedef DiagnosticAnalyzer = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> payload,
);

/// سياق معالج الطلب: القاعدة والمصادقة وخيارات الخدمات الداخلية.
class ApiContext {
  ApiContext({
    required this.db,
    required this.apiKeyHash,
    this.reportAnalyzer,
    this.diagnosticAnalyzer,
    this.aiMaxRequestsPerHour = 30,
    this.allowedOrigins = const {},
  });

  final ApiDatabase db;
  final String apiKeyHash;
  final ReportAnalyzer? reportAnalyzer;
  final DiagnosticAnalyzer? diagnosticAnalyzer;
  final int aiMaxRequestsPerHour;
  final Set<String> allowedOrigins;
}

class _HourlyRequestLimit {
  _HourlyRequestLimit(this.limit) : _windowStartedAt = DateTime.now();

  final int limit;
  DateTime _windowStartedAt;
  int _used = 0;

  bool tryAcquire() {
    final now = DateTime.now();
    if (now.difference(_windowStartedAt) >= const Duration(hours: 1)) {
      _windowStartedAt = now;
      _used = 0;
    }
    if (limit <= 0 || _used >= limit) return false;
    _used++;
    return true;
  }
}

/// بناء معالج Shelf كامل لمسارات الـ API.
Handler buildApiHandler(ApiContext ctx) {
  final router = Router();
  final aiRequestLimit = _HourlyRequestLimit(ctx.aiMaxRequestsPerHour);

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
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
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
      await _postOpeningBalance(
        ctx.db,
        partyId: id,
        partyName: draft.name,
        partyKind: 'sale',
        balanceMinor: draft.openingBalanceMinor,
      );
    });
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
    final old = await _getCustomer(ctx.db, id);
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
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
      await _syncOpeningBalance(
        ctx.db,
        partyId: id,
        partyName: draft.name,
        partyKind: 'sale',
        oldBalanceMinor: old.openingBalanceMinor,
        newBalanceMinor: draft.openingBalanceMinor,
      );
    });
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
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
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
      await _postOpeningBalance(
        ctx.db,
        partyId: id,
        partyName: draft.name,
        partyKind: 'purchase',
        balanceMinor: draft.openingBalanceMinor,
      );
    });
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
    final old = await _getSupplier(ctx.db, id);
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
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
      await _syncOpeningBalance(
        ctx.db,
        partyId: id,
        partyName: draft.name,
        partyKind: 'purchase',
        oldBalanceMinor: old.openingBalanceMinor,
        newBalanceMinor: draft.openingBalanceMinor,
      );
    });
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
    if (draft.discountMinor < 0 || draft.taxMinor < 0 || draft.paidMinor < 0) {
      throw ApiException(
        400,
        'validation_error',
        'قيم سالبة غير مسموحة',
        fields: {'amount': 'الخصم والضريبة والدفعة لا يمكن أن تكون سالبة'},
      );
    }
    if (draft.paidMinor > total) {
      throw ApiException(
        400,
        'validation_error',
        'الدفعة الأولى تتجاوز إجمالي الفاتورة',
        fields: {'paidMinor': 'الدفعة تتجاوز إجمالي الفاتورة'},
      );
    }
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
      await _ensureAccounts(ctx.db);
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
      // قيد محاسبي متوازن + حركة صندوق للدفعة الأولى.
      final created = await (ctx.db.select(
        ctx.db.invoices,
      )..where((t) => t.id.equals(id))).getSingle();
      final entryId = await _postInvoiceEntry(
        ctx.db,
        invoice: created,
        netMinor: subtotal - draft.discountMinor,
        taxMinor: draft.taxMinor,
        occurredAt: now,
      );
      if (draft.paidMinor > 0) {
        await _insertCash(
          ctx.db,
          direction: draft.kind == 'sale' ? 'in' : 'out',
          amountMinor: draft.paidMinor,
          category: draft.kind == 'sale' ? 'مبيعات' : 'مشتريات',
          description: 'دفعة أولى $number',
          partyId: draft.partyId,
          partyName: draft.partyName,
          invoiceId: id,
          journalEntryId: entryId,
          occurredAt: now,
        );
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
    if (row.cancelledAt != null) {
      throw ApiException(
        400,
        'validation_error',
        'لا يمكن الدفع على فاتورة ملغاة',
        fields: {'invoiceId': 'فاتورة ملغاة'},
      );
    }
    if (amount > row.totalMinor - row.paidMinor) {
      throw ApiException(
        400,
        'validation_error',
        'مبلغ الدفعة يتجاوز المتبقي من الفاتورة',
        fields: {'amountMinor': 'المبلغ يتجاوز المتبقي'},
      );
    }
    final paid = row.paidMinor + amount;
    final status = paid >= row.totalMinor && row.totalMinor > 0
        ? 'paid'
        : 'partial';
    final now = DateTime.now();
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
      final entryId = await _postPaymentEntry(
        ctx.db,
        invoice: row,
        amountMinor: amount,
        occurredAt: now,
      );
      await (ctx.db.update(
        ctx.db.invoices,
      )..where((t) => t.id.equals(id))).write(
        InvoicesCompanion(
          paidMinor: Value(paid),
          status: Value(status),
          updatedAt: Value(now),
        ),
      );
      await _insertCash(
        ctx.db,
        direction: row.kind == 'sale' ? 'in' : 'out',
        amountMinor: amount,
        category: row.kind == 'sale' ? 'مبيعات' : 'مشتريات',
        description: 'دفعة ${row.number}',
        partyId: row.partyId,
        partyName: row.partyName,
        invoiceId: id,
        journalEntryId: entryId,
        occurredAt: now,
      );
    });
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
      // عكس كل قيود الفاتورة وحركة صندوق معاكسة للمدفوع.
      final entries = await (ctx.db.select(
        ctx.db.journalEntries,
      )..where((t) => t.invoiceId.equals(id))).get();
      for (final e in entries) {
        if (e.reversalOfId != null) continue;
        await _reverseEntry(ctx.db, e.id);
      }
      if (row.paidMinor > 0) {
        await _insertCash(
          ctx.db,
          direction: row.kind == 'sale' ? 'out' : 'in',
          amountMinor: row.paidMinor,
          category: 'إلغاء فاتورة',
          description: 'عكس دفعة ${row.number}',
          partyId: row.partyId,
          partyName: row.partyName,
          invoiceId: id,
          occurredAt: now,
        );
      }
    });
    final updated = await _getInvoice(ctx.db, id);
    return _ok({'data': _invoiceJson(updated)});
  });

  // ---------- المحاسبة والصندوق (المرحلة 5) ----------

  router.get('/api/v1/accounts', (Request request) async {
    _requireAuth(request, ctx);
    await _ensureAccounts(ctx.db);
    final rows = await (ctx.db.select(
      ctx.db.accounts,
    )..orderBy([(t) => OrderingTerm.asc(t.code)])).get();
    return _ok({'data': rows.map(_accountJson).toList()});
  });

  router.get('/api/v1/journal-entries', (Request request) async {
    _requireAuth(request, ctx);
    final rows = await (ctx.db.select(
      ctx.db.journalEntries,
    )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).get();
    final data = <Map<String, dynamic>>[];
    for (final e in rows) {
      final lines = await _entryLines(ctx.db, e.id);
      data.add(_entryJson(e, lines));
    }
    return _ok({'data': data});
  });

  router.get('/api/v1/cash', (Request request) async {
    _requireAuth(request, ctx);
    final rows = await (ctx.db.select(
      ctx.db.cashMovements,
    )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).get();
    var totalIn = 0;
    var totalOut = 0;
    for (final r in rows) {
      if (r.direction == 'in') {
        totalIn += r.amountMinor;
      } else {
        totalOut += r.amountMinor;
      }
    }
    return _ok({
      'data': rows.map(_cashJson).toList(),
      'summary': {
        'balanceMinor': totalIn - totalOut,
        'totalInMinor': totalIn,
        'totalOutMinor': totalOut,
        'count': rows.length,
      },
    });
  });

  router.post('/api/v1/cash', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final direction = _optString(body, 'direction');
    final amount = body['amountMinor'];
    final errors = <String, String>{};
    if (direction != 'in' && direction != 'out') {
      errors['direction'] = 'يجب أن يكون in أو out';
    }
    if (amount is! int || amount <= 0) {
      errors['amountMinor'] = 'يجب أن يكون عددًا صحيحًا موجبًا';
    }
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    final now = DateTime.now();
    late final String cashId;
    late final String entryId;
    await ctx.db.transaction(() async {
      await _ensureAccounts(ctx.db);
      entryId = await _createEntry(
        ctx.db,
        kind: direction == 'in' ? 'cash_in' : 'cash_out',
        reference: direction == 'in' ? 'صندوق وارد' : 'صندوق صادر',
        description: _optString(body, 'description'),
        partyId: _optString(body, 'partyId'),
        occurredAt: now,
        lines: direction == 'in'
            ? [(_Acct.cash, amount as int, 0), (_Acct.revenue, 0, amount)]
            : [(_Acct.expenses, amount as int, 0), (_Acct.cash, 0, amount)],
      );
      cashId = await _insertCash(
        ctx.db,
        direction: direction!,
        amountMinor: amount,
        category: _optString(body, 'category') ?? 'عام',
        description: _optString(body, 'description'),
        partyId: _optString(body, 'partyId'),
        partyName: _optString(body, 'partyName'),
        invoiceId: _optString(body, 'invoiceId'),
        journalEntryId: entryId,
        occurredAt: now,
      );
    });
    final row = await (ctx.db.select(
      ctx.db.cashMovements,
    )..where((t) => t.id.equals(cashId))).getSingle();
    return _created({'data': _cashJson(row)});
  });

  router.get('/api/v1/trial-balance', (Request request) async {
    _requireAuth(request, ctx);
    await _ensureAccounts(ctx.db);
    final accounts = await (ctx.db.select(
      ctx.db.accounts,
    )..orderBy([(t) => OrderingTerm.asc(t.code)])).get();
    final lines = await ctx.db.select(ctx.db.journalLines).get();
    final byAccount = <String, int>{};
    for (final l in lines) {
      byAccount[l.accountId] =
          (byAccount[l.accountId] ?? 0) + l.debitMinor - l.creditMinor;
    }
    return _ok({
      'data': [
        for (final a in accounts)
          {..._accountJson(a), 'balanceMinor': byAccount[a.id] ?? 0},
      ],
    });
  });

  router.get('/api/v1/statements/<partyKind>/<partyId>', (
    Request request,
    String partyKind,
    String partyId,
  ) async {
    _requireAuth(request, ctx);
    if (partyKind != 'sale' && partyKind != 'purchase') {
      throw ApiException(
        400,
        'validation_error',
        'نوع الطرف غير صالح',
        fields: {'partyKind': 'sale أو purchase'},
      );
    }
    await _ensureAccounts(ctx.db);
    final isSale = partyKind == 'sale';
    final party = isSale
        ? await (ctx.db.select(
            ctx.db.customers,
          )..where((t) => t.id.equals(partyId))).getSingleOrNull()
        : await (ctx.db.select(
            ctx.db.suppliers,
          )..where((t) => t.id.equals(partyId))).getSingleOrNull();
    if (party == null) {
      throw ApiException(404, 'not_found', 'الطرف غير موجود');
    }
    final name = isSale ? (party as Customer).name : (party as Supplier).name;
    final opening = isSale
        ? (party as Customer).openingBalanceMinor
        : (party as Supplier).openingBalanceMinor;
    final entries =
        await (ctx.db.select(ctx.db.journalEntries)
              ..where(
                (t) =>
                    t.partyId.equals(partyId) &
                    t.partyKind.equals(partyKind) &
                    t.kind.equals('opening_balance').not(),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
            .get();
    final partyAccountId = await _accountIdByCode(
      ctx.db,
      isSale ? _Acct.receivables : _Acct.payables,
    );
    var balance = opening;
    final lines = <Map<String, dynamic>>[];
    for (final e in entries) {
      final jl = await _entryLines(ctx.db, e.id);
      var effect = 0;
      for (final l in jl.where((l) => l.accountId == partyAccountId)) {
        effect += isSale
            ? (l.debitMinor - l.creditMinor)
            : (l.creditMinor - l.debitMinor);
      }
      if (effect == 0) continue;
      balance += effect;
      lines.add({
        'at': e.occurredAt.toUtc().toIso8601String(),
        'title': e.description != null
            ? '${e.reference} · ${e.description}'
            : e.reference,
        'reference': e.reference,
        'kind': e.kind,
        'invoiceId': e.invoiceId,
        'debitMinor': effect > 0 ? effect : 0,
        'creditMinor': effect < 0 ? -effect : 0,
        'balanceMinor': balance,
      });
    }
    return _ok({
      'data': {
        'partyId': partyId,
        'partyName': name,
        'partyKind': partyKind,
        'openingBalanceMinor': opening,
        'lines': lines,
        'closingBalanceMinor': balance,
      },
    });
  });

  // ---------- المشاريع والصيانة (المرحلة 6) ----------

  router.get('/api/v1/projects', (Request request) async {
    _requireAuth(request, ctx);
    final archived = _boolQuery(request, 'archived');
    final q = _stringQuery(request, 'q');
    final rows = await _listProjects(ctx.db, archived: archived);
    return _ok({
      'data': rows
          .where((r) => _matchesQuery(q, [r.name, r.customerName, r.code]))
          .map(_projectJson)
          .toList(),
    });
  });

  router.post('/api/v1/projects', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseProject(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: draft.name,
            code: Value(draft.code),
            customerId: Value(draft.customerId),
            customerName: Value(draft.customerName),
            location: Value(draft.location),
            description: Value(draft.description),
            budgetMinor: Value(draft.budgetMinor),
            startAt: Value(draft.startAt),
            dueAt: Value(draft.dueAt),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getProject(ctx.db, id);
    return _created({'data': _projectJson(row)});
  });

  router.get('/api/v1/projects/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getProject(ctx.db, id);
    final summary = await _projectSummary(ctx.db, id);
    return _ok({'data': _projectJson(row), 'summary': summary});
  });

  router.put('/api/v1/projects/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseProject(body);
    await _getProject(ctx.db, id);
    await (ctx.db.update(ctx.db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        name: Value(draft.name),
        code: Value(draft.code),
        customerId: Value(draft.customerId),
        customerName: Value(draft.customerName),
        location: Value(draft.location),
        description: Value(draft.description),
        budgetMinor: Value(draft.budgetMinor),
        startAt: Value(draft.startAt),
        dueAt: Value(draft.dueAt),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getProject(ctx.db, id);
    return _ok({'data': _projectJson(row)});
  });

  router.post('/api/v1/projects/<id>/status', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final status = _optString(body, 'status');
    const allowed = ['planned', 'active', 'onHold', 'completed', 'cancelled'];
    if (status == null || !allowed.contains(status)) {
      throw ApiException(
        400,
        'validation_error',
        'حالة غير صالحة',
        fields: {'status': 'يجب أن تكون إحدى: ${allowed.join(', ')}'},
      );
    }
    final row = await _getProject(ctx.db, id);
    if (row.status == 'cancelled' && status != 'planned') {
      throw ApiException(
        400,
        'validation_error',
        'مشروع ملغى لا يمكن تغيير حالته إلا إلى مخطط',
      );
    }
    if (row.status == 'completed' && status == 'cancelled') {
      throw ApiException(
        400,
        'validation_error',
        'مشروع مكتمل لا يُلغى؛ أعد فتحه أولًا',
      );
    }
    final now = DateTime.now();
    await (ctx.db.update(ctx.db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        status: Value(status),
        completedAt: Value(status == 'completed' ? now : null),
        updatedAt: Value(now),
      ),
    );
    final updated = await _getProject(ctx.db, id);
    return _ok({'data': _projectJson(updated)});
  });

  router.delete('/api/v1/projects/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getProject(ctx.db, id);
    await (ctx.db.update(ctx.db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return _noContent();
  });

  router.post('/api/v1/projects/<id>/restore', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getProject(ctx.db, id);
    await (ctx.db.update(ctx.db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        archivedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getProject(ctx.db, id);
    return _ok({'data': _projectJson(row)});
  });

  router.get('/api/v1/projects/<id>/tasks', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getProject(ctx.db, id);
    final rows =
        await (ctx.db.select(ctx.db.projectTasks)
              ..where((t) => t.projectId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    return _ok({'data': rows.map(_projectTaskJson).toList()});
  });

  router.post('/api/v1/projects/<id>/tasks', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final title = _optString(body, 'title');
    if (title == null) {
      throw ApiException(
        400,
        'validation_error',
        'عنوان البند مطلوب',
        fields: {'title': 'العنوان مطلوب'},
      );
    }
    await _getProject(ctx.db, id);
    final siblings = await (ctx.db.select(
      ctx.db.projectTasks,
    )..where((t) => t.projectId.equals(id))).get();
    final now = DateTime.now();
    final taskId = _uuid.v4();
    await ctx.db
        .into(ctx.db.projectTasks)
        .insert(
          ProjectTasksCompanion.insert(
            id: taskId,
            projectId: id,
            title: title,
            notes: Value(_optString(body, 'notes')),
            dueAt: Value(_parseDate(body['dueAt'], 'dueAt')),
            sortOrder: Value(siblings.length),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await (ctx.db.select(
      ctx.db.projectTasks,
    )..where((t) => t.id.equals(taskId))).getSingle();
    return _created({'data': _projectTaskJson(row)});
  });

  router.post('/api/v1/projects/<id>/tasks/<taskId>', (
    Request request,
    String id,
    String taskId,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final done = body['isDone'];
    if (done is! bool) {
      throw ApiException(
        400,
        'validation_error',
        'قيمة isDone يجب أن تكون منطقية',
        fields: {'isDone': 'true أو false'},
      );
    }
    final now = DateTime.now();
    await (ctx.db.update(
      ctx.db.projectTasks,
    )..where((t) => t.id.equals(taskId) & t.projectId.equals(id))).write(
      ProjectTasksCompanion(
        isDone: Value(done),
        completedAt: Value(done ? now : null),
        updatedAt: Value(now),
      ),
    );
    final row = await (ctx.db.select(
      ctx.db.projectTasks,
    )..where((t) => t.id.equals(taskId))).getSingleOrNull();
    if (row == null) {
      throw ApiException(404, 'not_found', 'بند التقدم غير موجود');
    }
    return _ok({'data': _projectTaskJson(row)});
  });

  router.get('/api/v1/projects/<id>/expenses', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getProject(ctx.db, id);
    final rows =
        await (ctx.db.select(ctx.db.projectExpenses)
              ..where((t) => t.projectId.equals(id))
              ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
            .get();
    return _ok({'data': rows.map(_projectExpenseJson).toList()});
  });

  router.post('/api/v1/projects/<id>/expenses', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final title = _optString(body, 'title');
    final amount = body['amountMinor'];
    final errors = <String, String>{};
    if (title == null) errors['title'] = 'العنوان مطلوب';
    if (amount is! int || amount <= 0) {
      errors['amountMinor'] = 'يجب أن يكون عددًا صحيحًا موجبًا';
    }
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    await _getProject(ctx.db, id);
    final expenseId = _uuid.v4();
    final now = DateTime.now();
    await ctx.db
        .into(ctx.db.projectExpenses)
        .insert(
          ProjectExpensesCompanion.insert(
            id: expenseId,
            projectId: id,
            title: title!,
            amountMinor: amount as int,
            category: Value(_optString(body, 'category') ?? 'عام'),
            invoiceId: Value(_optString(body, 'invoiceId')),
            occurredAt: _parseDate(body['occurredAt'], 'occurredAt') ?? now,
            createdAt: now,
          ),
        );
    final row = await (ctx.db.select(
      ctx.db.projectExpenses,
    )..where((t) => t.id.equals(expenseId))).getSingle();
    return _created({'data': _projectExpenseJson(row)});
  });

  router.post('/api/v1/projects/<id>/invoices', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final invoiceId = _optString(body, 'invoiceId');
    if (invoiceId == null) {
      throw ApiException(
        400,
        'validation_error',
        'معرّف الفاتورة مطلوب',
        fields: {'invoiceId': 'invoiceId مطلوب'},
      );
    }
    await _getProject(ctx.db, id);
    await _getInvoice(ctx.db, invoiceId);
    await ctx.db
        .into(ctx.db.projectInvoices)
        .insert(
          ProjectInvoicesCompanion.insert(
            id: _uuid.v4(),
            projectId: id,
            invoiceId: invoiceId,
            createdAt: DateTime.now(),
          ),
        );
    return _created({
      'data': {'projectId': id, 'invoiceId': invoiceId},
    });
  });

  router.get('/api/v1/maintenance', (Request request) async {
    _requireAuth(request, ctx);
    final archived = _boolQuery(request, 'archived');
    final q = _stringQuery(request, 'q');
    final rows = await _listMaintenance(ctx.db, archived: archived);
    return _ok({
      'data': rows
          .where(
            (r) => _matchesQuery(q, [
              r.number,
              r.device,
              r.customerName,
              r.serialNumber,
            ]),
          )
          .map(_maintenanceJson)
          .toList(),
    });
  });

  router.post('/api/v1/maintenance', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final draft = _parseMaintenance(body);
    final now = DateTime.now();
    final id = _uuid.v4();
    final countRow = await (ctx.db.selectOnly(
      ctx.db.maintenanceOrders,
    )..addColumns([ctx.db.maintenanceOrders.id.count()])).getSingle();
    final n = (countRow.read(ctx.db.maintenanceOrders.id.count()) ?? 0) + 1;
    await ctx.db
        .into(ctx.db.maintenanceOrders)
        .insert(
          MaintenanceOrdersCompanion.insert(
            id: id,
            number: 'MNT-${n.toString().padLeft(4, '0')}',
            customerId: Value(draft.customerId),
            customerName: Value(draft.customerName),
            phone: Value(draft.phone),
            device: draft.device,
            serialNumber: Value(draft.serialNumber),
            faultDescription: Value(draft.faultDescription),
            estimatedCostMinor: Value(draft.estimatedCostMinor),
            receivedAt: now,
            promisedAt: Value(draft.promisedAt),
            notes: Value(draft.notes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getMaintenance(ctx.db, id);
    return _created({'data': _maintenanceJson(row)});
  });

  router.get('/api/v1/maintenance/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    final row = await _getMaintenance(ctx.db, id);
    final summary = await _maintenanceSummary(ctx.db, id);
    return _ok({'data': _maintenanceJson(row), 'summary': summary});
  });

  router.post('/api/v1/maintenance/<id>/status', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final status = _optString(body, 'status');
    const allowed = [
      'received',
      'diagnosing',
      'inRepair',
      'ready',
      'delivered',
      'cancelled',
    ];
    if (status == null || !allowed.contains(status)) {
      throw ApiException(
        400,
        'validation_error',
        'حالة غير صالحة',
        fields: {'status': 'يجب أن تكون إحدى: ${allowed.join(', ')}'},
      );
    }
    final row = await _getMaintenance(ctx.db, id);
    if (row.status == 'delivered' && status != 'received') {
      throw ApiException(
        400,
        'validation_error',
        'طلب مُسلَّم لا يمكن تغيير حالته',
      );
    }
    if (row.status == 'cancelled' && status != 'received') {
      throw ApiException(
        400,
        'validation_error',
        'طلب ملغى لا يمكن تغيير حالته إلا إلى مستلم',
      );
    }
    final now = DateTime.now();
    await (ctx.db.update(
      ctx.db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        status: Value(status),
        completedAt: Value(
          status == 'ready'
              ? now
              : (status == 'delivered' ? (row.completedAt ?? now) : null),
        ),
        deliveredAt: Value(status == 'delivered' ? now : null),
        updatedAt: Value(now),
      ),
    );
    final updated = await _getMaintenance(ctx.db, id);
    return _ok({'data': _maintenanceJson(updated)});
  });

  router.post('/api/v1/maintenance/<id>/diagnosis', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    await _getMaintenance(ctx.db, id);
    final labor = body['laborCostMinor'];
    if (labor != null && (labor is! int || labor < 0)) {
      throw ApiException(
        400,
        'validation_error',
        'تكلفة العمالة غير صالحة',
        fields: {'laborCostMinor': 'عدد صحيح غير سالب'},
      );
    }
    await (ctx.db.update(
      ctx.db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        diagnosis: Value(_optString(body, 'diagnosis')),
        laborCostMinor: labor is int ? Value(labor) : const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getMaintenance(ctx.db, id);
    return _ok({'data': _maintenanceJson(row)});
  });

  router.post('/api/v1/maintenance/<id>/invoice', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final invoiceId = _optString(body, 'invoiceId');
    if (invoiceId == null) {
      throw ApiException(
        400,
        'validation_error',
        'معرّف الفاتورة مطلوب',
        fields: {'invoiceId': 'invoiceId مطلوب'},
      );
    }
    await _getMaintenance(ctx.db, id);
    await _getInvoice(ctx.db, invoiceId);
    await (ctx.db.update(
      ctx.db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        invoiceId: Value(invoiceId),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getMaintenance(ctx.db, id);
    return _ok({'data': _maintenanceJson(row)});
  });

  router.delete('/api/v1/maintenance/<id>', (Request request, String id) async {
    _requireAuth(request, ctx);
    await _getMaintenance(ctx.db, id);
    await (ctx.db.update(
      ctx.db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return _noContent();
  });

  router.post('/api/v1/maintenance/<id>/restore', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getMaintenance(ctx.db, id);
    await (ctx.db.update(
      ctx.db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        archivedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getMaintenance(ctx.db, id);
    return _ok({'data': _maintenanceJson(row)});
  });

  router.get('/api/v1/maintenance/<id>/parts', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getMaintenance(ctx.db, id);
    final rows =
        await (ctx.db.select(ctx.db.maintenanceParts)
              ..where((t) => t.orderId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return _ok({'data': rows.map(_maintenancePartJson).toList()});
  });

  router.post('/api/v1/maintenance/<id>/parts', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final name = _optString(body, 'name');
    final qty = body['quantityMilli'];
    final price = body['unitPriceMinor'];
    final errors = <String, String>{};
    if (name == null) errors['name'] = 'اسم القطعة مطلوب';
    if (qty is! int || qty <= 0) errors['quantityMilli'] = 'كمية غير صالحة';
    if (price is! int || price < 0) errors['unitPriceMinor'] = 'سعر غير صالح';
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    await _getMaintenance(ctx.db, id);
    final lineTotal = ((qty as int) * (price as int) + 500) ~/ 1000;
    final partId = _uuid.v4();
    final productId = _optString(body, 'productId');
    final now = DateTime.now();
    // خصم المخزون عند تسجيل القطعة داخل نفس المعاملة، مع منع
    // تجاوز الكمية المتاحة — نفس قاعدة تطبيق Flutter.
    await ctx.db.transaction(() async {
      if (productId != null) {
        final product = await (ctx.db.select(
          ctx.db.products,
        )..where((t) => t.id.equals(productId))).getSingleOrNull();
        if (product == null) {
          throw ApiException(
            400,
            'validation_error',
            'الصنف المرتبط بالقطعة غير موجود',
            fields: {'productId': 'صنف غير موجود'},
          );
        }
        if (product.stockMilli < qty) {
          throw ApiException(
            400,
            'validation_error',
            'المخزون المتاح أقل من كمية القطعة',
            fields: {'quantityMilli': 'تتجاوز المخزون المتاح'},
          );
        }
        await (ctx.db.update(
          ctx.db.products,
        )..where((t) => t.id.equals(productId))).write(
          ProductsCompanion(
            stockMilli: Value(product.stockMilli - qty),
            updatedAt: Value(now),
          ),
        );
        await ctx.db
            .into(ctx.db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                productId: productId,
                deltaMilli: -qty,
                reason: 'maintenance',
                createdAt: now,
              ),
            );
      }
      await ctx.db
          .into(ctx.db.maintenanceParts)
          .insert(
            MaintenancePartsCompanion.insert(
              id: partId,
              orderId: id,
              productId: Value(productId),
              name: name!,
              quantityMilli: qty,
              unitPriceMinor: price,
              lineTotalMinor: lineTotal,
              createdAt: now,
            ),
          );
    });
    final row = await (ctx.db.select(
      ctx.db.maintenanceParts,
    )..where((t) => t.id.equals(partId))).getSingle();
    return _created({'data': _maintenancePartJson(row)});
  });

  // ---------- المرحلة 7: قوالب وسجل مراسلات WhatsApp ----------

  router.get('/api/v1/message-templates', (Request request) async {
    _requireAuth(request, ctx);
    final showArchived = request.url.queryParameters['archived'] == 'true';
    final q = ctx.db.select(ctx.db.messageTemplates)
      ..where(
        (t) => showArchived ? t.archivedAt.isNotNull() : t.archivedAt.isNull(),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    final rows = await q.get();
    return _ok({'data': rows.map(_messageTemplateJson).toList()});
  });

  router.post('/api/v1/message-templates', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final name = _optString(body, 'name');
    final text = _optString(body, 'body');
    final errors = <String, String>{};
    if (name == null) errors['name'] = 'اسم القالب مطلوب';
    if (text == null) errors['body'] = 'نص القالب مطلوب';
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.messageTemplates)
        .insert(
          MessageTemplatesCompanion.insert(
            id: id,
            name: name!,
            body: text!,
            category: Value(_optString(body, 'category') ?? 'عام'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await _getMessageTemplate(ctx.db, id);
    return _created({'data': _messageTemplateJson(row)});
  });

  router.put('/api/v1/message-templates/<id>', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final name = _optString(body, 'name');
    final text = _optString(body, 'body');
    final errors = <String, String>{};
    if (name == null) errors['name'] = 'اسم القالب مطلوب';
    if (text == null) errors['body'] = 'نص القالب مطلوب';
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    await _getMessageTemplate(ctx.db, id);
    await (ctx.db.update(
      ctx.db.messageTemplates,
    )..where((t) => t.id.equals(id))).write(
      MessageTemplatesCompanion(
        name: Value(name!),
        body: Value(text!),
        category: Value(_optString(body, 'category') ?? 'عام'),
        updatedAt: Value(DateTime.now()),
      ),
    );
    final row = await _getMessageTemplate(ctx.db, id);
    return _ok({'data': _messageTemplateJson(row)});
  });

  router.delete('/api/v1/message-templates/<id>', (
    Request request,
    String id,
  ) async {
    _requireAuth(request, ctx);
    await _getMessageTemplate(ctx.db, id);
    await (ctx.db.update(
      ctx.db.messageTemplates,
    )..where((t) => t.id.equals(id))).write(
      MessageTemplatesCompanion(
        archivedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    return _ok({
      'data': {'id': id, 'archived': true},
    });
  });

  router.get('/api/v1/messages', (Request request) async {
    _requireAuth(request, ctx);
    final phone = _normalizePhone(request.url.queryParameters['phone']);
    final q = ctx.db.select(ctx.db.messageLog)
      ..orderBy([(t) => OrderingTerm.desc(t.sentAt)]);
    if (phone != null) {
      q.where((t) => t.recipientPhone.equals(phone));
    }
    final rows = await q.get();
    return _ok({'data': rows.map(_messageLogJson).toList()});
  });

  router.post('/api/v1/messages', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final phone = _normalizePhone(_optString(body, 'recipientPhone'));
    final text = _optString(body, 'body');
    final errors = <String, String>{};
    if (phone == null) errors['recipientPhone'] = 'رقم هاتف غير صالح';
    if (text == null) errors['body'] = 'نص الرسالة مطلوب';
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'بيانات غير صالحة',
        fields: errors,
      );
    }
    final now = DateTime.now();
    final id = _uuid.v4();
    await ctx.db
        .into(ctx.db.messageLog)
        .insert(
          MessageLogCompanion.insert(
            id: id,
            templateId: Value(_optString(body, 'templateId')),
            recipientName: Value(_optString(body, 'recipientName')),
            recipientPhone: phone!,
            body: text!,
            channel: Value(_optString(body, 'channel') ?? 'whatsapp'),
            status: Value(_optString(body, 'status') ?? 'opened'),
            referenceType: Value(_optString(body, 'referenceType')),
            referenceId: Value(_optString(body, 'referenceId')),
            sentAt: now,
            createdAt: now,
          ),
        );
    final row = await (ctx.db.select(
      ctx.db.messageLog,
    )..where((t) => t.id.equals(id))).getSingle();
    return _created({'data': _messageLogJson(row)});
  });

  // ---------- المرحلة 9: التقارير ----------

  router.get('/api/v1/reports/summary', (Request request) async {
    _requireAuth(request, ctx);
    final range = _reportRange(request);
    final summary = await _financialSummary(ctx.db, range);
    return _ok({
      'data': {'range': range, ...summary},
    });
  });

  router.get('/api/v1/reports/monthly', (Request request) async {
    _requireAuth(request, ctx);
    final monthsParam = _stringQuery(request, 'months');
    final months = int.tryParse(monthsParam) ?? 6;
    final points = await _monthlySalesPurchases(
      ctx.db,
      months: months < 1 ? 1 : (months > 24 ? 24 : months),
    );
    return _ok({'data': points});
  });

  router.get('/api/v1/reports/top-parties', (Request request) async {
    _requireAuth(request, ctx);
    final range = _reportRange(request);
    final kindRaw = _stringQuery(request, 'kind');
    final kind = kindRaw.isEmpty ? 'sale' : kindRaw;
    if (kind != 'sale' && kind != 'purchase') {
      throw ApiException(
        400,
        'validation_error',
        'نوع الطرف غير صالح',
        fields: {'kind': 'sale أو purchase'},
      );
    }
    final limitParam = _stringQuery(request, 'limit');
    final limit = int.tryParse(limitParam) ?? 10;
    final rows = await _topParties(
      ctx.db,
      range,
      sale: kind == 'sale',
      limit: limit < 1 ? 1 : (limit > 100 ? 100 : limit),
    );
    return _ok({'data': rows, 'range': range, 'kind': kind});
  });

  router.get('/api/v1/reports/low-stock', (Request request) async {
    _requireAuth(request, ctx);
    final thresholdParam = _stringQuery(request, 'thresholdMilli');
    final threshold = int.tryParse(thresholdParam) ?? 1000;
    final rows = await _lowStock(ctx.db, thresholdMilli: threshold);
    return _ok({'data': rows});
  });

  router.post('/api/v1/report-analyses', (Request request) async {
    _requireAuth(request, ctx);
    final analyzer = ctx.reportAnalyzer;
    if (analyzer == null) {
      throw ApiException(
        503,
        'ai_not_configured',
        'تحليل Gemini غير مهيأ على الخادم؛ يلزم ضبط بيانات الاعتماد الآمنة.',
      );
    }
    final body = await _readJsonObjectLimited(request, maxBytes: 16 * 1024);
    final payload = _validateReportAnalysisInput(body);
    if (!aiRequestLimit.tryAcquire()) {
      throw ApiException(
        429,
        'rate_limited',
        'تم بلوغ حد طلبات التحليل لهذا الخادم؛ حاول بعد ساعة.',
      );
    }

    late final Map<String, dynamic> rawAnalysis;
    try {
      rawAnalysis = await analyzer(payload)
          .timeout(const Duration(seconds: 50));
    } on TimeoutException {
      throw ApiException(
        504,
        'analysis_timeout',
        'انتهت مهلة تحليل التقرير؛ حاول مرة أخرى لاحقًا.',
      );
    } on ReportAnalysisGatewayException catch (error) {
      if (error.statusCode == 503) {
        throw ApiException(
          503,
          'ai_not_configured',
          'لم يضبط مسؤول الخادم مفتاح Gemini أو تعذر تهيئة الخدمة.',
        );
      }
      if (error.statusCode == 429) {
        throw ApiException(
          429,
          'rate_limited',
          'محرك التحليل مشغول؛ حاول مرة أخرى بعد قليل.',
        );
      }
      throw ApiException(
        502,
        'analysis_unavailable',
        'تعذر الاتصال بخدمة Gemini؛ حاول مرة أخرى لاحقًا.',
      );
    } catch (_) {
      throw ApiException(
        502,
        'analysis_unavailable',
        'تعذر الاتصال بخدمة Gemini؛ حاول مرة أخرى لاحقًا.',
      );
    }
    final analysis = _validateReportAnalysisOutput(rawAnalysis);
    return _ok({
      'data': {
        'range': payload['range'],
        'analysis': analysis,
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      },
    }).change(headers: {'cache-control': 'no-store'});
  });

  router.post('/api/v1/diagnostics/analyze', (Request request) async {
    _requireAuth(request, ctx);
    final analyzer = ctx.diagnosticAnalyzer;
    if (analyzer == null) {
      throw ApiException(
        503,
        'ai_not_configured',
        'تحليل التشخيص باستخدام Gemini غير مهيأ على الخادم.',
      );
    }
    final body = await _readJsonObjectLimited(
      request,
      maxBytes: 4 * 1024,
      context: 'التشخيص',
    );
    final payload = _validateDiagnosticAnalysisInput(body);
    if (!aiRequestLimit.tryAcquire()) {
      throw ApiException(
        429,
        'rate_limited',
        'تم بلوغ حد طلبات تحليل Gemini لهذا الخادم؛ حاول لاحقًا.',
      );
    }

    late final Map<String, dynamic> rawAnalysis;
    try {
      rawAnalysis = await analyzer(payload)
          .timeout(const Duration(seconds: 50));
    } on TimeoutException {
      throw ApiException(
        504,
        'analysis_timeout',
        'انتهت مهلة تحليل التشخيص؛ حاول مرة أخرى لاحقًا.',
      );
    } on ReportAnalysisGatewayException catch (error) {
      if (error.statusCode == 503) {
        throw ApiException(
          503,
          'ai_not_configured',
          'لم يضبط مسؤول الخادم مفتاح Gemini أو تعذر تهيئة الخدمة.',
        );
      }
      if (error.statusCode == 429) {
        throw ApiException(
          429,
          'rate_limited',
          'محرك التحليل مشغول؛ حاول مرة أخرى بعد قليل.',
        );
      }
      throw ApiException(
        502,
        'analysis_unavailable',
        'تعذر الاتصال بخدمة Gemini؛ حاول مرة أخرى لاحقًا.',
      );
    } catch (_) {
      throw ApiException(
        502,
        'analysis_unavailable',
        'تعذر الاتصال بخدمة Gemini؛ حاول مرة أخرى لاحقًا.',
      );
    }
    final analysis = _validateDiagnosticAnalysisOutput(rawAnalysis);
    return _ok({'data': analysis})
        .change(headers: {'cache-control': 'no-store'});
  });

  // ---------- المرحلة 8: النسخ الاحتياطي والمزامنة والأمان ----------

  router.get('/api/v1/auth/check', (Request request) async {
    _requireAuth(request, ctx);
    return _ok({
      'data': {'authenticated': true},
    });
  });

  router.get('/api/v1/sync/status', (Request request) async {
    _requireAuth(request, ctx);
    final status = await ctx.db.transaction(() async {
      final counts = await _backupTableCounts(ctx.db);
      return (
        counts: counts,
        total: counts.values.fold<int>(0, (a, b) => a + b),
        revision: await ctx.db.syncRevision(),
      );
    });
    return _ok({
      'data': {
        'schemaVersion': 6,
        'revision': status.revision,
        'tables': status.counts,
        'totalRows': status.total,
        'serverTime': DateTime.now().toUtc().toIso8601String(),
      },
    });
  });

  router.get('/api/v1/backup/export', (Request request) async {
    _requireAuth(request, ctx);
    late final Map<String, dynamic> backup;
    late final int revision;
    await ctx.db.transaction(() async {
      backup = await _exportBackup(ctx.db);
      revision = await ctx.db.syncRevision();
    });
    return _ok({'data': backup, 'serverRevision': revision});
  });

  router.post('/api/v1/backup/import', (Request request) async {
    _requireAuth(request, ctx);
    final body = await _readJsonObject(request);
    final errors = _validateBackup(body);
    if (errors.isNotEmpty) {
      throw ApiException(
        400,
        'validation_error',
        'نسخة غير صالحة: ${errors.join('، ')}',
        fields: {'backup': errors.join('، ')},
      );
    }
    final baseRevision = body['baseRevision'];
    if (baseRevision is! int || baseRevision < 0) {
      throw ApiException(
        428,
        'sync_revision_required',
        'يلزم إرسال إصدار الخادم الذي بُنيت عليه النسخة.',
        fields: {'baseRevision': 'قيمة صحيحة غير سالبة مطلوبة'},
      );
    }
    final result = await _importBackup(
      ctx.db,
      body,
      baseRevision: baseRevision,
    );
    return _ok({
      'data': {
        'imported': result.imported,
        'serverRevision': result.serverRevision,
      },
    });
  });

  return (request) async {
    if (request.method.toUpperCase() == 'OPTIONS') {
      return _corsPreflight(request, ctx.allowedOrigins);
    }
    late final Response response;
    try {
      final routed = await router.call(request);
      response = routed.statusCode == 404
          ? _errorJson(
              404,
              'not_found',
              'المسار غير موجود: ${request.method} ${request.url.path}',
            )
          : routed;
    } on ApiException catch (e) {
      response = _errorFrom(e);
    } catch (e, stack) {
      // تسجيل السبب الفعلي في سجل الخادم لسهولة التشخيص في الإنتاج.
      // ignore: avoid_print
      print('خطأ داخلي: $e\n$stack');
      response = _errorJson(500, 'internal_error', 'خطأ داخلي في الخادم');
    }
    return _applyCors(request, response, ctx.allowedOrigins);
  };
}

// ---------- المشاريع والصيانة: تحليل ووصول وتنسيق ----------

class _ProjectDraft {
  _ProjectDraft({
    required this.name,
    this.code,
    this.customerId,
    this.customerName,
    this.location,
    this.description,
    required this.budgetMinor,
    this.startAt,
    this.dueAt,
  });
  final String name;
  final String? code;
  final String? customerId;
  final String? customerName;
  final String? location;
  final String? description;
  final int budgetMinor;
  final DateTime? startAt;
  final DateTime? dueAt;
}

class _MaintenanceDraft {
  _MaintenanceDraft({
    this.customerId,
    this.customerName,
    this.phone,
    required this.device,
    this.serialNumber,
    this.faultDescription,
    required this.estimatedCostMinor,
    this.promisedAt,
    this.notes,
  });
  final String? customerId;
  final String? customerName;
  final String? phone;
  final String device;
  final String? serialNumber;
  final String? faultDescription;
  final int estimatedCostMinor;
  final DateTime? promisedAt;
  final String? notes;
}

DateTime? _parseDate(dynamic raw, String key) {
  if (raw == null) return null;
  if (raw is! String) {
    throw ApiException(
      400,
      'validation_error',
      'تاريخ غير صالح',
      fields: {key: 'صيغة تاريخ ISO مطلوبة'},
    );
  }
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) {
    throw ApiException(
      400,
      'validation_error',
      'تاريخ غير صالح',
      fields: {key: 'صيغة تاريخ ISO مطلوبة'},
    );
  }
  return parsed;
}

_ProjectDraft _parseProject(Map<String, dynamic> body) {
  final errors = <String, String>{};
  final name = _optString(body, 'name');
  if (name == null) errors['name'] = 'اسم المشروع مطلوب';
  var budget = 0;
  final rawBudget = body['budgetMinor'];
  if (rawBudget != null) {
    if (rawBudget is int && rawBudget >= 0) {
      budget = rawBudget;
    } else {
      errors['budgetMinor'] = 'يجب أن يكون عددًا صحيحًا غير سالب';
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
  return _ProjectDraft(
    name: name!,
    code: _optString(body, 'code'),
    customerId: _optString(body, 'customerId'),
    customerName: _optString(body, 'customerName'),
    location: _optString(body, 'location'),
    description: _optString(body, 'description'),
    budgetMinor: budget,
    startAt: _parseDate(body['startAt'], 'startAt'),
    dueAt: _parseDate(body['dueAt'], 'dueAt'),
  );
}

_MaintenanceDraft _parseMaintenance(Map<String, dynamic> body) {
  final errors = <String, String>{};
  final device = _optString(body, 'device');
  if (device == null) errors['device'] = 'الجهاز مطلوب';
  var estimate = 0;
  final rawEstimate = body['estimatedCostMinor'];
  if (rawEstimate != null) {
    if (rawEstimate is int && rawEstimate >= 0) {
      estimate = rawEstimate;
    } else {
      errors['estimatedCostMinor'] = 'يجب أن يكون عددًا صحيحًا غير سالب';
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
  return _MaintenanceDraft(
    customerId: _optString(body, 'customerId'),
    customerName: _optString(body, 'customerName'),
    phone: _optString(body, 'phone'),
    device: device!,
    serialNumber: _optString(body, 'serialNumber'),
    faultDescription: _optString(body, 'faultDescription'),
    estimatedCostMinor: estimate,
    promisedAt: _parseDate(body['promisedAt'], 'promisedAt'),
    notes: _optString(body, 'notes'),
  );
}

Future<List<Project>> _listProjects(ApiDatabase db, {required bool archived}) {
  final q = db.select(db.projects)
    ..where((t) => archived ? t.archivedAt.isNotNull() : t.archivedAt.isNull())
    ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
  return q.get();
}

Future<Project> _getProject(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.projects,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) throw ApiException(404, 'not_found', 'المشروع غير موجود');
  return row;
}

Future<List<MaintenanceOrder>> _listMaintenance(
  ApiDatabase db, {
  required bool archived,
}) {
  final q = db.select(db.maintenanceOrders)
    ..where((t) => archived ? t.archivedAt.isNotNull() : t.archivedAt.isNull())
    ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
  return q.get();
}

Future<MaintenanceOrder> _getMaintenance(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.maintenanceOrders,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) {
    throw ApiException(404, 'not_found', 'طلب الصيانة غير موجود');
  }
  return row;
}

Future<Map<String, dynamic>> _projectSummary(
  ApiDatabase db,
  String projectId,
) async {
  final tasks = await (db.select(
    db.projectTasks,
  )..where((t) => t.projectId.equals(projectId))).get();
  final expenses = await (db.select(
    db.projectExpenses,
  )..where((t) => t.projectId.equals(projectId))).get();
  final links = await (db.select(
    db.projectInvoices,
  )..where((t) => t.projectId.equals(projectId))).get();
  final invoiceIds = <String>{
    for (final e in expenses)
      if (e.invoiceId != null) e.invoiceId!,
    for (final l in links) l.invoiceId,
  };
  var purchase = 0;
  var sale = 0;
  var salePaid = 0;
  final validIds = <String>{};
  if (invoiceIds.isNotEmpty) {
    final invoices = await (db.select(
      db.invoices,
    )..where((t) => t.id.isIn(invoiceIds))).get();
    for (final inv in invoices) {
      if (inv.cancelledAt != null) continue;
      validIds.add(inv.id);
      if (inv.kind == 'purchase') {
        purchase += inv.totalMinor;
      } else {
        sale += inv.totalMinor;
        salePaid += inv.paidMinor;
      }
    }
  }
  var direct = 0;
  for (final e in expenses) {
    if (e.invoiceId == null || !validIds.contains(e.invoiceId)) {
      direct += e.amountMinor;
    }
  }
  final done = tasks.where((t) => t.isDone).length;
  return {
    'tasksTotal': tasks.length,
    'tasksDone': done,
    'progressPercent': tasks.isEmpty ? 0 : (done * 100) ~/ tasks.length,
    'purchaseInvoicesMinor': purchase,
    'directExpensesMinor': direct,
    'totalCostMinor': purchase + direct,
    'saleInvoicesMinor': sale,
    'salePaidMinor': salePaid,
    'marginMinor': sale - (purchase + direct),
  };
}

Future<Map<String, dynamic>> _maintenanceSummary(
  ApiDatabase db,
  String orderId,
) async {
  final order = await _getMaintenance(db, orderId);
  final parts = await (db.select(
    db.maintenanceParts,
  )..where((t) => t.orderId.equals(orderId))).get();
  var partsTotal = 0;
  for (final part in parts) {
    partsTotal += part.lineTotalMinor;
  }
  var invoiceTotal = 0;
  final invId = order.invoiceId;
  if (invId != null) {
    final inv = await (db.select(
      db.invoices,
    )..where((t) => t.id.equals(invId))).getSingleOrNull();
    if (inv != null && inv.cancelledAt == null) {
      invoiceTotal = inv.totalMinor;
    }
  }
  return {
    'partsMinor': partsTotal,
    'laborCostMinor': order.laborCostMinor,
    'totalMinor': partsTotal + order.laborCostMinor,
    'invoiceTotalMinor': invoiceTotal,
  };
}

String? _iso(DateTime? d) => d?.toUtc().toIso8601String();

Map<String, dynamic> _projectJson(Project p) => {
  'id': p.id,
  'name': p.name,
  'code': p.code,
  'customerId': p.customerId,
  'customerName': p.customerName,
  'location': p.location,
  'description': p.description,
  'status': p.status,
  'budgetMinor': p.budgetMinor,
  'startAt': _iso(p.startAt),
  'dueAt': _iso(p.dueAt),
  'completedAt': _iso(p.completedAt),
  'createdAt': _iso(p.createdAt),
  'updatedAt': _iso(p.updatedAt),
  'archivedAt': _iso(p.archivedAt),
};

Map<String, dynamic> _projectTaskJson(ProjectTask t) => {
  'id': t.id,
  'projectId': t.projectId,
  'title': t.title,
  'notes': t.notes,
  'isDone': t.isDone,
  'dueAt': _iso(t.dueAt),
  'completedAt': _iso(t.completedAt),
  'sortOrder': t.sortOrder,
};

Map<String, dynamic> _projectExpenseJson(ProjectExpense e) => {
  'id': e.id,
  'projectId': e.projectId,
  'title': e.title,
  'amountMinor': e.amountMinor,
  'category': e.category,
  'invoiceId': e.invoiceId,
  'occurredAt': _iso(e.occurredAt),
};

Map<String, dynamic> _maintenanceJson(MaintenanceOrder o) => {
  'id': o.id,
  'number': o.number,
  'customerId': o.customerId,
  'customerName': o.customerName,
  'phone': o.phone,
  'device': o.device,
  'serialNumber': o.serialNumber,
  'faultDescription': o.faultDescription,
  'diagnosis': o.diagnosis,
  'status': o.status,
  'estimatedCostMinor': o.estimatedCostMinor,
  'laborCostMinor': o.laborCostMinor,
  'receivedAt': _iso(o.receivedAt),
  'promisedAt': _iso(o.promisedAt),
  'completedAt': _iso(o.completedAt),
  'deliveredAt': _iso(o.deliveredAt),
  'invoiceId': o.invoiceId,
  'notes': o.notes,
  'createdAt': _iso(o.createdAt),
  'updatedAt': _iso(o.updatedAt),
  'archivedAt': _iso(o.archivedAt),
};

Map<String, dynamic> _maintenancePartJson(MaintenancePart part) => {
  'id': part.id,
  'orderId': part.orderId,
  'productId': part.productId,
  'name': part.name,
  'quantityMilli': part.quantityMilli,
  'unitPriceMinor': part.unitPriceMinor,
  'lineTotalMinor': part.lineTotalMinor,
};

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

Future<Map<String, dynamic>> _readJsonObjectLimited(
  Request request, {
  required int maxBytes,
  String context = 'تحليل التقرير',
}) async {
  final declared = int.tryParse(request.headers['content-length'] ?? '');
  if (declared != null && declared > maxBytes) {
    throw ApiException(
      413,
      'payload_too_large',
      'جسم $context يتجاوز الحد الأقصى.',
    );
  }
  final bytes = BytesBuilder(copy: false);
  var length = 0;
  await for (final chunk in request.read()) {
    length += chunk.length;
    if (length > maxBytes) {
      throw ApiException(
        413,
        'payload_too_large',
        'جسم $context يتجاوز الحد الأقصى.',
      );
    }
    bytes.add(chunk);
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
  } on FormatException {
    throw ApiException(400, 'validation_error', 'JSON $context غير صالح.');
  }
  if (decoded is! Map<String, dynamic>) {
    throw ApiException(
      400,
      'validation_error',
      'يجب أن يكون جسم $context كائن JSON.',
    );
  }
  return decoded;
}

Map<String, dynamic> _validateReportAnalysisInput(Map<String, dynamic> body) {
  const ranges = {
    'all',
    'today',
    'thisWeek',
    'thisMonth',
    'lastMonth',
    'thisYear',
  };
  if (body.length != 2 ||
      !body.containsKey('range') ||
      !body.containsKey('metrics') ||
      body['range'] is! String ||
      !ranges.contains(body['range'])) {
    throw ApiException(
      400,
      'validation_error',
      'نطاق التقرير أو حقوله غير صالحة.',
    );
  }
  final rawMetrics = body['metrics'];
  if (rawMetrics is! Map) {
    throw ApiException(400, 'validation_error', 'مؤشرات التقرير غير صالحة.');
  }
  final metrics = Map<String, dynamic>.from(rawMetrics);
  const countFields = {
    'salesTotalMinor',
    'salesPaidMinor',
    'purchasesTotalMinor',
    'purchasesPaidMinor',
    'salesCount',
    'purchasesCount',
    'openInvoicesCount',
    'overdueCount',
    'lowStockCount',
    'activeProjects',
    'openMaintenance',
  };
  const allowedFields = {...countFields, 'monthly'};
  const maxSafeInteger = 9007199254740991;
  if (metrics.length != allowedFields.length ||
      metrics.keys.any((key) => !allowedFields.contains(key))) {
    throw ApiException(
      400,
      'validation_error',
      'يُقبل إرسال المؤشرات الرقمية المجمعة فقط، دون أسماء أو سجلات تفصيلية.',
    );
  }
  final safeMetrics = <String, dynamic>{};
  for (final field in countFields) {
    final value = metrics[field];
    if (value is! int || value < 0 || value > maxSafeInteger) {
      throw ApiException(
        400,
        'validation_error',
        'قيمة مؤشر التقرير غير صالحة.',
      );
    }
    safeMetrics[field] = value;
  }
  final rawMonthly = metrics['monthly'];
  if (rawMonthly is! List || rawMonthly.length > 24) {
    throw ApiException(400, 'validation_error', 'سلسلة الأشهر غير صالحة.');
  }
  final monthly = <Map<String, int>>[];
  const monthFields = {'year', 'month', 'salesMinor', 'purchasesMinor'};
  for (final item in rawMonthly) {
    if (item is! Map) {
      throw ApiException(400, 'validation_error', 'نقطة شهرية غير صالحة.');
    }
    final row = Map<String, dynamic>.from(item);
    if (row.length != monthFields.length ||
        row.keys.any((key) => !monthFields.contains(key))) {
      throw ApiException(400, 'validation_error', 'حقول نقطة شهرية غير صالحة.');
    }
    final normalized = <String, int>{};
    for (final field in monthFields) {
      final value = row[field];
      if (value is! int || value < 0 || value > maxSafeInteger) {
        throw ApiException(
          400,
          'validation_error',
          'قيمة نقطة شهرية غير صالحة.',
        );
      }
      normalized[field] = value;
    }
    if (normalized['year']! < 2000 ||
        normalized['year']! > 2200 ||
        normalized['month']! < 1 ||
        normalized['month']! > 12) {
      throw ApiException(400, 'validation_error', 'تاريخ نقطة شهرية غير صالح.');
    }
    monthly.add(normalized);
  }
  safeMetrics['monthly'] = monthly;
  return {'range': body['range'], 'metrics': safeMetrics};
}

Map<String, dynamic> _validateDiagnosticAnalysisInput(
  Map<String, dynamic> body,
) {
  const componentByCode = {
    'local_db_unavailable': 'database',
    'secure_storage_unavailable': 'secure_storage',
    'api_key_missing': 'api_key',
    'server_config_unsaved': 'server_config',
    'server_url_invalid': 'server_config',
    'server_unreachable': 'server_connection',
    'server_http_error': 'server_connection',
  };
  const warningCodes = {
    'secure_storage_unavailable',
    'api_key_missing',
    'server_config_unsaved',
    'server_url_invalid',
  };
  if (body.length != 1 ||
      !body.containsKey('issues') ||
      body['issues'] is! List ||
      (body['issues'] as List).isEmpty ||
      (body['issues'] as List).length > 8) {
    throw ApiException(
      400,
      'validation_error',
      'يجب إرسال أكواد تشخيص مسموحة فقط.',
    );
  }

  final issues = <Map<String, dynamic>>[];
  for (final item in body['issues'] as List) {
    if (item is! Map) {
      throw ApiException(400, 'validation_error', 'عنصر تشخيص غير صالح.');
    }
    final row = Map<String, dynamic>.from(item);
    const allowedFields = {'component', 'code', 'severity', 'httpStatus'};
    final code = row['code'];
    final component = row['component'];
    final severity = row['severity'];
    final hasHttpStatus = row.containsKey('httpStatus');
    final httpStatus = row['httpStatus'];
    if (row.keys.any((key) => !allowedFields.contains(key)) ||
        (row.length != 3 && row.length != 4) ||
        code is! String ||
        !componentByCode.containsKey(code) ||
        component != componentByCode[code] ||
        severity != (warningCodes.contains(code) ? 'warning' : 'error') ||
        (code == 'server_http_error' &&
            (!hasHttpStatus ||
                httpStatus is! int ||
                httpStatus < 400 ||
                httpStatus > 599)) ||
        (code != 'server_http_error' && hasHttpStatus)) {
      throw ApiException(
        400,
        'validation_error',
        'أكواد التشخيص أو حقولها غير صالحة؛ النصوص الحرة غير مسموحة.',
      );
    }
    issues.add({
      'component': component,
      'code': code,
      'severity': severity,
      if (hasHttpStatus) 'httpStatus': httpStatus,
    });
  }
  return {'issues': issues};
}

Map<String, dynamic> _validateDiagnosticAnalysisOutput(
  Map<String, dynamic> output,
) {
  final summary = output['summary'];
  final rawActions = output['actions'];
  if (output.length != 2 ||
      summary is! String ||
      summary.trim().isEmpty ||
      summary.length > 360 ||
      rawActions is! List ||
      rawActions.isEmpty ||
      rawActions.length > 4) {
    throw ApiException(
      502,
      'invalid_analysis_response',
      'أعاد محرك التحليل نتيجة لا تطابق الصيغة المطلوبة.',
    );
  }
  const priorities = {'low', 'medium', 'high'};
  final actions = <Map<String, dynamic>>[];
  for (final item in rawActions) {
    if (item is! Map) {
      throw ApiException(
        502,
        'invalid_analysis_response',
        'خطوة تحليل تشخيص غير صالحة.',
      );
    }
    final row = Map<String, dynamic>.from(item);
    final step = row['step'];
    final priority = row['priority'];
    if (row.length != 2 ||
        row.keys.any((key) => !const {'step', 'priority'}.contains(key)) ||
        step is! String ||
        step.trim().isEmpty ||
        step.length > 180 ||
        priority is! String ||
        !priorities.contains(priority)) {
      throw ApiException(
        502,
        'invalid_analysis_response',
        'حقول خطوة تحليل التشخيص غير صالحة.',
      );
    }
    actions.add({'step': step, 'priority': priority});
  }
  return {'summary': summary, 'actions': actions};
}

Map<String, dynamic> _validateReportAnalysisOutput(
  Map<String, dynamic> output,
) {
  if (output.length != 2 ||
      output['summary'] is! String ||
      (output['summary'] as String).trim().isEmpty ||
      (output['summary'] as String).length > 320 ||
      output['insights'] is! List ||
      (output['insights'] as List).length > 4) {
    throw ApiException(
      502,
      'invalid_analysis_response',
      'أعاد محرك التحليل نتيجة لا تطابق الصيغة المطلوبة.',
    );
  }
  const insightFields = {'title', 'evidence', 'recommendation', 'priority'};
  const priorities = {'low', 'medium', 'high'};
  final insights = <Map<String, dynamic>>[];
  for (final item in output['insights'] as List) {
    if (item is! Map) {
      throw ApiException(
        502,
        'invalid_analysis_response',
        'ملاحظة تحليل غير صالحة.',
      );
    }
    final row = Map<String, dynamic>.from(item);
    final title = row['title'];
    final evidence = row['evidence'];
    final recommendation = row['recommendation'];
    final priority = row['priority'];
    if (row.length != insightFields.length ||
        row.keys.any((key) => !insightFields.contains(key)) ||
        title is! String ||
        title.isEmpty ||
        title.length > 60 ||
        evidence is! String ||
        evidence.isEmpty ||
        evidence.length > 160 ||
        recommendation is! String ||
        recommendation.isEmpty ||
        recommendation.length > 180 ||
        priority is! String ||
        !priorities.contains(priority)) {
      throw ApiException(
        502,
        'invalid_analysis_response',
        'ملاحظة تحليل غير صالحة.',
      );
    }
    insights.add({
      'title': title,
      'evidence': evidence,
      'recommendation': recommendation,
      'priority': priority,
    });
  }
  return {'summary': output['summary'], 'insights': insights};
}

Future<Map<String, dynamic>> _readJsonObject(Request request) async {
  // حد أمان: رفض الأجسام الضخمة قبل فك الترميز (10MB كحد أقصى).
  final declared = int.tryParse(request.headers['content-length'] ?? '');
  if (declared != null && declared > 10 * 1024 * 1024) {
    throw ApiException(
      413,
      'payload_too_large',
      'جسم الطلب يتجاوز الحد الأقصى (10MB)',
      fields: {},
    );
  }
  final raw = await request.readAsString();
  if (raw.length > 10 * 1024 * 1024) {
    throw ApiException(
      413,
      'payload_too_large',
      'جسم الطلب يتجاوز الحد الأقصى (10MB)',
      fields: {},
    );
  }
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
      if (q is! int || q <= 0) {
        errors['items[$i].quantityMilli'] = 'كمية غير صالحة';
      }
      if (p is! int || p < 0) {
        errors['items[$i].unitPriceMinor'] = 'سعر غير صالح';
      }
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
  if (errors.isNotEmpty) {
    throw ApiException(
      400,
      'validation_error',
      'بيانات غير صالحة',
      fields: errors,
    );
  }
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

Response _applyCors(
  Request request,
  Response response,
  Set<String> allowedOrigins,
) {
  final origin = request.headers['origin'];
  if (origin == null || origin.isEmpty) return response;
  if (!allowedOrigins.contains('*') && !allowedOrigins.contains(origin)) {
    return response;
  }
  final headers = Map<String, String>.from(response.headers);
  headers['access-control-allow-origin'] = allowedOrigins.contains('*')
      ? '*'
      : origin;
  headers['vary'] = headers.containsKey('vary')
      ? '${headers['vary']}, Origin'
      : 'Origin';
  return response.change(headers: headers);
}

Response _corsPreflight(Request request, Set<String> allowedOrigins) {
  final origin = request.headers['origin'];
  if (origin == null || origin.isEmpty) return Response(204);
  if (!allowedOrigins.contains('*') && !allowedOrigins.contains(origin)) {
    return _errorJson(403, 'cors_origin_denied', 'مصدر الطلب غير مسموح.');
  }
  const supportedMethods = {'GET', 'POST', 'PUT', 'PATCH', 'DELETE'};
  final requestedMethod = request.headers['access-control-request-method']
      ?.toUpperCase();
  if (requestedMethod != null && !supportedMethods.contains(requestedMethod)) {
    return _errorJson(403, 'cors_method_denied', 'طريقة الطلب غير مسموحة.');
  }
  final headers = <String, String>{
    'access-control-allow-origin': allowedOrigins.contains('*') ? '*' : origin,
    'access-control-allow-methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'access-control-allow-headers': 'content-type, authorization, x-api-key',
    'access-control-max-age': '600',
    'vary': 'Origin',
  };
  return Response(204, headers: headers);
}

// ---------- المحاسبة: دوال مساعدة ----------

Future<void> _ensureAccounts(ApiDatabase db) async {
  final existing = await db.select(db.accounts).get();
  final codes = existing.map((a) => a.code).toSet();
  final now = DateTime.now();
  for (final (code, name, type) in _Acct.defaults) {
    if (codes.contains(code)) continue;
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: _uuid.v4(),
            code: code,
            name: name,
            type: type,
            isSystem: const Value(true),
            createdAt: now,
          ),
        );
  }
}

Future<String> _accountIdByCode(ApiDatabase db, String code) async {
  final row = await (db.select(
    db.accounts,
  )..where((t) => t.code.equals(code))).getSingleOrNull();
  if (row == null) {
    throw ApiException(
      500,
      'internal_error',
      'الحساب النظامي غير موجود: $code',
    );
  }
  return row.id;
}

Future<List<JournalLine>> _entryLines(ApiDatabase db, String entryId) =>
    (db.select(db.journalLines)..where((t) => t.entryId.equals(entryId))).get();

/// إنشاء قيد متوازن من بنود (كود الحساب، مدين، دائن). تعيد معرّف القيد.
Future<String> _createEntry(
  ApiDatabase db, {
  required String kind,
  required String reference,
  String? description,
  String? partyId,
  String? partyKind,
  String? invoiceId,
  String? reversalOfId,
  DateTime? occurredAt,
  required List<(String, int, int)> lines,
}) async {
  final clean = lines.where((l) => l.$2 > 0 || l.$3 > 0).toList();
  if (clean.isEmpty) {
    throw ApiException(
      400,
      'validation_error',
      'القيد يحتاج بنودًا بمبالغ موجبة',
    );
  }
  final debits = clean.fold<int>(0, (s, l) => s + l.$2);
  final credits = clean.fold<int>(0, (s, l) => s + l.$3);
  if (debits != credits) {
    throw ApiException(
      500,
      'internal_error',
      'قيد غير متوازن: $debits ≠ $credits',
    );
  }
  final now = DateTime.now();
  final entryId = _uuid.v4();
  // ذرّية: القيد وبنوده تُحفظ معًا أو لا تُحفظ.
  await db.transaction(() async {
    await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            id: entryId,
            kind: kind,
            reference: reference,
            description: Value(description),
            partyId: Value(partyId),
            partyKind: Value(partyKind),
            invoiceId: Value(invoiceId),
            reversalOfId: Value(reversalOfId),
            occurredAt: occurredAt ?? now,
            createdAt: now,
          ),
        );
    for (final (code, debit, credit) in clean) {
      final accountId = await _accountIdByCode(db, code);
      await db
          .into(db.journalLines)
          .insert(
            JournalLinesCompanion.insert(
              id: _uuid.v4(),
              entryId: entryId,
              accountId: accountId,
              debitMinor: Value(debit),
              creditMinor: Value(credit),
            ),
          );
    }
  });
  return entryId;
}

Future<void> _reverseEntry(ApiDatabase db, String entryId) async {
  final original = await (db.select(
    db.journalEntries,
  )..where((t) => t.id.equals(entryId))).getSingleOrNull();
  if (original == null) return;
  final already = await (db.select(
    db.journalEntries,
  )..where((t) => t.reversalOfId.equals(entryId))).getSingleOrNull();
  if (already != null) return;
  final lines = await _entryLines(db, entryId);
  if (lines.isEmpty) return;
  final accounts = await db.select(db.accounts).get();
  final byId = {for (final a in accounts) a.id: a};
  await _createEntry(
    db,
    kind: 'reversal',
    reference: '${original.reference} — عكسي',
    description: 'عكس القيد ${original.reference}',
    partyId: original.partyId,
    partyKind: original.partyKind,
    invoiceId: original.invoiceId,
    reversalOfId: entryId,
    lines: [
      for (final l in lines)
        (byId[l.accountId]!.code, l.creditMinor, l.debitMinor),
    ],
  );
}

Future<String> _insertCash(
  ApiDatabase db, {
  required String direction,
  required int amountMinor,
  String category = 'عام',
  String? description,
  String? partyId,
  String? partyName,
  String? invoiceId,
  String? journalEntryId,
  DateTime? occurredAt,
}) async {
  final now = DateTime.now();
  final id = _uuid.v4();
  await db
      .into(db.cashMovements)
      .insert(
        CashMovementsCompanion.insert(
          id: id,
          direction: direction,
          amountMinor: amountMinor,
          category: Value(category),
          description: Value(description),
          partyId: Value(partyId),
          partyName: Value(partyName),
          invoiceId: Value(invoiceId),
          journalEntryId: Value(journalEntryId),
          occurredAt: occurredAt ?? now,
          createdAt: now,
        ),
      );
  return id;
}

/// قيد رصيد افتتاحي لطرف مقابل رأس المال. السالب يُعكس الاتجاه.
Future<void> _postOpeningBalance(
  ApiDatabase db, {
  required String partyId,
  required String partyName,
  required String partyKind,
  required int balanceMinor,
}) async {
  if (balanceMinor == 0) return;
  final isSale = partyKind == 'sale';
  final amount = balanceMinor.abs();
  final positive = balanceMinor > 0;
  final partyCode = isSale ? _Acct.receivables : _Acct.payables;
  final partyDebit = isSale == positive;
  await _createEntry(
    db,
    kind: 'opening_balance',
    reference: 'رصيد افتتاحي — $partyName',
    description: 'رصيد افتتاحي',
    partyId: partyId,
    partyKind: partyKind,
    lines: [
      (partyCode, partyDebit ? amount : 0, partyDebit ? 0 : amount),
      (_Acct.openingEquity, partyDebit ? 0 : amount, partyDebit ? amount : 0),
    ],
  );
}

Future<void> _syncOpeningBalance(
  ApiDatabase db, {
  required String partyId,
  required String partyName,
  required String partyKind,
  required int oldBalanceMinor,
  required int newBalanceMinor,
}) async {
  final delta = newBalanceMinor - oldBalanceMinor;
  if (delta == 0) return;
  await _postOpeningBalance(
    db,
    partyId: partyId,
    partyName: partyName,
    partyKind: partyKind,
    balanceMinor: delta,
  );
}

Future<String> _postInvoiceEntry(
  ApiDatabase db, {
  required Invoice invoice,
  required int netMinor,
  required int taxMinor,
  DateTime? occurredAt,
}) async {
  final isSale = invoice.kind == 'sale';
  final lines = <(String, int, int)>[];
  if (isSale) {
    if (invoice.paidMinor > 0) lines.add((_Acct.cash, invoice.paidMinor, 0));
    final remaining = invoice.totalMinor - invoice.paidMinor;
    if (remaining > 0) lines.add((_Acct.receivables, remaining, 0));
    if (netMinor > 0) lines.add((_Acct.revenue, 0, netMinor));
    if (taxMinor > 0) lines.add((_Acct.taxPayable, 0, taxMinor));
  } else {
    if (netMinor > 0) lines.add((_Acct.inventory, netMinor, 0));
    if (taxMinor > 0) lines.add((_Acct.taxPayable, taxMinor, 0));
    if (invoice.paidMinor > 0) lines.add((_Acct.cash, 0, invoice.paidMinor));
    final remaining = invoice.totalMinor - invoice.paidMinor;
    if (remaining > 0) lines.add((_Acct.payables, 0, remaining));
  }
  return _createEntry(
    db,
    kind: isSale ? 'sale_invoice' : 'purchase_invoice',
    reference: invoice.number,
    description: isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',
    partyId: invoice.partyId,
    partyKind: invoice.kind,
    invoiceId: invoice.id,
    occurredAt: occurredAt ?? invoice.issuedAt,
    lines: lines,
  );
}

Future<String> _postPaymentEntry(
  ApiDatabase db, {
  required Invoice invoice,
  required int amountMinor,
  DateTime? occurredAt,
}) async {
  final isSale = invoice.kind == 'sale';
  return _createEntry(
    db,
    kind: isSale ? 'payment_in' : 'payment_out',
    reference: 'دفعة ${invoice.number}',
    description: isSale ? 'قبض من عميل' : 'دفع لمورد',
    partyId: invoice.partyId,
    partyKind: invoice.kind,
    invoiceId: invoice.id,
    occurredAt: occurredAt ?? DateTime.now(),
    lines: isSale
        ? [(_Acct.cash, amountMinor, 0), (_Acct.receivables, 0, amountMinor)]
        : [(_Acct.payables, amountMinor, 0), (_Acct.cash, 0, amountMinor)],
  );
}

Map<String, dynamic> _accountJson(Account a) => {
  'id': a.id,
  'code': a.code,
  'name': a.name,
  'type': a.type,
  'isSystem': a.isSystem,
  'createdAt': a.createdAt.toUtc().toIso8601String(),
};

Map<String, dynamic> _entryJson(JournalEntry e, List<JournalLine> lines) => {
  'id': e.id,
  'kind': e.kind,
  'reference': e.reference,
  'description': e.description,
  'partyId': e.partyId,
  'partyKind': e.partyKind,
  'invoiceId': e.invoiceId,
  'reversalOfId': e.reversalOfId,
  'occurredAt': e.occurredAt.toUtc().toIso8601String(),
  'lines': [
    for (final l in lines)
      {
        'id': l.id,
        'accountId': l.accountId,
        'debitMinor': l.debitMinor,
        'creditMinor': l.creditMinor,
        'memo': l.memo,
      },
  ],
};

Map<String, dynamic> _cashJson(CashMovement c) => {
  'id': c.id,
  'direction': c.direction,
  'amountMinor': c.amountMinor,
  'category': c.category,
  'description': c.description,
  'partyId': c.partyId,
  'partyName': c.partyName,
  'invoiceId': c.invoiceId,
  'journalEntryId': c.journalEntryId,
  'occurredAt': c.occurredAt.toUtc().toIso8601String(),
  'createdAt': c.createdAt.toUtc().toIso8601String(),
};

/// تنقية رقم هاتف إلى صيغة دولية (967 افتراضيًا) — نفس قاعدة التطبيق.
String? _normalizePhone(String? raw) {
  if (raw == null) return null;
  var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return null;
  if (digits.startsWith('+')) {
    digits = digits.substring(1);
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0')) {
    digits = '967${digits.substring(1)}';
  }
  if (digits.length < 9 || digits.length > 15) return null;
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return null;
  return digits;
}

Future<MessageTemplate> _getMessageTemplate(ApiDatabase db, String id) async {
  final row = await (db.select(
    db.messageTemplates,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) {
    throw ApiException(404, 'not_found', 'قالب الرسالة غير موجود');
  }
  return row;
}

Map<String, dynamic> _messageTemplateJson(MessageTemplate t) => {
  'id': t.id,
  'name': t.name,
  'body': t.body,
  'category': t.category,
  'createdAt': t.createdAt.toUtc().toIso8601String(),
  'updatedAt': t.updatedAt.toUtc().toIso8601String(),
  'archivedAt': t.archivedAt?.toUtc().toIso8601String(),
};

Map<String, dynamic> _messageLogJson(MessageLogData m) => {
  'id': m.id,
  'templateId': m.templateId,
  'recipientName': m.recipientName,
  'recipientPhone': m.recipientPhone,
  'body': m.body,
  'channel': m.channel,
  'status': m.status,
  'referenceType': m.referenceType,
  'referenceId': m.referenceId,
  'sentAt': m.sentAt.toUtc().toIso8601String(),
  'createdAt': m.createdAt.toUtc().toIso8601String(),
};

// ---------- المرحلة 8: النسخ الاحتياطي (نفس صيغة تطبيق Flutter) ----------

const _backupFormat = 'modern-tech-erp-backup';
const _backupVersion = 1;
const _backupTables = <String>[
  'customers',
  'suppliers',
  'products',
  'accounts',
  'invoices',
  'invoice_items',
  'stock_movements',
  'journal_entries',
  'journal_lines',
  'cash_movements',
  'projects',
  'project_tasks',
  'project_expenses',
  'project_invoices',
  'maintenance_orders',
  'maintenance_parts',
  'message_templates',
  'message_log',
];

/// الأعمدة المسموحة لكل جدول (نفس مخطط schemaVersion 5 في التطبيق).
/// جملة الاستيراد تُبنى من هذه القائمة فقط، لا من مفاتيح النسخة.
const _backupTableColumns = <String, List<String>>{
  'customers': [
    'id',
    'name',
    'phone',
    'email',
    'address',
    'notes',
    'openingBalanceMinor',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'suppliers': [
    'id',
    'name',
    'phone',
    'email',
    'address',
    'notes',
    'openingBalanceMinor',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'products': [
    'id',
    'name',
    'sku',
    'unit',
    'salePriceMinor',
    'costPriceMinor',
    'stockMilli',
    'notes',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'accounts': ['id', 'code', 'name', 'type', 'isSystem', 'createdAt'],
  'invoices': [
    'id',
    'number',
    'kind',
    'partyId',
    'partyName',
    'issuedAt',
    'dueAt',
    'status',
    'subtotalMinor',
    'discountMinor',
    'taxMinor',
    'totalMinor',
    'paidMinor',
    'notes',
    'createdAt',
    'updatedAt',
    'cancelledAt',
  ],
  'invoice_items': [
    'id',
    'invoiceId',
    'productId',
    'name',
    'unit',
    'quantityMilli',
    'unitPriceMinor',
    'lineTotalMinor',
  ],
  'stock_movements': [
    'id',
    'productId',
    'invoiceId',
    'deltaMilli',
    'reason',
    'createdAt',
  ],
  'journal_entries': [
    'id',
    'kind',
    'reference',
    'description',
    'partyId',
    'partyKind',
    'invoiceId',
    'reversalOfId',
    'occurredAt',
    'createdAt',
  ],
  'journal_lines': [
    'id',
    'entryId',
    'accountId',
    'debitMinor',
    'creditMinor',
    'memo',
  ],
  'cash_movements': [
    'id',
    'direction',
    'amountMinor',
    'category',
    'description',
    'partyId',
    'partyName',
    'invoiceId',
    'journalEntryId',
    'occurredAt',
    'createdAt',
  ],
  'projects': [
    'id',
    'name',
    'code',
    'customerId',
    'customerName',
    'location',
    'description',
    'status',
    'budgetMinor',
    'startAt',
    'dueAt',
    'completedAt',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'project_tasks': [
    'id',
    'projectId',
    'title',
    'notes',
    'isDone',
    'dueAt',
    'completedAt',
    'sortOrder',
    'createdAt',
    'updatedAt',
  ],
  'project_expenses': [
    'id',
    'projectId',
    'title',
    'amountMinor',
    'category',
    'invoiceId',
    'occurredAt',
    'createdAt',
  ],
  'project_invoices': ['id', 'projectId', 'invoiceId', 'createdAt'],
  'maintenance_orders': [
    'id',
    'number',
    'customerId',
    'customerName',
    'phone',
    'device',
    'serialNumber',
    'faultDescription',
    'diagnosis',
    'status',
    'estimatedCostMinor',
    'laborCostMinor',
    'receivedAt',
    'promisedAt',
    'completedAt',
    'deliveredAt',
    'invoiceId',
    'notes',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'maintenance_parts': [
    'id',
    'orderId',
    'productId',
    'name',
    'quantityMilli',
    'unitPriceMinor',
    'lineTotalMinor',
    'createdAt',
  ],
  'message_templates': [
    'id',
    'name',
    'body',
    'category',
    'createdAt',
    'updatedAt',
    'archivedAt',
  ],
  'message_log': [
    'id',
    'templateId',
    'recipientName',
    'recipientPhone',
    'body',
    'channel',
    'status',
    'referenceType',
    'referenceId',
    'sentAt',
    'createdAt',
  ],
};

dynamic _backupJsonValue(dynamic value) {
  if (value == null || value is int || value is String || value is double) {
    return value;
  }
  if (value is bool) return value ? 1 : 0;
  return value.toString();
}

/// تحويل اسم عمود SQLite (snake_case) إلى اسم Drift (camelCase).
/// مخرجات SQLite الخام تستخدم snake_case؛ صيغة النسخة الموحدة
/// تستخدم أسماء Drift حتى تتطابق مع القوائم المسموحة في الطرفين.
String _backupCamelColumn(String snake) {
  final parts = snake.split('_');
  if (parts.length == 1) return snake;
  final buf = StringBuffer(parts.first);
  for (final p in parts.skip(1)) {
    if (p.isEmpty) continue;
    buf.write(p[0].toUpperCase());
    buf.write(p.substring(1));
  }
  return buf.toString();
}

/// تحويل اسم عمود Drift (camelCase) إلى اسم SQLite (snake_case).
String _backupSnakeColumn(String camel) {
  final buf = StringBuffer();
  for (var i = 0; i < camel.length; i++) {
    final ch = camel[i];
    final code = ch.codeUnitAt(0);
    if (code >= 65 && code <= 90 && i > 0) {
      buf.write('_');
      buf.write(ch.toLowerCase());
    } else {
      buf.write(ch);
    }
  }
  return buf.toString();
}

Future<Map<String, dynamic>> _exportBackup(ApiDatabase db) async {
  final tables = <String, dynamic>{};
  for (final name in _backupTables) {
    final rows = await db.customSelect('SELECT * FROM $name').get();
    tables[name] = [
      for (final row in rows)
        row.data.map(
          (k, v) => MapEntry(_backupCamelColumn(k), _backupJsonValue(v)),
        ),
    ];
  }
  return {
    'format': _backupFormat,
    'formatVersion': _backupVersion,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'tables': tables,
  };
}

Future<Map<String, int>> _backupTableCounts(ApiDatabase db) async {
  final counts = <String, int>{};
  for (final name in _backupTables) {
    final rows = await db.customSelect('SELECT COUNT(*) AS c FROM $name').get();
    counts[name] = (rows.first.data['c'] as num?)?.toInt() ?? 0;
  }
  return counts;
}

List<String> _validateBackup(Map<String, dynamic> backup) {
  final errors = <String>[];
  if (backup['format'] != _backupFormat) {
    errors.add('صيغة النسخة غير معروفة');
    return errors;
  }
  if (backup['formatVersion'] != _backupVersion) {
    errors.add('إصدار النسخة غير مدعوم');
    return errors;
  }
  final tables = backup['tables'];
  if (tables is! Map) {
    errors.add('قسم الجداول مفقود');
    return errors;
  }
  for (final key in tables.keys) {
    if (!_backupTables.contains(key.toString())) {
      errors.add('جدول غير معروف في النسخة: $key');
    }
  }
  for (final name in _backupTables) {
    final rows = tables[name];
    if (rows == null) {
      errors.add('جدول مفقود: $name');
      continue;
    }
    if (rows is! List) {
      errors.add('جدول غير صالح: $name');
      continue;
    }
    final allowed = _backupTableColumns[name]!.toSet();
    for (final row in rows) {
      if (row is! Map) {
        errors.add('صف غير صالح في $name');
        continue;
      }
      final id = row['id'];
      if (id is! String || id.isEmpty) {
        errors.add('صف بلا معرف صالح في $name');
      }
      row.forEach((key, value) {
        final column = key.toString();
        // تُقبل صيغة النسخة الموحدة (camelCase) وصيغة SQLite الخام
        // القديمة (snake_case) من النسخ المصدّرة قبل هذا الإصلاح.
        if (!allowed.contains(column) &&
            !allowed.contains(_backupCamelColumn(column))) {
          errors.add('عمود غير معروف: $name.$column');
          return;
        }
        if (value is Map || value is List) {
          errors.add('قيمة مركبة غير مسموحة في $name.$column');
        }
      });
    }
  }
  return errors;
}

Future<({int imported, int serverRevision})> _importBackup(
  ApiDatabase db,
  Map<String, dynamic> backup, {
  required int baseRevision,
}) async {
  final tables = backup['tables'] as Map;
  var imported = 0;
  late final int serverRevision;
  await db.transaction(() async {
    final currentRevision = await db.syncRevision();
    if (currentRevision != baseRevision) {
      throw ApiException(
        409,
        'sync_conflict',
        'تغيرت بيانات الخادم منذ آخر مزامنة؛ لم تُطبق النسخة لتجنب استبدال تغييرات أحدث.',
        fields: {'serverRevision': '$currentRevision'},
      );
    }
    for (final name in _backupTables) {
      final rows = tables[name] as List;
      for (final raw in rows) {
        // تطبيع مفاتيح النسخة إلى أسماء Drift الموحدة أولًا.
        final row = (raw as Map).map(
          (k, v) => MapEntry(_backupCamelColumn(k.toString()), v),
        );
        // الأعمدة من القائمة المسموحة فقط وبالترتيب الثابت، لا من النسخة.
        final columns = [
          for (final c in _backupTableColumns[name]!)
            if (row.containsKey(c)) c,
        ];
        final placeholders = columns.map((_) => '?').join(', ');
        final values = [
          for (final c in columns)
            row[c] is bool ? (row[c] as bool ? 1 : 0) : row[c],
        ];
        final sqlColumns = columns.map(_backupSnakeColumn).join(', ');
        final updates = columns
            .where((c) => c != 'id')
            .map(
              (c) =>
                  '${_backupSnakeColumn(c)}=excluded.${_backupSnakeColumn(c)}',
            )
            .join(', ');
        // صف فيه id فقط: لا شيء لتحديثه عند التعارض.
        final conflict = updates.isEmpty
            ? 'ON CONFLICT(id) DO NOTHING'
            : 'ON CONFLICT(id) DO UPDATE SET $updates';
        await db.customStatement(
          'INSERT INTO $name ($sqlColumns) '
          'VALUES ($placeholders) $conflict',
          values,
        );
        imported++;
      }
    }
    serverRevision = await db.syncRevision();
  });
  return (imported: imported, serverRevision: serverRevision);
}

// ---------- المرحلة 9: التقارير (نفس منطق مستودع تطبيق Flutter) ----------

/// اسم الفترة من معامل `range` مع قيمة افتراضية هذا الشهر.
String _reportRange(Request request) {
  final rawParam = _stringQuery(request, 'range');
  final raw = rawParam.isEmpty ? 'thisMonth' : rawParam;
  const allowed = [
    'all',
    'today',
    'thisWeek',
    'thisMonth',
    'lastMonth',
    'thisYear',
  ];
  return allowed.contains(raw) ? raw : 'thisMonth';
}

/// حدود الفترة شاملة الطرفين كفاصل نصف مفتوح [from, to).
({DateTime? from, DateTime? to}) _rangeBounds(String range) {
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return switch (range) {
    'all' => (from: null, to: null),
    'today' => (from: today, to: today.add(const Duration(days: 1))),
    'thisWeek' => (
      from: today.subtract(Duration(days: n.weekday - 1)),
      to: today.add(const Duration(days: 1)),
    ),
    'lastMonth' => (
      from: DateTime(n.year, n.month - 1, 1),
      to: DateTime(n.year, n.month, 1),
    ),
    'thisYear' => (
      from: DateTime(n.year, 1, 1),
      to: DateTime(n.year + 1, 1, 1),
    ),
    _ => (
      from: DateTime(n.year, n.month, 1),
      to: DateTime(n.year, n.month + 1, 1),
    ),
  };
}

/// فواتير غير ملغاة داخل الفترة.
Future<List<Invoice>> _reportInvoices(ApiDatabase db, String range) async {
  final bounds = _rangeBounds(range);
  final rows = await (db.select(
    db.invoices,
  )..orderBy([(t) => OrderingTerm.asc(t.issuedAt)])).get();
  return rows.where((r) {
    if (r.cancelledAt != null) return false;
    if (bounds.from != null && r.issuedAt.isBefore(bounds.from!)) {
      return false;
    }
    if (bounds.to != null && !r.issuedAt.isBefore(bounds.to!)) return false;
    return true;
  }).toList();
}

/// ملخص مالي للفترة كخريطة JSON.
Future<Map<String, dynamic>> _financialSummary(
  ApiDatabase db,
  String range,
) async {
  final rows = await _reportInvoices(db, range);
  final now = DateTime.now();
  var sales = 0, salesPaid = 0, purchases = 0, purchasesPaid = 0;
  var salesCount = 0, purchasesCount = 0, openCount = 0, overdue = 0;
  for (final r in rows) {
    if (r.kind == 'sale') {
      sales += r.totalMinor;
      salesPaid += r.paidMinor;
      salesCount++;
    } else {
      purchases += r.totalMinor;
      purchasesPaid += r.paidMinor;
      purchasesCount++;
    }
    if (r.paidMinor < r.totalMinor) {
      openCount++;
      if (r.dueAt != null && r.dueAt!.isBefore(now)) overdue++;
    }
  }
  return {
    'salesTotalMinor': sales,
    'salesPaidMinor': salesPaid,
    'purchasesTotalMinor': purchases,
    'purchasesPaidMinor': purchasesPaid,
    'salesCount': salesCount,
    'purchasesCount': purchasesCount,
    'openInvoicesCount': openCount,
    'overdueCount': overdue,
    'dueFromCustomersMinor': sales - salesPaid,
    'dueToSuppliersMinor': purchases - purchasesPaid,
  };
}

/// مبيعات ومشتريات آخر [months] أشهر.
Future<List<Map<String, dynamic>>> _monthlySalesPurchases(
  ApiDatabase db, {
  required int months,
}) async {
  final now = DateTime.now();
  final buckets = <(int, int), ({int sales, int purchases})>{};
  for (var i = months - 1; i >= 0; i--) {
    final d = DateTime(now.year, now.month - i, 1);
    buckets[(d.year, d.month)] = (sales: 0, purchases: 0);
  }
  final rows = await db.select(db.invoices).get();
  for (final r in rows) {
    if (r.cancelledAt != null) continue;
    final key = (r.issuedAt.year, r.issuedAt.month);
    final cur = buckets[key];
    if (cur == null) continue;
    buckets[key] = r.kind == 'sale'
        ? (sales: cur.sales + r.totalMinor, purchases: cur.purchases)
        : (sales: cur.sales, purchases: cur.purchases + r.totalMinor);
  }
  return [
    for (final e in buckets.entries)
      {
        'year': e.key.$1,
        'month': e.key.$2,
        'salesMinor': e.value.sales,
        'purchasesMinor': e.value.purchases,
      },
  ];
}

/// كبار الأطراف تعاملًا في الفترة مرتبة تنازليًا بالإجمالي.
Future<List<Map<String, dynamic>>> _topParties(
  ApiDatabase db,
  String range, {
  required bool sale,
  required int limit,
}) async {
  final rows = (await _reportInvoices(
    db,
    range,
  )).where((r) => sale ? r.kind == 'sale' : r.kind == 'purchase').toList();
  final byParty = <String, ({String name, int total, int paid, int n})>{};
  for (final r in rows) {
    final cur = byParty[r.partyId];
    byParty[r.partyId] = (
      name: r.partyName,
      total: (cur?.total ?? 0) + r.totalMinor,
      paid: (cur?.paid ?? 0) + r.paidMinor,
      n: (cur?.n ?? 0) + 1,
    );
  }
  final list = [
    for (final e in byParty.entries)
      {
        'partyId': e.key,
        'partyName': e.value.name,
        'totalMinor': e.value.total,
        'paidMinor': e.value.paid,
        'remainingMinor': e.value.total - e.value.paid,
        'count': e.value.n,
      },
  ]..sort((a, b) => (b['totalMinor'] as int).compareTo(a['totalMinor'] as int));
  return list.take(limit).toList();
}

/// أصناف بمخزون لا يتجاوز [thresholdMilli] مع قيمة مخزونها بالتكلفة.
Future<List<Map<String, dynamic>>> _lowStock(
  ApiDatabase db, {
  required int thresholdMilli,
}) async {
  final rows = await (db.select(
    db.products,
  )..where((t) => t.archivedAt.isNull())).get();
  final items = [
    for (final p in rows)
      if (p.stockMilli <= thresholdMilli)
        {
          'id': p.id,
          'name': p.name,
          'sku': p.sku,
          'stockMilli': p.stockMilli,
          'costPriceMinor': p.costPriceMinor,
          'valueMinor': (p.stockMilli * p.costPriceMinor) ~/ 1000,
        },
  ]..sort((a, b) => (a['valueMinor'] as int).compareTo(b['valueMinor'] as int));
  return items;
}
