/// Models for future differential (delta) sync and conflict resolution (#7).
enum DeltaOperation { upsert, softDelete }

enum ConflictResolutionStrategy {
  keepLocal,
  keepServer,
  manualReview,
}

class DeltaChange {
  const DeltaChange({
    required this.table,
    required this.recordId,
    required this.operation,
    required this.rowVersion,
    required this.updatedAtMillis,
    required this.payload,
  });

  final String table;
  final String recordId;
  final DeltaOperation operation;
  final int rowVersion;
  final int updatedAtMillis;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
    'table': table,
    'recordId': recordId,
    'operation': operation.name,
    'rowVersion': rowVersion,
    'updatedAt': updatedAtMillis,
    'payload': payload,
  };
}

class SyncConflictRecord {
  const SyncConflictRecord({
    required this.table,
    required this.recordId,
    required this.localPayload,
    required this.serverPayload,
    required this.serverRowVersion,
  });

  final String table;
  final String recordId;
  final Map<String, dynamic> localPayload;
  final Map<String, dynamic> serverPayload;
  final int serverRowVersion;

  bool get isFinancialTable =>
      table == 'invoices' ||
      table == 'journal_entries' ||
      table == 'journal_lines' ||
      table == 'cash_movements' ||
      table == 'project_milestones';

  ConflictResolutionStrategy get recommendedStrategy =>
      isFinancialTable
          ? ConflictResolutionStrategy.manualReview
          : ConflictResolutionStrategy.keepServer;
}
