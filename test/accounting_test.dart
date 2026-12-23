import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/accounting_repository.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/data/products_repository.dart';

void main() {
  group('المحاسبة المزدوجة والصندوق', () {
    late AppDatabase db;
    late InvoicesRepository invoices;
    late AccountingRepository accounting;
    late CustomersRepository customers;
    late SuppliersRepository suppliers;
    late ProductsRepository products;

    setUp(() async {
      db = AppDatabase.inMemory();
      invoices = InvoicesRepository(db);
      accounting = AccountingRepository(db);
      customers = CustomersRepository(db);
      suppliers = SuppliersRepository(db);
      products = ProductsRepository(db);
      await accounting.ensureSystemAccounts();
    });
    tearDown(() => db.close());

    test(
      'فاتورة بيع تولّد قيدًا متوازنًا وحركة صندوق وأثرًا في العملاء',
      () async {
        final customer = await customers.create(
          const PartyDraft(name: 'عميل المحاسبة'),
        );
        final product = await products.create(
          const ProductDraft(name: 'جهاز', stockMilli: 10000),
        );
        final sale = await invoices.create(
          InvoiceDraft(
            kind: InvoiceKind.sale,
            partyId: customer.id,
            partyName: customer.name,
            lines: [
              InvoiceLineDraft(
                name: 'جهاز',
                productId: product.id,
                quantityMilli: 2000,
                unitPriceMinor: 10000,
              ),
            ],
            taxMinor: 3000,
            paidMinor: 5000,
          ),
        );
        // الإجمالي = 20000 + 3000 = 23000، المدفوع 5000، المتبقي 18000
        expect(sale.invoice.totalMinor, 23000);

        final entries = await accounting.entriesForInvoice(sale.invoice.id);
        expect(entries, hasLength(1));
        expect(entries.single.kind, 'sale_invoice');
        final lines = await accounting.linesOf(entries.single.id);
        final debits = lines.fold<int>(0, (s, l) => s + l.debitMinor);
        final credits = lines.fold<int>(0, (s, l) => s + l.creditMinor);
        expect(debits, credits);
        expect(debits, 23000);

        expect(await accounting.accountBalance(AccountCodes.cash), 5000);
        expect(
          await accounting.accountBalance(AccountCodes.receivables),
          18000,
        );
        expect(await accounting.accountBalance(AccountCodes.revenue), -20000);
        expect(await accounting.accountBalance(AccountCodes.taxPayable), -3000);

        final cash = await accounting.cashSummary();
        expect(cash.balanceMinor, 5000);
        expect(cash.totalInMinor, 5000);
        expect(cash.count, 1);
      },
    );

    test('دفعة لاحقة تنقل من الذمم إلى الصندوق وتحدّث كشف الحساب', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل الدفعات', openingBalanceMinor: 7000),
      );
      final sale = await invoices.create(
        InvoiceDraft(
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
        ),
      );
      await invoices.recordPayment(sale.invoice.id, 4000);

      expect(await accounting.accountBalance(AccountCodes.cash), 4000);
      // الافتتاحي 7000 الآن قيد فعلي + متبقي الفاتورة 6000
      expect(await accounting.accountBalance(AccountCodes.receivables), 13000);
      expect(
        await accounting.accountBalance(AccountCodes.openingEquity),
        -7000,
      );

      final statement = await accounting.statementFor(
        partyId: customer.id,
        partyName: customer.name,
        partyKind: 'sale',
        openingBalanceMinor: 7000,
      );
      expect(statement.openingBalanceMinor, 7000);
      expect(statement.closingBalanceMinor, 13000);
      expect(statement.lines, hasLength(2));
      expect(statement.lines.first.balanceMinor, 17000);
      expect(statement.lines.last.balanceMinor, 13000);

      final balances = await accounting.partyBalances();
      expect(
        balances.singleWhere((b) => b.partyId == customer.id).balanceMinor,
        13000,
      );
    });

    test('إلغاء فاتورة مدفوعة يعكس القيود والصندوق والمخزون', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل الإلغاء'),
      );
      final product = await products.create(
        const ProductDraft(name: 'قطعة', stockMilli: 5000),
      );
      final sale = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: customer.id,
          partyName: customer.name,
          lines: [
            InvoiceLineDraft(
              name: 'قطعة',
              productId: product.id,
              quantityMilli: 1000,
              unitPriceMinor: 20000,
            ),
          ],
          paidMinor: 20000,
        ),
      );
      expect(await accounting.accountBalance(AccountCodes.cash), 20000);

      await invoices.cancel(sale.invoice.id);

      expect(await accounting.accountBalance(AccountCodes.cash), 0);
      expect(await accounting.accountBalance(AccountCodes.revenue), 0);
      final cash = await accounting.cashSummary();
      expect(cash.balanceMinor, 0);
      expect(cash.totalInMinor, 20000);
      expect(cash.totalOutMinor, 20000);
      final entries = await accounting.entriesForInvoice(sale.invoice.id);
      expect(entries.any((e) => e.kind == 'reversal'), isTrue);
      // المخزون عاد كما كان (5 حبات)
      final rows = await products.watchActive().first;
      expect(rows.single.stockMilli, 5000);
    });

    test('فاتورة شراء ودفعتها تتحرك بين المخزون والموردين والصندوق', () async {
      final supplierId = 'supplier-1';
      final purchase = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.purchase,
          partyId: supplierId,
          partyName: 'مورد تجريبي',
          lines: const [
            InvoiceLineDraft(
              name: 'بضاعة',
              quantityMilli: 3000,
              unitPriceMinor: 10000,
            ),
          ],
          taxMinor: 4500,
          paidMinor: 10000,
        ),
      );
      // الإجمالي = 30000 + 4500 = 34500
      expect(purchase.invoice.totalMinor, 34500);
      expect(await accounting.accountBalance(AccountCodes.inventory), 30000);
      expect(await accounting.accountBalance(AccountCodes.taxPayable), 4500);
      expect(await accounting.accountBalance(AccountCodes.cash), -10000);
      expect(await accounting.accountBalance(AccountCodes.payables), -24500);

      await invoices.recordPayment(purchase.invoice.id, 24500);
      expect(await accounting.accountBalance(AccountCodes.payables), 0);
      expect(await accounting.accountBalance(AccountCodes.cash), -34500);
      final cash = await accounting.cashSummary();
      expect(cash.totalOutMinor, 34500);
    });

    test('حركة صندوق يدوية متوازنة وقيد غير متوازن مرفوض', () async {
      await accounting.recordCash(
        const CashDraft(
          direction: 'in',
          amountMinor: 9000,
          category: 'إيراد خدمات',
          description: 'خدمة نقدية',
        ),
      );
      await accounting.recordCash(
        const CashDraft(
          direction: 'out',
          amountMinor: 2500,
          category: 'إيجار',
          description: 'إيجار الشهر',
        ),
      );
      final cash = await accounting.cashSummary();
      expect(cash.balanceMinor, 6500);
      expect(await accounting.accountBalance(AccountCodes.expenses), 2500);

      expect(
        () => accounting.createEntry(
          kind: 'cash_in',
          reference: 'اختبار',
          lines: const [
            JournalLineDraft(accountCode: AccountCodes.cash, debitMinor: 100),
            JournalLineDraft(
              accountCode: AccountCodes.revenue,
              creditMinor: 50,
            ),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('ميزان المراجعة متوازن دائمًا (مجموع الأرصدة صفر)', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل الميزان'),
      );
      await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: customer.id,
          partyName: customer.name,
          lines: const [
            InvoiceLineDraft(
              name: 'خدمة',
              quantityMilli: 1000,
              unitPriceMinor: 50000,
            ),
          ],
          paidMinor: 20000,
        ),
      );
      final trial = await accounting.trialBalance();
      final total = trial.fold<int>(0, (s, t) => s + t.balanceMinor);
      expect(total, 0);
      expect(trial, hasLength(AccountCodes.defaults.length));
    });

    test('رصيد افتتاحي مورد: قيد مقابل رأس المال وكشف موجب لصالحه', () async {
      final supplier = await suppliers.create(
        const PartyDraft(name: 'مورد الافتتاحي', openingBalanceMinor: 5000),
      );
      expect(await accounting.accountBalance(AccountCodes.payables), -5000);
      expect(await accounting.accountBalance(AccountCodes.openingEquity), 5000);
      final statement = await accounting.statementFor(
        partyId: supplier.id,
        partyName: supplier.name,
        partyKind: 'purchase',
        openingBalanceMinor: 5000,
      );
      expect(statement.closingBalanceMinor, 5000);
      expect(statement.lines, isEmpty);

      // تعديل الافتتاحي إلى 9000 يضيف فرق 4000 فقط
      await suppliers.update(
        supplier.id,
        const PartyDraft(name: 'مورد الافتتاحي', openingBalanceMinor: 9000),
      );
      expect(await accounting.accountBalance(AccountCodes.payables), -9000);
      expect(await accounting.accountBalance(AccountCodes.openingEquity), 9000);
    });

    test('تجاوز الدفع لإجمالي الفاتورة مرفوض', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل التجاوز'),
      );
      expect(
        () => invoices.create(
          InvoiceDraft(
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
            paidMinor: 10001,
          ),
        ),
        throwsArgumentError,
      );
      final sale = await invoices.create(
        InvoiceDraft(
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
        ),
      );
      expect(
        () => invoices.recordPayment(sale.invoice.id, 10001),
        throwsArgumentError,
      );
    });

    test('كشف الحساب بعد الإلغاء يعود للافتتاحي فقط', () async {
      final customer = await customers.create(
        const PartyDraft(name: 'عميل الكشف', openingBalanceMinor: 3000),
      );
      final sale = await invoices.create(
        InvoiceDraft(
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
          paidMinor: 4000,
        ),
      );
      await invoices.recordPayment(sale.invoice.id, 2000);
      await invoices.cancel(sale.invoice.id);
      final statement = await accounting.statementFor(
        partyId: customer.id,
        partyName: customer.name,
        partyKind: 'sale',
        openingBalanceMinor: 3000,
      );
      expect(statement.closingBalanceMinor, 3000);
      // فاتورة + دفعة + عكساهما = 4 أسطر
      expect(statement.lines, hasLength(4));
      expect(await accounting.accountBalance(AccountCodes.cash), 0);
      expect(await accounting.accountBalance(AccountCodes.receivables), 3000);
    });
  });
}
