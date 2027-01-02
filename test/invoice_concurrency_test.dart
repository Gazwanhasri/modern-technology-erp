import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/accounting_repository.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';

void main() {
  late AppDatabase db;
  late InvoicesRepository invoices;
  late InvoiceDraft draft;
  setUp(() async {
    db = AppDatabase.inMemory();
    invoices = InvoicesRepository(db);
    final customer = await CustomersRepository(db)
        .create(const PartyDraft(name: 'عميل اختبار'));
    draft = InvoiceDraft(
      kind: InvoiceKind.sale,
      partyId: customer.id,
      partyName: customer.name,
      lines: const [
        InvoiceLineDraft(
          name: 'خدمة',
          quantityMilli: 1000,
          unitPriceMinor: 10000,
        ),
      ],
    );
  });
  tearDown(() => db.close());

  test('Concurrent invoice creation assigns distinct numbers', () async {
    final results = await Future.wait([
      invoices.create(draft),
      invoices.create(draft),
    ]);
    expect(results.map((r) => r.invoice.number).toSet(), hasLength(2));
  });

  test('Concurrent payments cannot exceed the invoice total', () async {
    final invoice = await invoices.create(draft);
    final results = await Future.wait([
      invoices
          .recordPayment(invoice.invoice.id, 7000)
          .then((_) => true, onError: (_) => false),
      invoices
          .recordPayment(invoice.invoice.id, 7000)
          .then((_) => true, onError: (_) => false),
    ]);
    final updated = await invoices.getWithItems(invoice.invoice.id);
    final entries = await AccountingRepository(db)
        .entriesForInvoice(invoice.invoice.id);
    expect(results.where((r) => r), hasLength(1));
    expect(updated.invoice.paidMinor, 7000);
    expect(entries.where((e) => e.kind == 'payment_in'), hasLength(1));
  });

  test('Numbering skips gaps in existing invoice numbers', () async {
    final first = await invoices.create(draft);
    final second = await invoices.create(draft);
    await (db.update(db.invoices)..where((t) => t.id.equals(second.invoice.id)))
        .write(const InvoicesCompanion(number: Value('INV-0042')));
    final third = await invoices.create(draft);
    expect(first.invoice.number, 'INV-0001');
    expect(third.invoice.number, 'INV-0043');
  });

  test('Concurrent cancellation reverses an invoice only once', () async {
    final invoice = await invoices.create(draft);
    await Future.wait([
      invoices.cancel(invoice.invoice.id),
      invoices.cancel(invoice.invoice.id),
    ]);
    final entries = await AccountingRepository(db)
        .entriesForInvoice(invoice.invoice.id);
    expect(entries.where((e) => e.kind == 'reversal'), hasLength(1));
  });
}
