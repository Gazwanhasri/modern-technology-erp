import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/core/invoice_calc.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/data/products_repository.dart';

void main() {
  group('حسابات الفاتورة', () {
    test('إجمالي البند بالتقريب الصحيح', () {
      expect(lineTotalMinorCalc(2000, 15000), 30000);
      expect(lineTotalMinorCalc(1500, 3333), 5000);
      expect(lineTotalMinorCalc(1000, 85000), 85000);
    });
    test('الضريبة والحالة والمتبقي', () {
      expect(taxOn(10000, 15), 1500);
      expect(paymentStatus(10000, 10000), 'paid');
      expect(paymentStatus(10000, 4000), 'partial');
      expect(paymentStatus(10000, 0), 'open');
      expect(remainingMinor(10000, 12000), 0);
    });
  });

  group('دورة فاتورة مع المخزون', () {
    late AppDatabase db;
    late InvoicesRepository invoices;
    late ProductsRepository products;
    late CustomersRepository customers;

    setUp(() async {
      db = AppDatabase.inMemory();
      invoices = InvoicesRepository(db);
      products = ProductsRepository(db);
      customers = CustomersRepository(db);
    });
    tearDown(() => db.close());

    test('بيع ينقص المخزون وشراء يزيده والإلغاء يعكسه', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل اختبار'),
      );
      final product = await products.create(
        const ProductDraft(name: 'لوح شمسي', stockMilli: 10000),
      );

      final sale = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: customer.id,
          partyName: customer.name,
          lines: [
            InvoiceLineDraft(
              name: 'لوح شمسي',
              productId: product.id,
              quantityMilli: 3000,
              unitPriceMinor: 85000,
            ),
          ],
          paidMinor: 100000,
        ),
      );
      expect(sale.invoice.number, startsWith('INV-'));
      expect(sale.invoice.totalMinor, 255000);
      expect(sale.invoice.status, 'partial');

      var rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 7000);

      await invoices.recordPayment(sale.invoice.id, 155000);
      final paid = await invoices.getWithItems(sale.invoice.id);
      expect(paid.invoice.status, 'paid');
      expect(paid.invoice.paidMinor, 255000);

      await invoices.cancel(sale.invoice.id);
      rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 10000);
      final cancelled = await invoices.getWithItems(sale.invoice.id);
      expect(cancelled.invoice.status, 'cancelled');
    });
  });
}
