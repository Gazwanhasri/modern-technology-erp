import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// أخطاء بوابة التحليل الداخلية؛ لا تحتوي على المفتاح أو جسم التقرير.
class ReportAnalysisGatewayException implements Exception {
  const ReportAnalysisGatewayException(this.statusCode);

  final int statusCode;
}

/// عميل للخدمة الداخلية العاملة على loopback، غير مكشوفة للإنترنت.
class ReportAnalysisClient {
  ReportAnalysisClient({
    HttpClient? httpClient,
    Uri? endpoint,
    Duration timeout = const Duration(seconds: 45),
  }) : _httpClient = httpClient ?? HttpClient(),
       _ownsClient = httpClient == null,
       _endpoint = endpoint ?? Uri.parse('http://127.0.0.1:8765/analyze'),
       _timeout = timeout {
    _httpClient.connectionTimeout = const Duration(seconds: 5);
    _httpClient.idleTimeout = const Duration(seconds: 10);
  }

  final HttpClient _httpClient;
  final bool _ownsClient;
  final Uri _endpoint;
  final Duration _timeout;

  Future<Map<String, dynamic>> analyze(Map<String, dynamic> payload) =>
      _post(payload, _endpoint);

  Future<Map<String, dynamic>> analyzeDiagnostics(
    Map<String, dynamic> payload,
  ) => _post(payload, _endpoint.replace(path: '/analyze-diagnostics'));

  Future<Map<String, dynamic>> _post(
    Map<String, dynamic> payload,
    Uri endpoint,
  ) async {
    try {
      final request = await _httpClient.postUrl(endpoint).timeout(_timeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(_timeout);
      final raw = await utf8.decoder.bind(response).join().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok || raw.length > 16 * 1024) {
        throw ReportAnalysisGatewayException(response.statusCode);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('استجابة محرك التحليل غير صالحة');
      }
      return Map<String, dynamic>.from(decoded);
    } on ReportAnalysisGatewayException {
      rethrow;
    } on TimeoutException {
      throw const ReportAnalysisGatewayException(HttpStatus.gatewayTimeout);
    } on SocketException {
      throw const ReportAnalysisGatewayException(HttpStatus.badGateway);
    } on FormatException {
      throw const ReportAnalysisGatewayException(HttpStatus.badGateway);
    }
  }

  void close() {
    if (_ownsClient) _httpClient.close(force: true);
  }
}
