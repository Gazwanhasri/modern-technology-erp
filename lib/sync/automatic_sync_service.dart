import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../app/sync_settings.dart';
import '../data/app_database.dart';
import '../data/backup_service.dart';
import 'sync_client.dart';

enum AutomaticSyncOutcome { unchanged, uploaded, downloaded, reviewRequired }

/// Synchronizes complete snapshots only when one side has changed.
/// Concurrent local and remote edits are left for the existing review flow.
class AutomaticSyncService {
  AutomaticSyncService({
    required this.database,
    required this.settings,
    SyncClient? client,
  }) : _client = client ?? SyncClient(settings),
       _ownsClient = client == null;

  final AppDatabase database;
  final SyncSettings settings;
  final SyncClient _client;
  final bool _ownsClient;
  bool _running = false;

  void close() {
    if (_ownsClient) _client.close();
  }

  Future<String> _fingerprint(Map<String, dynamic> backup) async {
    final tables = backup['tables'] as Map;
    final names = tables.keys.map((key) => key.toString()).toList()..sort();
    final normalized = <String, List<String>>{};
    for (final name in names) {
      final rows = tables[name] as List;
      final encoded = <String>[];
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final keys = map.keys.toList()..sort();
        encoded.add(jsonEncode({for (final key in keys) key: map[key]}));
      }
      normalized[name] = encoded..sort();
    }
    final digest = await Sha256().hash(utf8.encode(jsonEncode(normalized)));
    return base64Encode(digest.bytes);
  }

  bool _empty(Map<String, dynamic> backup) =>
      (backup['tables'] as Map).values.every((rows) => (rows as List).isEmpty);

  Future<AutomaticSyncOutcome> syncOnce() async {
    if (_running) return AutomaticSyncOutcome.unchanged;
    if (!settings.autoSync || !settings.isConfigured) {
      return AutomaticSyncOutcome.unchanged;
    }
    _running = true;
    final identity = settings.connectionIdentity;
    final backups = BackupService(database);
    void checkTarget() {
      if (settings.connectionIdentity != identity || !settings.autoSync) {
        throw StateError('تغيرت إعدادات المزامنة أثناء العملية');
      }
    }

    try {
      final status = await _client.fetchStatus();
      checkTarget();
      final local = await database.transaction(backups.exportAll);
      final fingerprint = await _fingerprint(local);
      final checkpoint = settings.autoCheckpoint;

      if (checkpoint != null &&
          checkpoint.$1 == status.revision &&
          checkpoint.$2 == fingerprint) {
        return AutomaticSyncOutcome.unchanged;
      }

      if ((checkpoint == null && status.totalRows == 0) ||
          (checkpoint != null && checkpoint.$1 == status.revision)) {
        checkTarget();
        final result = await _client.pushBackup(
          local,
          expectedRevision: status.revision,
        );
        checkTarget();
        if (!result.baselineSaved) return AutomaticSyncOutcome.reviewRequired;
        await settings.saveAutoCheckpoint(result.serverRevision, fingerprint);
        return AutomaticSyncOutcome.uploaded;
      }

      final pulled = await _client.pullBackup();
      checkTarget();
      final errors = backups.validateBackup(pulled.backup);
      if (errors.isNotEmpty) throw FormatException(errors.join('، '));
      final remoteFingerprint = await _fingerprint(pulled.backup);
      if (remoteFingerprint == fingerprint) {
        await _client.recordPulledBackupApplied(pulled);
        await settings.saveAutoCheckpoint(pulled.serverRevision, fingerprint);
        return AutomaticSyncOutcome.unchanged;
      }

      // Without a checkpoint, only an empty device can receive a snapshot.
      // With a checkpoint, the local device must still match that checkpoint.
      final localUnchanged = checkpoint == null
          ? _empty(local)
          : checkpoint.$2 == fingerprint;
      if (!localUnchanged) return AutomaticSyncOutcome.reviewRequired;

      final mergedFingerprint = await database.transaction(() async {
        final current = await backups.exportAll();
        if (await _fingerprint(current) != fingerprint) return null;
        checkTarget();
        await backups.importBackup(pulled.backup);
        return _fingerprint(await backups.exportAll());
      });
      if (mergedFingerprint == null) return AutomaticSyncOutcome.reviewRequired;
      database.notifyUpdates({
        for (final table in database.allTables) TableUpdate.onTable(table),
      });
      await _client.recordPulledBackupApplied(pulled);
      await settings.saveAutoCheckpoint(
        pulled.serverRevision,
        mergedFingerprint,
      );
      return AutomaticSyncOutcome.downloaded;
    } finally {
      _running = false;
    }
  }
}

/// Runs while the app is active and retries on the next interval after errors.
class AutomaticSyncScheduler {
  AutomaticSyncScheduler({
    required this.database,
    required this.settings,
    this.interval = const Duration(seconds: 20),
  });

  final AppDatabase database;
  final SyncSettings settings;
  final Duration interval;
  Timer? _timer;
  Timer? _debounce;
  StreamSubscription<Set<TableUpdate>>? _updates;
  bool _running = false;
  bool _disposed = false;
  String? _lastMessage;
  String? _configuration;

  void start() {
    settings.addListener(_settingsChanged);
    _updates = database.tableUpdates().listen((_) {
      if (!settings.autoSync || !settings.isConfigured) return;
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 2), requestSync);
    });
    _settingsChanged();
    _timer = Timer.periodic(interval, (_) => requestSync());
  }

  void _settingsChanged() {
    final configuration = settings.autoSync && settings.isConfigured
        ? settings.connectionIdentity
        : null;
    if (_configuration == configuration) return;
    _configuration = configuration;
    if (configuration != null) requestSync();
  }

  Future<void> requestSync() async {
    if (_disposed || _running || !settings.autoSync || !settings.isConfigured) {
      return;
    }
    _running = true;
    final service = AutomaticSyncService(
      database: database,
      settings: settings,
    );
    try {
      final result = await service.syncOnce();
      final message = switch (result) {
        AutomaticSyncOutcome.unchanged => 'المزامنة التلقائية محدثة',
        AutomaticSyncOutcome.uploaded => 'رُفعت التغييرات تلقائياً',
        AutomaticSyncOutcome.downloaded => 'وصلت تحديثات الخادم تلقائياً',
        AutomaticSyncOutcome.reviewRequired =>
          'توجد تعديلات تحتاج مراجعة يدوية قبل الدمج',
      };
      if (!_disposed && message != _lastMessage) {
        _lastMessage = message;
        await settings.setLastSyncMessage(message);
      }
    } catch (_) {
      const message = 'تعذرت المزامنة التلقائية، ستُعاد المحاولة';
      if (!_disposed && message != _lastMessage) {
        _lastMessage = message;
        await settings.setLastSyncMessage(message);
      }
    } finally {
      service.close();
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _debounce?.cancel();
    _updates?.cancel();
    settings.removeListener(_settingsChanged);
  }
}
