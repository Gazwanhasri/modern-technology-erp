import 'package:drift/drift.dart';

import 'app_database_stub.dart'
    if (dart.library.js_interop) 'app_database_web.dart'
    if (dart.library.io) 'app_database_native.dart';

/// فتح قاعدة ذاكرية للاختبارات على المنصة الحالية.
/// على Android/Windows متزامن؛ على الويب غير متزامن (تحميل WASM).
Future<QueryExecutor> openMemoryDatabaseAsync() async {
  final Object result = openMemoryDatabaseImpl();
  if (result is Future<QueryExecutor>) return await result;
  return result as QueryExecutor;
}
