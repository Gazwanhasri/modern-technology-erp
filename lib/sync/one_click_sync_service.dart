import '../app/sync_settings.dart';
import '../data/backup_service.dart';
import '../data/app_database.dart';
import 'sync_client.dart';

enum SyncStep { checking, status, pulling, resolvingConflict, pushing, done }

class OneClickSyncResult {
  const OneClickSyncResult({
    required this.pulledRows,
    required this.pushedRows,
    required this.serverRevision,
    required this.baselineSaved,
    required this.conflictRetried,
    this.cancelled = false,
  });

  final int pulledRows;
  final int pushedRows;
  final int serverRevision;
  final bool baselineSaved;
  final bool conflictRetried;
  final bool cancelled;

  String get summary {
    if (cancelled) return 'أُلغيت المزامنة قبل دمج بيانات الخادم';
    final parts = <String>[];
    if (pulledRows > 0) parts.add('دُمج $pulledRows صفاً من الخادم');
    if (conflictRetried) parts.add('حُلّ تعارض revision تلقائياً');
    parts.add('رُفع $pushedRows صفاً إلى الخادم');
    parts.add('revision $serverRevision');
    if (!baselineSaved) {
      parts.add('تنبيه: تغيرت إعدادات الخادم فلم يُحفظ baseline');
    }
    return parts.join(' • ');
  }
}

class OneClickSyncService {
  OneClickSyncService({
    required this.database,
    required this.syncSettings,
    SyncClient? client,
    this.maxConflictRetries = 0,
    bool Function(Object error)? isConflictError,
  }) : _client = client ?? SyncClient(syncSettings),
       _ownsClient = client == null,
       _isConflictError = isConflictError ?? _defaultIsConflictError;

  final AppDatabase database;
  final SyncSettings syncSettings;
  final SyncClient _client;
  final bool _ownsClient;
  final int maxConflictRetries;
  final bool Function(Object error) _isConflictError;

  static Future<OneClickSyncResult>? _activeSync;

  void close() {
    if (_ownsClient) _client.close();
  }

  static bool _defaultIsConflictError(Object error) {
    return error is SyncConflictException;
  }

  void _ensureTargetUnchanged(String expectedIdentity) {
    if (syncSettings.connectionIdentity != expectedIdentity) {
      throw StateError(
        'تغيرت إعدادات الخادم أثناء المزامنة؛ أوقفت العملية لحماية البيانات',
      );
    }
  }

  Future<OneClickSyncResult> syncNow({
    void Function(SyncStep step, String message)? onProgress,
    Future<bool> Function(int serverRevision)? confirmMerge,
  }) {
    final existing = _activeSync;
    if (existing != null) {
      throw StateError('هناك عملية مزامنة جارية بالفعل، انتظر اكتمالها');
    }

    final future = _runProtected(
      onProgress: onProgress,
      confirmMerge: confirmMerge,
    );
    _activeSync = future;
    return future.whenComplete(() {
      if (identical(_activeSync, future)) {
        _activeSync = null;
      }
    });
  }

  Future<OneClickSyncResult> _runProtected({
    void Function(SyncStep step, String message)? onProgress,
    Future<bool> Function(int serverRevision)? confirmMerge,
  }) async {
    final expectedIdentity = syncSettings.connectionIdentity;
    final backupService = BackupService(database);

    onProgress?.call(SyncStep.checking, 'جاري فحص الاتصال...');
    final health = await _client.checkConnection();
    if (!health.ok) throw StateError(health.message);
    _ensureTargetUnchanged(expectedIdentity);

    onProgress?.call(SyncStep.status, 'جاري مقارنة نسخة الخادم...');
    final status = await _client.fetchStatus();
    _ensureTargetUnchanged(expectedIdentity);

    final localRevision = syncSettings.serverRevision;
    final needsPull =
        (localRevision == null && status.totalRows > 0) ||
        (localRevision != null && status.revision != localRevision);

    var pulledRows = 0;
    if (needsPull) {
      final ok = confirmMerge != null && await confirmMerge(status.revision);
      if (!ok) {
        return OneClickSyncResult(
          pulledRows: 0,
          pushedRows: 0,
          serverRevision: status.revision,
          baselineSaved: false,
          conflictRetried: false,
          cancelled: true,
        );
      }

      pulledRows += await _pullAndMerge(
        backupService: backupService,
        expectedIdentity: expectedIdentity,
        onProgress: onProgress,
        step: SyncStep.pulling,
        message: 'جاري تنزيل ودمج تحديثات الخادم...',
      );
    }

    var attempt = 0;
    var conflictRetried = false;

    while (true) {
      _ensureTargetUnchanged(expectedIdentity);
      onProgress?.call(SyncStep.pushing, 'جاري رفع بيانات الجهاز...');
      final localBackup = await backupService.exportAll();

      try {
        final pushed = await _client.pushBackup(localBackup);
        onProgress?.call(SyncStep.done, 'اكتملت المزامنة');
        return OneClickSyncResult(
          pulledRows: pulledRows,
          pushedRows: pushed.imported,
          serverRevision: pushed.serverRevision,
          baselineSaved: pushed.baselineSaved,
          conflictRetried: conflictRetried,
        );
      } catch (e) {
        if (!_isConflictError(e) || attempt >= maxConflictRetries) {
          rethrow;
        }
        attempt++;
        final latest = await _client.fetchStatus();
        _ensureTargetUnchanged(expectedIdentity);
        if (confirmMerge == null || !await confirmMerge(latest.revision)) {
          rethrow;
        }
        conflictRetried = true;
        pulledRows += await _pullAndMerge(
          backupService: backupService,
          expectedIdentity: expectedIdentity,
          onProgress: onProgress,
          step: SyncStep.resolvingConflict,
          message: 'تم رصد تحديث جديد من جهاز آخر، جاري الدمج وإعادة الرفع...',
        );
      }
    }
  }

  Future<int> _pullAndMerge({
    required BackupService backupService,
    required String expectedIdentity,
    required SyncStep step,
    required String message,
    void Function(SyncStep step, String message)? onProgress,
  }) async {
    _ensureTargetUnchanged(expectedIdentity);
    onProgress?.call(step, message);
    final pulled = await _client.pullBackup();
    _ensureTargetUnchanged(expectedIdentity);

    final errors = backupService.validateBackup(pulled.backup);
    if (errors.isNotEmpty) {
      throw FormatException('نسخة الخادم غير صالحة: ${errors.join('، ')}');
    }

    final count = await backupService.importBackup(pulled.backup);
    await _client.recordPulledBackupApplied(pulled);
    return count;
  }
}
