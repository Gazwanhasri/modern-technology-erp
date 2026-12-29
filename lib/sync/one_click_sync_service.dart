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
    if (cancelled) return 'Ø£ÙÙ„ØºÙŠØª Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø© Ø¯ÙˆÙ† ØªØ¹Ø¯ÙŠÙ„ Ø§Ù„Ø¨ÙŠØ§Ù†Ø§Øª Ø§Ù„Ù…Ø­Ù„ÙŠØ©';
    final parts = <String>[];
    if (pulledRows > 0) parts.add('Ø¯ÙÙ…Ø¬ $pulledRows ØµÙØ§Ù‹ Ù…Ù† Ø§Ù„Ø®Ø§Ø¯Ù…');
    if (conflictRetried) parts.add('Ø­ÙÙ„Ù‘ ØªØ¹Ø§Ø±Ø¶ revision ØªÙ„Ù‚Ø§Ø¦ÙŠØ§Ù‹');
    parts.add('Ø±ÙÙØ¹ $pushedRows ØµÙØ§Ù‹ Ø¥Ù„Ù‰ Ø§Ù„Ø®Ø§Ø¯Ù…');
    parts.add('revision $serverRevision');
    if (!baselineSaved) {
      parts.add('ØªÙ†Ø¨ÙŠÙ‡: ØªØºÙŠØ±Øª Ø¥Ø¹Ø¯Ø§Ø¯Ø§Øª Ø§Ù„Ø®Ø§Ø¯Ù… ÙÙ„Ù… ÙŠÙØ­ÙØ¸ baseline');
    }
    return parts.join(' â€¢ ');
  }
}

class OneClickSyncService {
  OneClickSyncService({
    required this.database,
    required this.syncSettings,
    SyncClient? client,
    this.maxConflictRetries = 1,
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
    final text = error.toString().toLowerCase();
    return text.contains('409') || text.contains('sync_conflict');
  }

  void _ensureTargetUnchanged(String expectedIdentity) {
    if (syncSettings.connectionIdentity != expectedIdentity) {
      throw StateError(
        'ØªØºÙŠØ±Øª Ø¥Ø¹Ø¯Ø§Ø¯Ø§Øª Ø§Ù„Ø®Ø§Ø¯Ù… Ø£Ø«Ù†Ø§Ø¡ Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø©Ø› Ø£ÙˆÙ‚ÙØª Ø§Ù„Ø¹Ù…Ù„ÙŠØ© Ù„Ø­Ù…Ø§ÙŠØ© Ø§Ù„Ø¨ÙŠØ§Ù†Ø§Øª',
      );
    }
  }

  Future<OneClickSyncResult> syncNow({
    void Function(SyncStep step, String message)? onProgress,
    Future<bool> Function(int serverRevision)? confirmInitialMerge,
  }) {
    final existing = _activeSync;
    if (existing != null) {
      throw StateError('Ù‡Ù†Ø§Ùƒ Ø¹Ù…Ù„ÙŠØ© Ù…Ø²Ø§Ù…Ù†Ø© Ø¬Ø§Ø±ÙŠØ© Ø¨Ø§Ù„ÙØ¹Ù„ØŒ Ø§Ù†ØªØ¸Ø± Ø§ÙƒØªÙ…Ø§Ù„Ù‡Ø§');
    }

    final future = _runProtected(
      onProgress: onProgress,
      confirmInitialMerge: confirmInitialMerge,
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
    Future<bool> Function(int serverRevision)? confirmInitialMerge,
  }) async {
    final expectedIdentity = syncSettings.connectionIdentity;
    final backupService = BackupService(database);

    onProgress?.call(SyncStep.checking, 'Ø¬Ø§Ø±ÙŠ ÙØ­Øµ Ø§Ù„Ø§ØªØµØ§Ù„...');
    final health = await _client.checkConnection();
    if (!health.ok) throw StateError(health.message);
    _ensureTargetUnchanged(expectedIdentity);

    onProgress?.call(SyncStep.status, 'Ø¬Ø§Ø±ÙŠ Ù…Ù‚Ø§Ø±Ù†Ø© Ù†Ø³Ø®Ø© Ø§Ù„Ø®Ø§Ø¯Ù…...');
    final status = await _client.fetchStatus();
    _ensureTargetUnchanged(expectedIdentity);

    final localRevision = syncSettings.serverRevision;
    final needsPull =
        (localRevision == null && status.totalRows > 0) ||
        (localRevision != null && status.revision != localRevision);

    var pulledRows = 0;
    if (needsPull) {
      if (localRevision == null && confirmInitialMerge != null) {
        final ok = await confirmInitialMerge(status.revision);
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
      }

      pulledRows += await _pullAndMerge(
        backupService: backupService,
        expectedIdentity: expectedIdentity,
        onProgress: onProgress,
        step: SyncStep.pulling,
        message: 'Ø¬Ø§Ø±ÙŠ ØªÙ†Ø²ÙŠÙ„ ÙˆØ¯Ù…Ø¬ ØªØ­Ø¯ÙŠØ«Ø§Øª Ø§Ù„Ø®Ø§Ø¯Ù…...',
      );
    }

    var attempt = 0;
    var conflictRetried = false;

    while (true) {
      _ensureTargetUnchanged(expectedIdentity);
      onProgress?.call(SyncStep.pushing, 'Ø¬Ø§Ø±ÙŠ Ø±ÙØ¹ Ø¨ÙŠØ§Ù†Ø§Øª Ø§Ù„Ø¬Ù‡Ø§Ø²...');
      final localBackup = await backupService.exportAll();

      try {
        final pushed = await _client.pushBackup(localBackup);
        onProgress?.call(SyncStep.done, 'Ø§ÙƒØªÙ…Ù„Øª Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø©');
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
        conflictRetried = true;
        pulledRows += await _pullAndMerge(
          backupService: backupService,
          expectedIdentity: expectedIdentity,
          onProgress: onProgress,
          step: SyncStep.resolvingConflict,
          message: 'ØªÙ… Ø±ØµØ¯ ØªØ­Ø¯ÙŠØ« Ø¬Ø¯ÙŠØ¯ Ù…Ù† Ø¬Ù‡Ø§Ø² Ø¢Ø®Ø±ØŒ Ø¬Ø§Ø±ÙŠ Ø§Ù„Ø¯Ù…Ø¬ ÙˆØ¥Ø¹Ø§Ø¯Ø© Ø§Ù„Ø±ÙØ¹...',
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
      throw FormatException('Ù†Ø³Ø®Ø© Ø§Ù„Ø®Ø§Ø¯Ù… ØºÙŠØ± ØµØ§Ù„Ø­Ø©: ${errors.join('ØŒ ')}');
    }

    final count = await backupService.importBackup(pulled.backup);
    await _client.recordPulledBackupApplied(pulled);
    return count;
  }
}
