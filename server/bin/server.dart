import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:modern_tech_erp_api/api.dart';
import 'package:modern_tech_erp_api/database.dart';

/// تشغيل خادم API التقنية الحديثة ERP.
///
/// المتغيرات البيئية:
/// - `PORT` (افتراضي 8080)
/// - `API_KEY` مفتاح مصادقة الطلبات (مطلوب في الإنتاج)
/// - `DATABASE_PATH` مسار ملف SQLite (افتراضي erp.db بجانب الخادم)
Future<void> main(List<String> args) async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  final apiKey = Platform.environment['API_KEY'] ?? 'dev-key-change-me';
  final dbPath =
      Platform.environment['DATABASE_PATH'] ??
      '${File(Platform.script.toFilePath()).parent.path}/erp.db';
  if (apiKey == 'dev-key-change-me') {
    stderr.writeln(
      'تنبيه: API_KEY غير مضبوط، يُستخدم مفتاح تطوير مؤقت. '
      'اضبط API_KEY في Railway قبل الإنتاج.',
    );
  }

  final db = ApiDatabase.file(dbPath);
  final ctx = ApiContext(db: db, apiKeyHash: hashToken(apiKey));
  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addHandler(buildApiHandler(ctx));

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln('API listening on port ${server.port}');
}
