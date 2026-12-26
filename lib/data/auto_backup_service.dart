import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'app_database.dart';
import 'backup_encryption_service.dart';
import 'backup_service.dart';

/// النسخ الاحتياطي الآلي المشفّر (مهارة perf-and-backup-ops).
///
/// عند تفعيله يحفظ عبارة المرور مرة واحدة في التخزين الآمن للمنصة، ثم
/// ينشئ نسخة مشفرة يوميًا في مجلد `backups` داخل مجلد بيانات التطبيق
/// (AppData على ويندوز)، مع الاحتفاظ بآخر [keepLast] نسخ وحذف الأقدم.
/// على الويب لا يوجد نظام ملفات محلي؛ تعود الدوال بنتائج «غير متاح».
class AutoBackupService {
  AutoBackupService({
    required this.database,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final AppDatabase database;
  final FlutterSecureStorage _secureStorage;

  static const _enabledKey = 'auto_backup_enabled';
  static const _passwordKey = 'auto_backup_password';
  static const _lastRunKey = 'auto_backup_last_run';
  static const keepLast = 30;

  bool get isSupported => !kIsWeb;

  Future<bool> isEnabled() async {
    if (!isSupported) return false;
    try {
      return await _secureStorage.read(key: _enabledKey) == 'true' &&
          await _password() != null;
    } catch (_) {
      return false;
    }
  }

  /// تفعيل النسخ الآلي بعبارة مرور تُحفظ في التخزين الآمن فقط.
  Future<void> enable(String password) async {
    if (!isSupported) {
      throw UnsupportedError(
        'النسخ الآلي متاح في نسخة سطح المكتب والهاتف فقط.',
      );
    }
    if (password.runes.length < BackupEncryptionService.minimumPasswordLength) {
      throw ArgumentError(
        'استخدم عبارة مرور لا تقل عن ${BackupEncryptionService.minimumPasswordLength} محرفًا.',
      );
    }
    await _secureStorage.write(key: _passwordKey, value: password);
    await _secureStorage.write(key: _enabledKey, value: 'true');
  }

  /// إيقاف النسخ الآلي وحذف عبارة المرور المحفوظة.
  Future<void> disable() async {
    if (!isSupported) return;
    await _secureStorage.delete(key: _passwordKey);
    await _secureStorage.delete(key: _enabledKey);
    await _secureStorage.delete(key: _lastRunKey);
  }

  Future<DateTime?> lastRun() async {
    if (!isSupported) return null;
    try {
      final raw = await _secureStorage.read(key: _lastRunKey);
      return raw == null ? null : DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  /// مجلد النسخ الآلي داخل مجلد بيانات التطبيق (يبقى بعد تحديث البرنامج).
  Future<Directory> backupDirectory() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}backups');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// إنشاء نسخة مشفرة الآن. يُعيد مسار الملف المنشأ.
  Future<String> createBackupNow() async {
    if (!isSupported) {
      throw UnsupportedError(
        'النسخ الآلي متاح في نسخة سطح المكتب والهاتف فقط.',
      );
    }
    final password = await _password();
    if (password == null) {
      throw StateError('النسخ الآلي غير مفعّل.');
    }
    final dir = await backupDirectory();
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File(
      '${dir.path}${Platform.pathSeparator}auto-backup-$stamp.mtbak',
    );
    final encoded = await BackupEncryptionService().encryptToJson(
      await BackupService(database).exportAll(),
      password: password,
    );
    await file.writeAsString(encoded, flush: true);
    await _pruneOldBackups(dir);
    await _secureStorage.write(
      key: _lastRunKey,
      value: DateTime.now().toUtc().toIso8601String(),
    );
    return file.path;
  }

  /// نسخة اليوم إن لم توجد بعد؛ تُستدعى عند فتح التطبيق.
  Future<String?> runDailyIfNeeded() async {
    if (!await isEnabled()) return null;
    final last = await lastRun();
    final now = DateTime.now();
    final alreadyToday =
        last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
    if (alreadyToday) return null;
    return createBackupNow();
  }

  /// قائمة النسخ الآلي الحالية مرتبة من الأحدث للأقدم.
  Future<List<File>> listBackups() async {
    if (!isSupported) return const [];
    final dir = await backupDirectory();
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.mtbak'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<String?> _password() async {
    try {
      final value = await _secureStorage.read(key: _passwordKey);
      return (value != null && value.isNotEmpty) ? value : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pruneOldBackups(Directory dir) async {
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.mtbak'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    for (final old in files.skip(keepLast)) {
      try {
        await old.delete();
      } catch (_) {
        // حذف فاشل لملف واحد لا يوقف النسخ؛ سيُعاد المحاولة لاحقًا.
      }
    }
  }

  /// ترميز محتوى نسخة آلي لاستخدامه في الاختبارات والأدوات.
  static String encodeForTool(Map<String, dynamic> backup) =>
      jsonEncode(backup);
}
