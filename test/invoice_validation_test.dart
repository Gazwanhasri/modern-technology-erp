import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/accounting_repository.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';

void main() {
  late AppDatabase db;
  late InvoicesRepository invoices;

  setUp(() {
    db = AppDatabase.inMemory();
    invoices = InvoicesRepository(db);
  });
  tearDown(() => db.close());

  InvoiceDraft draft(
    InvoiceKind kind, {
    int quantity = 1000,
    int price = 10000,
  }) => InvoiceDraft(
    kind: kind,
    partyId: 'test-party',
    partyName: 'طرف تجريبي',
    lines: [
      InvoiceLineDraft(
        name: 'خدمة',
        quantityMilli: quantity,
        unitPriceMinor: price,
      ),
    ],
  );

  for (final quantity in [0, -1000]) {
    test('Rejects quantity $quantity without posting entries', () async {
      await expectLater(
        invoices.create(draft(InvoiceKind.sale, quantity: quantity)),
        throwsArgumentError,
      );
      expect(await invoices.watchAll().first, isEmpty);
      expect(await AccountingRepository(db).watchEntries().first, isEmpty);
    });
  }

  test('Rejects negative prices without posting entries', () async {
    await expectLater(
      invoices.create(draft(InvoiceKind.purchase, price: -10000)),
      throwsArgumentError,
    );
    expect(await invoices.watchAll().first, isEmpty);
    expect(await AccountingRepository(db).watchEntries().first, isEmpty);
  });

  for (final badLine in [
    const InvoiceLineDraft(
      name: 'كمية سالبة',
      quantityMilli: -1000,
      unitPriceMinor: 100,
    ),
    const InvoiceLineDraft(
      name: 'سعر سالب',
      quantityMilli: 1000,
      unitPriceMinor: -100,
    ),
    const InvoiceLineDraft(
      name: 'كمية صفر',
      quantityMilli: 0,
      unitPriceMinor: 100,
    ),
  ]) {
    test(
      'Rejects invalid line ${badLine.name} in an otherwise positive invoice',
      () async {
        final mixed = InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: 'test-party',
          partyName: 'طرف تجريبي',
          lines: [
            const InvoiceLineDraft(
              name: 'خدمة',
              quantityMilli: 1000,
              unitPriceMinor: 10000,
            ),
            badLine,
          ],
        );
        await expectLater(invoices.create(mixed), throwsArgumentError);
        expect(await invoices.watchAll().first, isEmpty);
        expect(await AccountingRepository(db).watchEntries().first, isEmpty);
      },
    );
  }

  for (final kind in InvoiceKind.values) {
    test('Payment and cancellation balance for ${kind.name}', () async {
      final invoice = await invoices.create(draft(kind));
      await invoices.recordPayment(invoice.invoice.id, 4000);
      await invoices.recordPayment(invoice.invoice.id, 6000);
      await invoices.cancel(invoice.invoice.id);
      final accounting = AccountingRepository(db);
      final entries = await accounting.entriesForInvoice(invoice.invoice.id);
      expect(entries.where((e) => e.kind == 'reversal'), hasLength(3));
      expect((await accounting.cashSummary()).balanceMinor, 0);
      for (final entry in entries) {
        final lines = await accounting.linesOf(entry.id);
        expect(
          lines.fold<int>(0, (s, l) => s + l.debitMinor),
          lines.fold<int>(0, (s, l) => s + l.creditMinor),
        );
      }
      await expectLater(
        invoices.recordPayment(invoice.invoice.id, 1),
        throwsStateError,
      );
    });
  }
}
