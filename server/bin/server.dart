import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:modern_tech_erp_api/api.dart';
import 'package:modern_tech_erp_api/database.dart';
import 'package:modern_tech_erp_api/report_analysis_client.dart';

/// تشغيل خادم API التقنية الحديثة ERP.
///
/// المتغيرات البيئية:
/// - `PORT` (افتراضي 8080)
/// - `API_KEY` مفتاح مصادقة الطلبات (مطلوب في الإنتاج)
/// - `DATABASE_PATH` مسار ملف SQLite (افتراضي erp.db بجانب الخادم)
/// - `GOOGLE_API_KEY` (اختياري) اعتماد Gemini؛ لا يصل إلى تطبيق Flutter
/// - `GEMINI_MODEL` (افتراضي gemini-helium)
/// - `GEMINI_WORKER_PORT` (افتراضي 8765، loopback فقط)
/// - `AI_MAX_REQUESTS_PER_HOUR` (افتراضي 30؛ الصفر يعطل التحليل)
/// - `ALLOWED_ORIGINS` قائمة مصادر مفصولة بفواصل؛ الافتراضي لا يسمح بـCORS
Future<void> main(List<String> args) async {
  final env = Platform.environment;
  final port = _intEnv(env, 'PORT', 8080, min: 1, max: 65535);
  final apiKey = env['API_KEY'] ?? 'dev-key-change-me';
  final dbPath =
      env['DATABASE_PATH'] ??
      '${File(Platform.script.toFilePath()).parent.path}/erp.db';
  final workerPort = _intEnv(
    env,
    'GEMINI_WORKER_PORT',
    8765,
    min: 1,
    max: 65535,
  );
  final aiLimit = _intEnv(
    env,
    'AI_MAX_REQUESTS_PER_HOUR',
    30,
    min: 0,
    max: 10000,
  );
  final allowedOrigins = _parseAllowedOrigins(env['ALLOWED_ORIGINS'] ?? '');

  if (apiKey == 'dev-key-change-me') {
    stderr.writeln(
      'تنبيه: API_KEY غير مضبوط، يُستخدم مفتاح تطوير مؤقت. '
      'اضبط API_KEY في Railway قبل الإنتاج.',
    );
  }

  final db = ApiDatabase.file(dbPath);
  Process? geminiWorker;
  ReportAnalysisClient? reportAnalysisClient;
  try {
    final googleApiKey = (env['GOOGLE_API_KEY'] ?? '').trim();
    if (googleApiKey.isNotEmpty) {
      final workerScript =
          '${File.fromUri(Platform.script).parent.parent.path}/gemini/worker.py';
      if (!await File(workerScript).exists()) {
        throw StateError('ملف عامل Gemini غير موجود في: $workerScript');
      }
      geminiWorker = await Process.start(
        env['PYTHON'] ?? 'python3',
        [workerScript],
        includeParentEnvironment: false,
        environment: {
          'PATH': env['PATH'] ?? '/usr/local/bin:/usr/bin:/bin',
          'HOME': env['HOME'] ?? '/tmp',
          'PYTHONUNBUFFERED': '1',
          'GOOGLE_API_KEY': googleApiKey,
          'GEMINI_MODEL': (env['GEMINI_MODEL'] ?? '').trim().isEmpty
              ? 'gemini-helium'
              : env['GEMINI_MODEL']!.trim(),
          'GEMINI_WORKER_PORT': '$workerPort',
          'LOG_LEVEL': env['LOG_LEVEL'] ?? 'WARNING',
        },
      );
      geminiWorker.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => stdout.writeln('[gemini-worker] $line'));
      geminiWorker.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => stderr.writeln('[gemini-worker] $line'));
      await _waitForGeminiWorker(geminiWorker, workerPort);
      reportAnalysisClient = ReportAnalysisClient(
        endpoint: Uri.parse('http://127.0.0.1:$workerPort/analyze'),
      );
      stdout.writeln('خدمة تحليل التقارير مهيأة عبر عامل loopback.');
    } else {
      stdout.writeln(
        'تحليل Gemini غير مهيأ؛ لا توجد اتصالات بالمزود حتى ضبط GOOGLE_API_KEY.',
      );
    }

    final ctx = ApiContext(
      db: db,
      apiKeyHash: hashToken(apiKey),
      reportAnalyzer: reportAnalysisClient?.analyze,
      diagnosticAnalyzer: reportAnalysisClient?.analyzeDiagnostics,
      aiMaxRequestsPerHour: aiLimit,
      allowedOrigins: allowedOrigins,
    );
    final handler = const Pipeline()
        .addMiddleware(logRequests())
        .addHandler(buildApiHandler(ctx));

    final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    stdout.writeln('API listening on port ${server.port}');
    await _waitForTerminationSignal();
    await server.close(force: true);
  } finally {
    reportAnalysisClient?.close();
    final worker = geminiWorker;
    if (worker != null) {
      worker.kill();
      try {
        await worker.exitCode.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        worker.kill(ProcessSignal.sigkill);
      }
    }
    await db.close();
  }
}

Future<void> _waitForTerminationSignal() async {
  final received = Completer<void>();
  void onSignal(ProcessSignal signal) {
    if (!received.isCompleted) received.complete();
  }

  final intSubscription = ProcessSignal.sigint.watch().listen(onSignal);
  final termSubscription = ProcessSignal.sigterm.watch().listen(onSignal);
  try {
    await received.future;
  } finally {
    await intSubscription.cancel();
    await termSubscription.cancel();
  }
}

int _intEnv(
  Map<String, String> env,
  String key,
  int fallback, {
  required int min,
  required int max,
}) {
  final raw = env[key];
  if (raw == null || raw.trim().isEmpty) return fallback;
  final parsed = int.tryParse(raw.trim());
  if (parsed == null || parsed < min || parsed > max) {
    throw FormatException('$key يجب أن يكون عددًا بين $min و$max.');
  }
  return parsed;
}

Set<String> _parseAllowedOrigins(String raw) {
  final entries = raw
      .split(',')
      .map((entry) => entry.trim())
      .where((entry) => entry.isNotEmpty)
      .toList();
  if (entries.contains('*')) {
    if (entries.length != 1) {
      throw const FormatException(
        'استخدم * وحدها أو قائمة مصادر محددة، ولا تجمعهما.',
      );
    }
    return {'*'};
  }

  final origins = <String>{};
  for (final entry in entries) {
    final uri = Uri.tryParse(entry);
    if (uri == null ||
        !uri.hasAuthority ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw FormatException('مصدر CORS غير صالح: $entry');
    }
    if (uri.scheme == 'http' &&
        !const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)) {
      throw FormatException('يسمح بـHTTP لمصادر localhost فقط: $entry');
    }
    origins.add('${uri.scheme}://${uri.authority}');
  }
  return origins;
}

Future<void> _waitForGeminiWorker(Process worker, int port) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(milliseconds: 700);
  var exited = false;
  var exitCode = -1;
  worker.exitCode.then((code) {
    exited = true;
    exitCode = code;
  });
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  try {
    while (DateTime.now().isBefore(deadline)) {
      if (exited) {
        throw StateError(
          'توقف عامل Gemini أثناء بدء التشغيل (exit $exitCode).',
        );
      }
      try {
        final request = await client
            .getUrl(Uri.parse('http://127.0.0.1:$port/health'))
            .timeout(const Duration(seconds: 1));
        final response = await request.close().timeout(
          const Duration(seconds: 1),
        );
        await response.drain<void>().timeout(const Duration(seconds: 1));
        if (response.statusCode == HttpStatus.ok) return;
      } on TimeoutException {
        // يعاد الفحص خلال مهلة بدء التشغيل المحددة.
      } on SocketException {
        // العامل لم يبدأ الاستماع بعد.
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  } finally {
    client.close(force: true);
  }
  worker.kill();
  throw StateError('لم يصبح عامل Gemini جاهزًا خلال 10 ثوانٍ.');
}
