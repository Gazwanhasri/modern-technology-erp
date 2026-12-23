import 'dart:convert';

import 'app_database.dart';

/// خدمة النسخ الاحتياطي المحلي (المرحلة 8): تصدير كامل لقاعدة
/// البيانات إلى JSON واحد آمن للفحص، واستيراد يتحقق من البنية
/// والمبالغ قبل أي كتابة. الاستيراد يدمج بالمعرفات (UUID) ولا يحذف
/// سجلات غائبة من النسخة، حتى لا يمحو بيانات أحدث من النسخة.
///
/// ملاحظة الأمان: ملف النسخة نصي مقروء؛ احفظه في مكان آمن ولا
/// تشاركه علنًا لأنه يحتوي بيانات العملاء والمبالغ.
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  static const format = 'modern-tech-erp-backup';
  static const formatVersion = 1;

  /// أسماء الجداول المصدَّرة بالترتيب الآمن للاستيراد (الأب أولًا).
  static const tableNames = <String>[
    'customers',
    'suppliers',
    'products',
    'accounts',
    'invoices',
    'invoice_items',
    'stock_movements',
    'journal_entries',
    'journal_lines',
    'cash_movements',
    'projects',
    'project_tasks',
    'project_expenses',
    'project_invoices',
    'maintenance_orders',
    'maintenance_parts',
    'message_templates',
    'message_log',
  ];

  /// الأعمدة المسموحة لكل جدول (بالترتيب الفعلي في المخطط schemaVersion 5).
  /// أي عمود خارج هذه القائمة يُرفض قبل أي SQL، فلا تُبنى جملة الاستيراد
  /// من مفاتيح قادمة من النسخة نفسها.
  static const tableColumns = <String, List<String>>{
    'customers': [
      'id',
      'name',
      'phone',
      'email',
      'address',
      'notes',
      'openingBalanceMinor',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'suppliers': [
      'id',
      'name',
      'phone',
      'email',
      'address',
      'notes',
      'openingBalanceMinor',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'products': [
      'id',
      'name',
      'sku',
      'unit',
      'salePriceMinor',
      'costPriceMinor',
      'stockMilli',
      'notes',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'accounts': ['id', 'code', 'name', 'type', 'isSystem', 'createdAt'],
    'invoices': [
      'id',
      'number',
      'kind',
      'partyId',
      'partyName',
      'issuedAt',
      'dueAt',
      'status',
      'subtotalMinor',
      'discountMinor',
      'taxMinor',
      'totalMinor',
      'paidMinor',
      'notes',
      'createdAt',
      'updatedAt',
      'cancelledAt',
    ],
    'invoice_items': [
      'id',
      'invoiceId',
      'productId',
      'name',
      'unit',
      'quantityMilli',
      'unitPriceMinor',
      'lineTotalMinor',
    ],
    'stock_movements': [
      'id',
      'productId',
      'invoiceId',
      'deltaMilli',
      'reason',
      'createdAt',
    ],
    'journal_entries': [
      'id',
      'kind',
      'reference',
      'description',
      'partyId',
      'partyKind',
      'invoiceId',
      'reversalOfId',
      'occurredAt',
      'createdAt',
    ],
    'journal_lines': [
      'id',
      'entryId',
      'accountId',
      'debitMinor',
      'creditMinor',
      'memo',
    ],
    'cash_movements': [
      'id',
      'direction',
      'amountMinor',
      'category',
      'description',
      'partyId',
      'partyName',
      'invoiceId',
      'journalEntryId',
      'occurredAt',
      'createdAt',
    ],
    'projects': [
      'id',
      'name',
      'code',
      'customerId',
      'customerName',
      'location',
      'description',
      'status',
      'budgetMinor',
      'startAt',
      'dueAt',
      'completedAt',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'project_tasks': [
      'id',
      'projectId',
      'title',
      'notes',
      'isDone',
      'dueAt',
      'completedAt',
      'sortOrder',
      'createdAt',
      'updatedAt',
    ],
    'project_expenses': [
      'id',
      'projectId',
      'title',
      'amountMinor',
      'category',
      'invoiceId',
      'occurredAt',
      'createdAt',
    ],
    'project_invoices': ['id', 'projectId', 'invoiceId', 'createdAt'],
    'maintenance_orders': [
      'id',
      'number',
      'customerId',
      'customerName',
      'phone',
      'device',
      'serialNumber',
      'faultDescription',
      'diagnosis',
      'status',
      'estimatedCostMinor',
      'laborCostMinor',
      'receivedAt',
      'promisedAt',
      'completedAt',
      'deliveredAt',
      'invoiceId',
      'notes',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'maintenance_parts': [
      'id',
      'orderId',
      'productId',
      'name',
      'quantityMilli',
      'unitPriceMinor',
      'lineTotalMinor',
      'createdAt',
    ],
    'message_templates': [
      'id',
      'name',
      'body',
      'category',
      'createdAt',
      'updatedAt',
      'archivedAt',
    ],
    'message_log': [
      'id',
      'templateId',
      'recipientName',
      'recipientPhone',
      'body',
      'channel',
      'status',
      'referenceType',
      'referenceId',
      'sentAt',
      'createdAt',
    ],
  };

  /// تصدير كل الجداول إلى خريطة JSON جاهزة للترميز أو الإرسال.
  ///
  /// ملاحظة: مخرجات SQLite الخام تستخدم snake_case لأسماء الأعمدة،
  /// بينما صيغة النسخة الموحدة تستخدم أسماء أعمدة Drift (camelCase)
  /// حتى تتطابق القائمة المسموحة مع المفاتيح الفعلية في النسخة.
  Future<Map<String, dynamic>> exportAll() async {
    final tables = <String, dynamic>{};
    for (final name in tableNames) {
      final rows = await _db.customSelect('SELECT * FROM $name').get();
      tables[name] = [
        for (final row in rows)
          row.data.map((k, v) => MapEntry(_camelColumn(k), _jsonValue(v))),
      ];
    }
    return {
      'format': format,
      'formatVersion': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'tables': tables,
    };
  }

  /// ترميز النسخة كنص JSON منسق.
  Future<String> exportToJson() async => jsonEncode(await exportAll());

  /// فحص نسخة قبل استيرادها: يتحقق من الصيغة والإصدار والجداول
  /// والمبالغ السالبة في الحقول المعروفة. يُعيد قائمة أخطاء فارغة
  /// عند السلامة.
  List<String> validateBackup(Map<String, dynamic> backup) {
    final errors = <String>[];
    if (backup['format'] != format) {
      errors.add('صيغة النسخة غير معروفة');
      return errors;
    }
    if (backup['formatVersion'] != formatVersion) {
      errors.add('إصدار النسخة غير مدعوم');
      return errors;
    }
    final tables = backup['tables'];
    if (tables is! Map) {
      errors.add('قسم الجداول مفقود');
      return errors;
    }
    for (final key in tables.keys) {
      if (!tableNames.contains(key.toString())) {
        errors.add('جدول غير معروف في النسخة: $key');
      }
    }
    for (final name in tableNames) {
      final rows = tables[name];
      if (rows == null) {
        errors.add('جدول مفقود: $name');
        continue;
      }
      if (rows is! List) {
        errors.add('جدول غير صالح: $name');
        continue;
      }
      final allowed = tableColumns[name]!.toSet();
      for (final row in rows) {
        if (row is! Map) {
          errors.add('صف غير صالح في $name');
          continue;
        }
        final id = row['id'];
        if (id is! String || id.isEmpty) {
          errors.add('صف بلا معرف صالح في $name');
        }
        row.forEach((key, value) {
          final column = key.toString();
          // تُقبل صيغة النسخة الموحدة (camelCase) وصيغة SQLite الخام
          // القديمة (snake_case) من النسخ المصدّرة قبل هذا الإصلاح.
          if (!allowed.contains(column) &&
              !allowed.contains(_camelColumn(column))) {
            errors.add('عمود غير معروف: $name.$column');
            return;
          }
          if (value is Map || value is List) {
            errors.add('قيمة مركبة غير مسموحة في $name.$column');
            return;
          }
          if (key.toString().endsWith('Minor') && value is num && value < 0) {
            // الأرصدة الافتتاحية ودفعات العملاء قد تكون سالبة قصدًا
            // في جداول الأطراف فقط؛ بقية المبالغ يجب ألا تسالب.
            final allowed = name == 'customers' || name == 'suppliers';
            if (!allowed && key != 'openingBalanceMinor') {
              errors.add('مبلغ سالب في $name.$key');
            }
          }
        });
      }
    }
    return errors;
  }

  /// استيراد نسخة بعد التحقق: يدمج الصفوف بالمعرف داخل معاملة
  /// واحدة (إدراج جديد أو تحديث موجود) دون حذف أي سجل.
  Future<int> importBackup(Map<String, dynamic> backup) async {
    final errors = validateBackup(backup);
    if (errors.isNotEmpty) {
      throw ArgumentError('نسخة غير صالحة: ${errors.join('، ')}');
    }
    final tables = backup['tables'] as Map;
    var imported = 0;
    await _db.transaction(() async {
      for (final name in tableNames) {
        final rows = tables[name] as List;
        for (final raw in rows) {
          // تطبيع مفاتيح النسخة إلى أسماء Drift الموحدة أولًا.
          final row = (raw as Map).map(
            (k, v) => MapEntry(_camelColumn(k.toString()), v),
          );
          // الأعمدة من القائمة المسموحة فقط وبالترتيب الثابت، لا من النسخة.
          final columns = [
            for (final c in tableColumns[name]!)
              if (row.containsKey(c)) c,
          ];
          final placeholders = columns.map((_) => '?').join(', ');
          final values = [
            for (final c in columns)
              row[c] is bool ? (row[c] as bool ? 1 : 0) : row[c],
          ];
          final sqlColumns = columns.map(_snakeColumn).join(', ');
          final updates = columns
              .where((c) => c != 'id')
              .map((c) => '${_snakeColumn(c)}=excluded.${_snakeColumn(c)}')
              .join(', ');
          // صف فيه id فقط: لا شيء لتحديثه عند التعارض.
          final conflict = updates.isEmpty
              ? 'ON CONFLICT(id) DO NOTHING'
              : 'ON CONFLICT(id) DO UPDATE SET $updates';
          await _db.customStatement(
            'INSERT INTO $name ($sqlColumns) '
            'VALUES ($placeholders) $conflict',
            values,
          );
          imported++;
        }
      }
    });
    return imported;
  }

  dynamic _jsonValue(dynamic value) {
    if (value is int || value is String || value == null) return value;
    if (value is double) return value;
    if (value is bool) return value ? 1 : 0;
    return value.toString();
  }

  /// تحويل اسم عمود SQLite (snake_case) إلى اسم Drift (camelCase).
  static String _camelColumn(String snake) {
    final parts = snake.split('_');
    if (parts.length == 1) return snake;
    final buf = StringBuffer(parts.first);
    for (final p in parts.skip(1)) {
      if (p.isEmpty) continue;
      buf.write(p[0].toUpperCase());
      buf.write(p.substring(1));
    }
    return buf.toString();
  }

  /// تحويل اسم عمود Drift (camelCase) إلى اسم SQLite (snake_case).
  static String _snakeColumn(String camel) {
    final buf = StringBuffer();
    for (var i = 0; i < camel.length; i++) {
      final ch = camel[i];
      final code = ch.codeUnitAt(0);
      if (code >= 65 && code <= 90 && i > 0) {
        buf.write('_');
        buf.write(ch.toLowerCase());
      } else {
        buf.write(ch);
      }
    }
    return buf.toString();
  }
}
