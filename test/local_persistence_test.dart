import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';

void main() {
  test('تبقى الفاتورة والعميل بعد إغلاق قاعدة البيانات وإعادة فتحها', () async {
    final directory = await Directory.systemTemp.createTemp('erp-persistence-');
    final file = File('${directory.path}${Platform.pathSeparator}test.sqlite');
    try {
      final first = AppDatabase.withExecutor(NativeDatabase(file));
      late final String customerId;
      late final String invoiceId;
      try {
        final customer = await CustomersRepository(first)
            .create(const PartyDraft(name: 'عميل اختبار'));
        customerId = customer.id;
        final sale = await InvoicesRepository(first).create(
          InvoiceDraft(
            kind: InvoiceKind.sale,
            partyId: customer.id,
            partyName: customer.name,
            lines: const [
              InvoiceLineDraft(
                name: 'بند اختبار',
                quantityMilli: 1000,
                unitPriceMinor: 2500,
              ),
            ],
          ),
        );
        invoiceId = sale.invoice.id;
      } finally {
        await first.close();
      }

      final reopened = AppDatabase.withExecutor(NativeDatabase(file));
      try {
        final saved = await InvoicesRepository(reopened)
            .getWithItems(invoiceId);
        expect(saved.invoice.partyId, customerId);
        expect(saved.invoice.totalMinor, 2500);
        expect(saved.items, hasLength(1));
        final customers = await CustomersRepository(reopened)
            .watchActive()
            .first;
        expect(customers.single.id, customerId);
      } finally {
        await reopened.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
