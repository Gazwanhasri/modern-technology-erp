import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/data/products_repository.dart';
import 'package:modern_tech_erp/data/reports_repository.dart';

void main() {
  group('تقارير المرحلة 9', () {
    late AppDatabase db;
    late ReportsRepository reports;
    late CustomersRepository customers;
    late SuppliersRepository suppliers;
    late ProductsRepository products;
    late InvoicesRepository invoices;

    setUp(() {
      db = AppDatabase.inMemory();
      reports = ReportsRepository(db);
      customers = CustomersRepository(db);
      suppliers = SuppliersRepository(db);
      products = ProductsRepository(db);
      invoices = InvoicesRepository(db);
    });
    tearDown(() => db.close());

    Future<void> seed() async {
      final cust = await customers.create(
        const PartyDraft(name: 'عميل التقارير', phone: '0771234567'),
      );
      final sup = await suppliers.create(
        const PartyDraft(name: 'مورد التقارير'),
      );
      await products.create(
        const ProductDraft(
          name: 'صنف منخفض',
          costPriceMinor: 50000,
          stockMilli: 500,
        ),
      );
      await products.create(
        const ProductDraft(
          name: 'صنف متوفر',
          costPriceMinor: 10000,
          stockMilli: 50000,
        ),
      );
      // فاتورة بيع هذا الشهر: 200000، مدفوع 120000
      await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: cust.id,
          partyName: cust.name,
          paidMinor: 120000,
          lines: const [
            InvoiceLineDraft(
              name: 'خدمة',
              quantityMilli: 2000,
              unitPriceMinor: 100000,
            ),
          ],
        ),
      );
      // فاتورة شراء هذا الشهر: 90000، مدفوع 30000
      await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.purchase,
          partyId: sup.id,
          partyName: sup.name,
          paidMinor: 30000,
          lines: const [
            InvoiceLineDraft(
              name: 'بضاعة',
              quantityMilli: 1000,
              unitPriceMinor: 90000,
            ),
          ],
        ),
      );
    }

    test('الملخص المالي للشهر يستبعد الملغاة ويحسب المستحقات', () async {
      await seed();
      // فاتورة بيع ثانية ثم إلغاؤها: يجب ألا تظهر في الأرقام
      final cust = (await customers.watchActive().first).single;
      final extra = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: cust.id,
          partyName: cust.name,
          lines: const [
            InvoiceLineDraft(
              name: 'ملغاة',
              quantityMilli: 1000,
              unitPriceMinor: 999000,
            ),
          ],
        ),
      );
      await invoices.cancel(extra.invoice.id);

      final s = await reports.financialSummary(ReportRange.thisMonth);
      expect(s.salesTotalMinor, 200000);
      expect(s.salesPaidMinor, 120000);
      expect(s.dueFromCustomersMinor, 80000);
      expect(s.salesCount, 1);
      expect(s.purchasesTotalMinor, 90000);
      expect(s.dueToSuppliersMinor, 60000);
      expect(s.openInvoicesCount, 2);
    });

    test('كبار العملاء والموردين والمخزون المنخفض وقيمة المخزون', () async {
      await seed();
      final topCustomers = await reports.topParties(
        ReportRange.thisMonth,
        sale: true,
      );
      expect(topCustomers, hasLength(1));
      expect(topCustomers.single.totalMinor, 200000);
      expect(topCustomers.single.remainingMinor, 80000);

      final topSuppliers = await reports.topParties(
        ReportRange.thisMonth,
        sale: false,
      );
      expect(topSuppliers.single.partyName, 'مورد التقارير');
      expect(topSuppliers.single.totalMinor, 90000);

      final low = await reports.lowStock();
      expect(low, hasLength(1));
      expect(low.single.product.name, 'صنف منخفض');
      // 0.5 حبة × 500.00 = 250.00
      expect(low.single.valueMinor, 25000);

      // قيمة المخزون: 0.5×50000 + 50×10000 = 525000
      expect(await reports.stockValueMinor(), 525000);
    });

    test('الرسم الشهري لآخر 6 أشهر يتضمن الشهر الحالي', () async {
      await seed();
      final points = await reports.monthlySalesPurchases();
      expect(points, hasLength(6));
      final now = DateTime.now();
      final current = points.last;
      expect(current.year, now.year);
      expect(current.month, now.month);
      expect(current.salesMinor, 200000);
      expect(current.purchasesMinor, 90000);
    });

    test('حدود الفترات: الشهر الماضي فارغ عند غياب بياناته', () async {
      await seed();
      final s = await reports.financialSummary(ReportRange.lastMonth);
      expect(s.salesTotalMinor, 0);
      expect(s.salesCount, 0);
    });
  });
}
