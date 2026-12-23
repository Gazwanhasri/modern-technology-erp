import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/operations_repository.dart';
import 'package:modern_tech_erp/data/operations_tables.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/data/products_repository.dart';

void main() {
  group('المشاريع والصيانة (المرحلة 6)', () {
    late AppDatabase db;
    late ProjectsRepository projects;
    late MaintenanceRepository maintenance;
    late InvoicesRepository invoices;
    late CustomersRepository customers;
    late ProductsRepository products;

    setUp(() async {
      db = AppDatabase.inMemory();
      projects = ProjectsRepository(db);
      maintenance = MaintenanceRepository(db);
      invoices = InvoicesRepository(db);
      customers = CustomersRepository(db);
      products = ProductsRepository(db);
    });
    tearDown(() => db.close());

    test('مشروع: بنود ومصروفات وفواتير مرتبطة في الملخص المالي', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل المشروع'),
      );
      final project = await projects.create(
        ProjectDraft(
          name: 'تركيب منظومة شمسية',
          customerId: customer.id,
          customerName: customer.name,
          budgetMinor: 100000,
        ),
      );
      expect(project.status, 'planned');

      await projects.setStatus(project.id, ProjectStatus.active);
      final t1 = await projects.addTask(
        projectId: project.id,
        title: 'المعاينة',
      );
      await projects.addTask(projectId: project.id, title: 'التركيب');
      await projects.setTaskDone(t1.id, true);

      // مصروف مباشر بلا فاتورة
      await projects.addExpense(
        projectId: project.id,
        title: 'نقل',
        amountMinor: 7000,
      );
      // فاتورة شراء مرتبطة
      final purchase = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.purchase,
          partyId: 'supplier-1',
          partyName: 'مورد الألواح',
          lines: const [
            InvoiceLineDraft(
              name: 'لوح',
              quantityMilli: 1000,
              unitPriceMinor: 30000,
            ),
          ],
        ),
      );
      await projects.linkInvoice(project.id, purchase.invoice.id);
      // فاتورة بيع مرتبطة مدفوعة جزئيًا
      final sale = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: customer.id,
          partyName: customer.name,
          lines: const [
            InvoiceLineDraft(
              name: 'منظومة',
              quantityMilli: 1000,
              unitPriceMinor: 90000,
            ),
          ],
          paidMinor: 40000,
        ),
      );
      await projects.linkInvoice(project.id, sale.invoice.id);

      final s = await projects.summary(project.id);
      expect(s.tasksTotal, 2);
      expect(s.tasksDone, 1);
      expect(s.progressPercent, 50);
      expect(s.purchaseInvoicesMinor, 30000);
      expect(s.directExpensesMinor, 7000);
      expect(s.totalCostMinor, 37000);
      expect(s.saleInvoicesMinor, 90000);
      expect(s.salePaidMinor, 40000);
      expect(s.marginMinor, 53000);
      expect(s.isOverBudget, isFalse);

      // إلغاء فاتورة الشراء يخرجها من التكلفة
      await invoices.cancel(purchase.invoice.id);
      final s2 = await projects.summary(project.id);
      expect(s2.purchaseInvoicesMinor, 0);
      expect(s2.totalCostMinor, 7000);

      // إكمال المشروع يختم التاريخ، وإلغاء المكتمل مرفوض
      await projects.setStatus(project.id, ProjectStatus.completed);
      expect(
        () => projects.setStatus(project.id, ProjectStatus.cancelled),
        throwsStateError,
      );
    });

    test('صيانة: دورة كاملة من الاستلام إلى فاتورة البيع والتسليم', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل الصيانة'),
      );
      final product = await products.create(
        const ProductDraft(
          name: 'عاكس',
          stockMilli: 5000,
          costPriceMinor: 8000,
        ),
      );
      final order = await maintenance.create(
        MaintenanceDraft(
          customerId: customer.id,
          customerName: customer.name,
          device: 'عاكس شمسي',
          estimatedCostMinor: 15000,
          promisedAt: DateTime.now().add(const Duration(days: 2)),
        ),
      );
      expect(order.number, startsWith('MNT-'));
      expect(order.status, 'received');

      await maintenance.setStatus(order.id, MaintenanceStatus.diagnosing);
      await maintenance.setDiagnosis(order.id, 'تلف مروحة التبريد');
      await maintenance.setStatus(order.id, MaintenanceStatus.inRepair);
      final part = await maintenance.addPart(
        orderId: order.id,
        name: product.name,
        productId: product.id,
        quantityMilli: 1000,
        unitPriceMinor: 8000,
      );
      await maintenance.setLaborCost(order.id, 5000);

      var s = await maintenance.summary(order.id);
      expect(s.partsMinor, 8000);
      expect(s.totalMinor, 13000);
      // المخزون يُخصم عند تسجيل القطعة في الطلب نفسه
      var rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 4000);

      // فاتورة بيع بالقطع والعمالة وربطها بالطلب؛ بنود القطع بلا
      // productId لأن المخزون خُصم أصلًا عند التسجيل (لا خصم مزدوج).
      final inv = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: customer.id,
          partyName: customer.name,
          lines: [
            InvoiceLineDraft(
              name: 'قطعة: عاكس',
              quantityMilli: 1000,
              unitPriceMinor: 8000,
            ),
            const InvoiceLineDraft(
              name: 'عمالة صيانة',
              quantityMilli: 1000,
              unitPriceMinor: 5000,
            ),
          ],
          notes: 'صيانة ${order.number}',
        ),
      );
      await maintenance.linkInvoice(order.id, inv.invoice.id);
      s = await maintenance.summary(order.id);
      expect(s.invoiceTotalMinor, 13000);

      await maintenance.setStatus(order.id, MaintenanceStatus.ready);
      await maintenance.setStatus(order.id, MaintenanceStatus.delivered);
      // طلب مُسلَّم لا يتغير
      expect(
        () => maintenance.setStatus(order.id, MaintenanceStatus.inRepair),
        throwsStateError,
      );
      // المخزون نقص بقطعة واحدة فقط (عند التسجيل، لا مرة ثانية بالفاتورة)
      rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 4000);

      // حذف القطعة يرجع كميتها إلى المخزون
      await maintenance.removePart(part.id);
      rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 5000);

      // تجاوز المخزون المتاح مرفوض ولا يسجل القطعة
      expect(
        () => maintenance.addPart(
          orderId: order.id,
          name: product.name,
          productId: product.id,
          quantityMilli: 9000,
          unitPriceMinor: 8000,
        ),
        throwsStateError,
      );
      rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 5000);
    });

    test('العميل النقدي المشترك يُنشأ مرة واحدة ويُعاد استخدامه', () async {
      final first = await customers.ensureCashCustomer();
      final second = await customers.ensureCashCustomer();
      expect(second.id, first.id);
      expect(first.name, 'عميل نقدي');
      final rows = await customers.watchActive().first;
      expect(rows.where((c) => c.name == 'عميل نقدي'), hasLength(1));
    });

    test('صيانة متأخرة تظهر في قائمة المتأخرات', () async {
      final order = await maintenance.create(
        MaintenanceDraft(
          device: 'بطارية',
          promisedAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
      );
      final overdue = await maintenance.overdue();
      expect(overdue.map((o) => o.id), contains(order.id));
      await maintenance.setStatus(order.id, MaintenanceStatus.ready);
      final after = await maintenance.overdue();
      expect(after.map((o) => o.id), isNot(contains(order.id)));
    });
  });
}
