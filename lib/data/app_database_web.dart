import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:sqlite3/wasm.dart';

/// على الويب: قاعدة WASM ذاكرية للاختبارات فقط.
/// تحميل sqlite3.wasm من نفس مصدر التطبيق.
Future<QueryExecutor> openMemoryDatabaseImpl() async {
  final sqlite3 = await WasmSqlite3.loadFromUrl(Uri.parse('sqlite3.wasm'));
  return WasmDatabase.inMemory(sqlite3);
}
