import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'memory_database.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// قاعدة بيانات التطبيق المحلية (SQLite عبر Drift).
///
/// على الويب تُفتح نسخة WASM فوق OPFS (وIndexedDB احتياطيًا) فيبقى
/// التخزين على جهاز المستخدم؛ وعلى Android/Windows ملف SQLite محلي.
@DriftDatabase(tables: [Customers, Suppliers, Products])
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

  /// قاعدة ذاكرية للاختبارات. على الويب تحتاج تحميل sqlite3.wasm أولًا
  /// عبر [openMemoryDatabase] ثم تمرير النتيجة هنا.
  AppDatabase.inMemory() : super(openMemoryDatabase());

  /// قاعدة بمنفّذ جاهز (لاختبارات الويب حيث الفتح غير متزامن).
  AppDatabase.withExecutor(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
