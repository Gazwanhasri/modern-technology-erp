import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';
import 'invoice_tables.dart';
import 'accounting_repository.dart';

/// بند فاتورة واحد كما يُدخله المستخدم.
class InvoiceLineDraft {
  const InvoiceLineDraft({
    required this.name,
    this.productId,
    this.unit = 'حبة',
    required this.quantityMilli,
    required this.unitPriceMinor,
  });

  final String name;
  final String? productId;
  final String unit;
  final int quantityMilli;
  final int unitPriceMinor;

  int get lineTotalMinor => (quantityMilli * unitPriceMinor + 500) ~/ 1000;
}

/// بيانات إنشاء فاتورة كاملة.
class InvoiceDraft {
  const InvoiceDraft({
    required this.kind,
    required this.partyId,
    required this.partyName,
    required this.lines,
    this.discountMinor = 0,
    this.taxMinor = 0,
    this.dueAt,
    this.notes,
    this.paidMinor = 0,
  });

  final InvoiceKind kind;
  final String partyId;
  final String partyName;
  final List<InvoiceLineDraft> lines;
  final int discountMinor;
  final int taxMinor;
  final DateTime? dueAt;
  final String? notes;
  final int paidMinor;
}

/// فاتورة مع بنودها للعرض والطباعة.
class InvoiceWithItems {
  const InvoiceWithItems(this.invoice, this.items);
  final Invoice invoice;
  final List<InvoiceItem> items;
}

/// مستودع الفواتير: إنشاء ذرّي مع تحديث المخزون داخل معاملة واحدة.
class InvoicesRepository {
  InvoicesRepository(this._db, {AccountingRepository? accounting})
    : _accounting = accounting ?? AccountingRepository(_db);

  final AppDatabase _db;
  final AccountingRepository _accounting;
  static const _uuid = Uuid();

  Stream<List<Invoice>> watchAll({InvoiceKind? kind}) {
    final q = _db.select(_db.invoices)
      ..orderBy([(t) => OrderingTerm.desc(t.issuedAt)]);
    if (kind != null) {
      q.where((t) => t.kind.equals(kind.name));
    }
    return q.watch();
  }

  Future<InvoiceWithItems> getWithItems(String id) async {
    final invoice = await (_db.select(
      _db.invoices,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (invoice == null) {
      throw StateError('الفاتورة غير موجودة');
    }
    final items = await (_db.select(
      _db.invoiceItems,
    )..where((t) => t.invoiceId.equals(id))).get();
    return InvoiceWithItems(invoice, items);
  }

  /// الرقم التالي لفاتورة من نوع معين: INV-0001 / PUR-0001.
  Future<String> nextNumber(InvoiceKind kind) async {
    final prefix = kind == InvoiceKind.sale ? 'INV' : 'PUR';
    final rows = await (_db.select(
      _db.invoices,
    )..where((t) => t.kind.equals(kind.name))).get();
    var largest = 0;
    for (final row in rows) {
      if (!row.number.startsWith('$prefix-')) continue;
      final value = int.tryParse(row.number.substring(prefix.length + 1));
      if (value != null && value > largest) largest = value;
    }
    return '$prefix-${(largest + 1).toString().padLeft(4, '0')}';
  }

  /// إنشاء فاتورة معتمدة: تُنسخ الأسعار، يُحدَّث المخزون، وتُسجَّل الحركة.
  /// البيع يُنقص المخزون والشراء يزيده، وكل ذلك في معاملة واحدة.
  Future<InvoiceWithItems> create(InvoiceDraft draft) async {
    if (draft.lines.isEmpty) {
      throw ArgumentError('الفاتورة تحتاج بندًا واحدًا على الأقل');
    }
    for (final line in draft.lines) {
      if (line.quantityMilli <= 0 || line.unitPriceMinor < 0) {
        throw ArgumentError('كمية البند يجب أن تكون موجبة وسعره غير سالب');
      }
    }
    final subtotal = draft.lines.fold<int>(
      0,
      (sum, l) => sum + l.lineTotalMinor,
    );
    final total = subtotal - draft.discountMinor + draft.taxMinor;
    if (total < 0) {
      throw ArgumentError('إجمالي الفاتورة لا يمكن أن يكون سالبًا');
    }
    if (draft.discountMinor < 0 || draft.taxMinor < 0) {
      throw ArgumentError('الخصم والضريبة لا يمكن أن يكونا سالبين');
    }
    if (draft.paidMinor < 0) {
      throw ArgumentError('الدفعة الأولى لا يمكن أن تكون سالبة');
    }
    if (draft.paidMinor > total) {
      throw ArgumentError('الدفعة الأولى تتجاوز إجمالي الفاتورة');
    }

    final now = DateTime.now();
    final id = _uuid.v4();
    final status = draft.paidMinor >= total && total > 0
        ? 'paid'
        : draft.paidMinor > 0
        ? 'partial'
        : 'open';

    await _db.transaction(() async {
      final number = await nextNumber(draft.kind);
      await _accounting.ensureSystemAccounts();
      await _db
          .into(_db.invoices)
          .insert(
            InvoicesCompanion.insert(
              id: id,
              number: number,
              kind: draft.kind.name,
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
        await _db
            .into(_db.invoiceItems)
            .insert(
              InvoiceItemsCompanion.insert(
                id: _uuid.v4(),
                invoiceId: id,
                productId: Value(line.productId),
                name: line.name,
                unit: Value(line.unit),
                quantityMilli: line.quantityMilli,
                unitPriceMinor: line.unitPriceMinor,
                lineTotalMinor: line.lineTotalMinor,
              ),
            );

        if (line.productId != null) {
          final delta = draft.kind == InvoiceKind.sale
              ? -line.quantityMilli
              : line.quantityMilli;
          final product = await (_db.select(
            _db.products,
          )..where((t) => t.id.equals(line.productId!))).getSingleOrNull();
          if (product != null) {
            await (_db.update(
              _db.products,
            )..where((t) => t.id.equals(line.productId!))).write(
              ProductsCompanion(
                stockMilli: Value(product.stockMilli + delta),
                updatedAt: Value(now),
              ),
            );
            await _db
                .into(_db.stockMovements)
                .insert(
                  StockMovementsCompanion.insert(
                    id: _uuid.v4(),
                    productId: line.productId!,
                    invoiceId: Value(id),
                    deltaMilli: delta,
                    reason: draft.kind.name,
                    createdAt: now,
                  ),
                );
          }
        }
      }

      // قيد محاسبي متوازن + حركة صندوق للدفعة الأولى داخل نفس المعاملة.
      final created = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.equals(id))).getSingle();
      final net = subtotal - draft.discountMinor;
      final entry = await _accounting.postInvoice(
        invoice: created,
        netMinor: net,
        taxMinor: draft.taxMinor,
        occurredAt: now,
      );
      if (draft.paidMinor > 0) {
        await _accounting.insertCashMovement(
          direction: draft.kind == InvoiceKind.sale ? 'in' : 'out',
          amountMinor: draft.paidMinor,
          category: draft.kind == InvoiceKind.sale ? 'مبيعات' : 'مشتريات',
          description: 'دفعة أولى ${created.number}',
          partyId: created.partyId,
          partyName: created.partyName,
          invoiceId: id,
          journalEntryId: entry.id,
          occurredAt: now,
        );
      }
    });

    return getWithItems(id);
  }

  /// تسجيل دفعة على فاتورة وتحديث حالتها.
  Future<void> recordPayment(String invoiceId, int amountMinor) async {
    if (amountMinor <= 0) return;
    await _db.transaction(() async {
      final invoice = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.equals(invoiceId))).getSingle();
      if (invoice.cancelledAt != null) {
        throw StateError('لا يمكن الدفع على فاتورة ملغاة');
      }
      final remaining = invoice.totalMinor - invoice.paidMinor;
      if (amountMinor > remaining) {
        throw ArgumentError('مبلغ الدفعة يتجاوز المتبقي من الفاتورة');
      }
      final paid = invoice.paidMinor + amountMinor;
      final status = paid >= invoice.totalMinor && invoice.totalMinor > 0
          ? 'paid'
          : 'partial';
      final now = DateTime.now();
      await _accounting.ensureSystemAccounts();
      final entry = await _accounting.postPayment(
        invoice: invoice,
        amountMinor: amountMinor,
        occurredAt: now,
      );
      await (_db.update(
        _db.invoices,
      )..where((t) => t.id.equals(invoiceId))).write(
        InvoicesCompanion(
          paidMinor: Value(paid),
          status: Value(status),
          updatedAt: Value(now),
        ),
      );
      await _accounting.insertCashMovement(
        direction: invoice.kind == InvoiceKind.sale.name ? 'in' : 'out',
        amountMinor: amountMinor,
        category: invoice.kind == InvoiceKind.sale.name ? 'مبيعات' : 'مشتريات',
        description: 'دفعة ${invoice.number}',
        partyId: invoice.partyId,
        partyName: invoice.partyName,
        invoiceId: invoiceId,
        journalEntryId: entry.id,
        occurredAt: now,
      );
    });
  }

  /// إلغاء فاتورة: تعكس حركات المخزون وتعلّمها ملغاة (لا حذف).
  Future<void> cancel(String invoiceId) async {
    await _db.transaction(() async {
      final invoice = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.equals(invoiceId))).getSingle();
      if (invoice.cancelledAt != null) return;
      final now = DateTime.now();
      final items = await (_db.select(
        _db.invoiceItems,
      )..where((t) => t.invoiceId.equals(invoiceId))).get();
      for (final item in items) {
        final pid = item.productId;
        if (pid == null) continue;
        final delta = invoice.kind == InvoiceKind.sale.name
            ? item.quantityMilli
            : -item.quantityMilli;
        final product = await (_db.select(
          _db.products,
        )..where((t) => t.id.equals(pid))).getSingleOrNull();
        if (product != null) {
          await (_db.update(
            _db.products,
          )..where((t) => t.id.equals(pid))).write(
            ProductsCompanion(
              stockMilli: Value(product.stockMilli + delta),
              updatedAt: Value(now),
            ),
          );
          await _db
              .into(_db.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: _uuid.v4(),
                  productId: pid,
                  invoiceId: Value(invoiceId),
                  deltaMilli: delta,
                  reason: 'cancel',
                  createdAt: now,
                ),
              );
        }
      }
      await (_db.update(
        _db.invoices,
      )..where((t) => t.id.equals(invoiceId))).write(
        InvoicesCompanion(
          cancelledAt: Value(now),
          status: const Value('cancelled'),
          updatedAt: Value(now),
        ),
      );
      // عكس كل قيود الفاتورة (الأصلي والدفعات) وحركة صندوق معاكسة
      // للمدفوع حتى يبقى الصندوق متسقًا مع القيود.
      final entries = await _accounting.entriesForInvoice(invoiceId);
      for (final e in entries) {
        if (e.reversalOfId != null) continue;
        await _accounting.reverseEntry(e.id);
      }
      if (invoice.paidMinor > 0) {
        await _accounting.insertCashMovement(
          direction: invoice.kind == InvoiceKind.sale.name ? 'out' : 'in',
          amountMinor: invoice.paidMinor,
          category: 'إلغاء فاتورة',
          description: 'عكس دفعة ${invoice.number}',
          partyId: invoice.partyId,
          partyName: invoice.partyName,
          invoiceId: invoiceId,
          occurredAt: now,
        );
      }
    });
  }

  /// ملخصات لوحة التحكم: مبيعات ومشتريات الشهر الحالي.
  Future<({int salesMonth, int purchasesMonth, int overdueCount})>
  summary() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final rows = await _db.select(_db.invoices).get();
    var sales = 0;
    var purchases = 0;
    var overdue = 0;
    for (final r in rows) {
      if (r.cancelledAt != null) continue;
      if (!r.issuedAt.isBefore(monthStart)) {
        if (r.kind == InvoiceKind.sale.name) {
          sales += r.totalMinor;
        } else {
          purchases += r.totalMinor;
        }
      }
      final due = r.dueAt;
      if (due != null && due.isBefore(now) && r.paidMinor < r.totalMinor) {
        overdue++;
      }
    }
    return (
      salesMonth: sales,
      purchasesMonth: purchases,
      overdueCount: overdue,
    );
  }
}
