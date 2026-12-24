import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// غلاف مستقل للنسخ المحلية المشفرة؛ النسخ المرسلة لخادم المزامنة تبقى
/// بصيغتها الداخلية حتى لا يتغير عقد الـ API أو توافق الخادم.
class BackupEncryptionService {
  static const format = 'modern-tech-erp-encrypted-backup';
  static const formatVersion = 1;
  static const minimumPasswordLength = 12;
  static const _saltLength = 16;
  static const _nonceLength = 12;
  static const _tagLength = 16;
  static const _maxEncodedLength = 100 * 1024 * 1024;

  static const _memoryKiB = 19 * 1024;
  static const _parallelism = 1;
  static const _iterations = 2;
  static const _keyLength = 32;

  static final _kdf = Argon2id(
    memory: _memoryKiB,
    parallelism: _parallelism,
    iterations: _iterations,
    hashLength: _keyLength,
  );
  static final _cipher = AesGcm.with256bits();

  final Random _secureRandom = Random.secure();

  /// تشفير نسخة JSON كاملة؛ لا يُصدّر النص الصريح من هذه الواجهة.
  Future<String> encryptToJson(
    Map<String, dynamic> backup, {
    required String password,
  }) async {
    _validatePasswordForExport(password);
    final salt = _randomBytes(_saltLength);
    final nonce = _randomBytes(_nonceLength);
    final key = await _kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final clearText = utf8.encode(jsonEncode(backup));
    final secretBox = await _cipher.encrypt(
      clearText,
      secretKey: key,
      nonce: nonce,
      aad: _associatedData,
    );
    return jsonEncode({
      ..._header,
      'salt': base64Url.encode(salt).replaceAll('=', ''),
      'nonce': base64Url.encode(secretBox.nonce).replaceAll('=', ''),
      'ciphertext': base64Url.encode(secretBox.cipherText).replaceAll('=', ''),
      'tag': base64Url.encode(secretBox.mac.bytes).replaceAll('=', ''),
    });
  }

  /// فك الغلاف المشفر والتحقق من وسم المصادقة قبل إرجاع أي بيانات.
  /// معاملات KDF ثابتة ومقيدة لمنع ملفات مصممة لاستهلاك موارد مفرط.
  Future<Map<String, dynamic>> decryptFromJson(
    String encoded, {
    required String password,
  }) async {
    if (encoded.length > _maxEncodedLength) {
      throw const FormatException('حجم النسخة المشفرة أكبر من الحد المسموح.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException {
      rethrow;
    }
    if (decoded is! Map) {
      throw const FormatException('غلاف النسخة المشفرة غير صالح.');
    }
    final envelope = Map<String, dynamic>.from(decoded);
    if (!_hasSupportedHeader(envelope)) {
      throw const FormatException('صيغة أو إصدار النسخة المشفرة غير مدعوم.');
    }

    final salt = _decodeBase64(envelope['salt'], 'salt', _saltLength);
    final nonce = _decodeBase64(envelope['nonce'], 'nonce', _nonceLength);
    final ciphertext = _decodeBase64(envelope['ciphertext'], 'ciphertext');
    final tag = _decodeBase64(envelope['tag'], 'tag', _tagLength);
    if (ciphertext.isEmpty) {
      throw const FormatException('محتوى النسخة المشفرة فارغ.');
    }

    final key = await _kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final List<int> clearText;
    try {
      clearText = await _cipher.decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
        secretKey: key,
        aad: _associatedData,
      );
    } catch (_) {
      throw const FormatException(
        'تعذر فك النسخة: كلمة المرور خاطئة أو البيانات عُدّلت.',
      );
    }

    try {
      final payload = jsonDecode(utf8.decode(clearText));
      if (payload is! Map) {
        throw const FormatException('محتوى النسخة بعد فك التشفير غير صالح.');
      }
      return Map<String, dynamic>.from(payload);
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('محتوى النسخة بعد فك التشفير غير صالح.');
    }
  }

  static bool isEncryptedEnvelope(Map<String, dynamic> value) =>
      value['format'] == format;

  Map<String, dynamic> get _header => {
    'format': format,
    'formatVersion': formatVersion,
    'kdf': 'Argon2id',
    'kdfParameters': {
      'memoryKiB': _memoryKiB,
      'parallelism': _parallelism,
      'iterations': _iterations,
      'keyLength': _keyLength,
    },
    'cipher': 'AES-256-GCM',
  };

  List<int> get _associatedData => utf8.encode(jsonEncode(_header));

  bool _hasSupportedHeader(Map<String, dynamic> envelope) {
    final header = _header;
    if (envelope['format'] != format ||
        envelope['formatVersion'] != formatVersion ||
        envelope['kdf'] != header['kdf'] ||
        envelope['cipher'] != header['cipher']) {
      return false;
    }
    final parameters = envelope['kdfParameters'];
    final expected = header['kdfParameters'] as Map<String, int>;
    if (parameters is! Map || parameters.length != expected.length) {
      return false;
    }
    return expected.entries.every(
      (entry) => parameters[entry.key] == entry.value,
    );
  }

  void _validatePasswordForExport(String password) {
    if (password.runes.length < minimumPasswordLength ||
        password.trim().runes.length < minimumPasswordLength) {
      throw ArgumentError.value(
        password,
        'password',
        'استخدم عبارة مرور لا تقل عن 12 محرفًا غير المسافات الطرفية.',
      );
    }
  }

  List<int> _randomBytes(int length) => [
    for (var i = 0; i < length; i++) _secureRandom.nextInt(256),
  ];

  List<int> _decodeBase64(dynamic value, String field, [int? exactLength]) {
    if (value is! String || value.isEmpty || value.length > _maxEncodedLength) {
      throw FormatException('حقل $field في النسخة المشفرة غير صالح.');
    }
    try {
      final bytes = base64Url.decode(base64Url.normalize(value));
      if (exactLength != null && bytes.length != exactLength) {
        throw FormatException('طول حقل $field في النسخة المشفرة غير صالح.');
      }
      return bytes;
    } on FormatException {
      rethrow;
    } on Object {
      throw FormatException('ترميز حقل $field في النسخة المشفرة غير صالح.');
    }
  }
}
