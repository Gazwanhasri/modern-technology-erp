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
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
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
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

/// فتح متزامن للاختبارات على المنصات الأصلية فقط.
/// على الويب يُستبدل بـ openMemoryDatabaseAsync + withExecutor.
QueryExecutor _openSyncMemory() {
  // تُستدعى openMemoryDatabaseImpl عبر الاستيراد الشرطي في memory_database
  // لكن نوعها يختلف حسب المنصة؛ نستخدم المنفّذ غير المتزامن عند الحاجة
  // عبر LazyDatabase كغلاف آمن لكل المنصات.
  return LazyDatabase(() async => await openMemoryDatabaseAsync());
}
