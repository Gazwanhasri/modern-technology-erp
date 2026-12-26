import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'memory_database.dart';
import 'tables.dart';
import 'invoice_tables.dart';
import 'accounting_tables.dart';
import 'operations_tables.dart';
import 'messaging_tables.dart';

part 'app_database.g.dart';

/// قاعدة بيانات التطبيق المحلية (SQLite عبر Drift).
///
/// على الويب تُفتح نسخة WASM فوق OPFS (وIndexedDB احتياطيًا) فيبقى
/// التخزين على جهاز المستخدم؛ وعلى Android/Windows ملف SQLite محلي.
@DriftDatabase(
  tables: [
    Customers,
    Suppliers,
    Products,
    Invoices,
    InvoiceItems,
    StockMovements,
    Accounts,
    JournalEntries,
    JournalLines,
    CashMovements,
    Projects,
    ProjectTasks,
    ProjectExpenses,
    ProjectInvoices,
    MaintenanceOrders,
    MaintenanceParts,
    MessageTemplates,
    MessageLog,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase()
    : super(
        driftDatabase(
          name: 'modern_tech_erp',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  /// قاعدة ذاكرية للاختبارات على Android/Windows (متزامنة).
  /// على الويب استخدم [AppDatabase.withExecutor] مع
  /// `await openMemoryDatabaseAsync()` في الاختبارات.
  AppDatabase.inMemory() : super(_openSyncMemory());

  /// قاعدة بمنفّذ جاهز (لاختبارات الويب حيث الفتح غير متزامن).
  AppDatabase.withExecutor(super.executor);

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createPerformanceIndexes(this);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(invoices);
        await m.createTable(invoiceItems);
        await m.createTable(stockMovements);
      }
      if (from < 3) {
        await m.createTable(accounts);
        await m.createTable(journalEntries);
        await m.createTable(journalLines);
        await m.createTable(cashMovements);
      }
      if (from < 4) {
        await m.createTable(projects);
        await m.createTable(projectTasks);
        await m.createTable(projectExpenses);
        await m.createTable(projectInvoices);
        await m.createTable(maintenanceOrders);
        await m.createTable(maintenanceParts);
      }
      if (from < 5) {
        await m.createTable(messageTemplates);
        await m.createTable(messageLog);
      }
      if (from < 6) {
        // v6: فهارس أداء فقط؛ لا تغيير في بنية الجداول أو البيانات.
        await _createPerformanceIndexes(this);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // ضمان وجود الفهارس في كل فتح (IF NOT EXISTS يجعلها بلا أثر عند
      // وجودها)؛ يحمي القواعد القديمة التي وصلت للإصدار 6 بمسارات أخرى.
      await _createPerformanceIndexes(this);
    },
  );

  /// فهارس على حقول البحث والفلترة الأكثر استخدامًا في التقارير
  /// والمحاسبة والمخزون. تُنفذ بـ IF NOT EXISTS فهي آمنة عند التكرار
  /// وعند الترحيل من أي إصدار سابق، ولا تمس البيانات إطلاقًا.
  static Future<void> _createPerformanceIndexes(AppDatabase db) async {
    const statements = <String>[
      // الفواتير: بحث برقم الفاتورة، فلترة بالعميل والحالة والتواريخ.
      'CREATE INDEX IF NOT EXISTS idx_invoices_number ON invoices (number)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_party ON invoices (party_id)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_status ON invoices (status)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_issued ON invoices (issued_at)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_due ON invoices (due_at)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_kind_issued ON invoices (kind, issued_at)',
      // بنود الفواتير وحركات المخزون: تجميعات حسب الفاتورة والصنف.
      'CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_invoice_items_product ON invoice_items (product_id)',
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_product ON stock_movements (product_id)',
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_invoice ON stock_movements (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_created ON stock_movements (created_at)',
      // المحاسبة: قيود حسب الطرف والفاتورة والتاريخ، وسطور حسب القيد والحساب.
      'CREATE INDEX IF NOT EXISTS idx_journal_entries_party ON journal_entries (party_id)',
      'CREATE INDEX IF NOT EXISTS idx_journal_entries_invoice ON journal_entries (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_journal_entries_occurred ON journal_entries (occurred_at)',
      'CREATE INDEX IF NOT EXISTS idx_journal_lines_entry ON journal_lines (entry_id)',
      'CREATE INDEX IF NOT EXISTS idx_journal_lines_account ON journal_lines (account_id)',
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_party ON cash_movements (party_id)',
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_invoice ON cash_movements (invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_occurred ON cash_movements (occurred_at)',
      // المشاريع والصيانة والمراسلة: فلترة تشغيلية متكررة.
      'CREATE INDEX IF NOT EXISTS idx_project_tasks_project ON project_tasks (project_id)',
      'CREATE INDEX IF NOT EXISTS idx_project_expenses_project ON project_expenses (project_id)',
      'CREATE INDEX IF NOT EXISTS idx_maintenance_customer ON maintenance_orders (customer_id)',
      'CREATE INDEX IF NOT EXISTS idx_maintenance_status ON maintenance_orders (status)',
      'CREATE INDEX IF NOT EXISTS idx_maintenance_promised ON maintenance_orders (promised_at)',
      'CREATE INDEX IF NOT EXISTS idx_message_log_reference ON message_log (reference_type, reference_id)',
      'CREATE INDEX IF NOT EXISTS idx_message_log_created ON message_log (created_at)',
    ];
    for (final statement in statements) {
      await db.customStatement(statement);
    }
  }
}

/// فتح متزامن للاختبارات على المنصات الأصلية فقط.
/// على الويب يُستبدل بـ openMemoryDatabaseAsync + withExecutor.
QueryExecutor _openSyncMemory() {
  // تُستدعى openMemoryDatabaseImpl عبر الاستيراد الشرطي في memory_database
  // لكن نوعها يختلف حسب المنصة؛ نستخدم المنفّذ غير المتزامن عند الحاجة
  // عبر LazyDatabase كغلاف آمن لكل المنصات.
  return LazyDatabase(() async => await openMemoryDatabaseAsync());
}
