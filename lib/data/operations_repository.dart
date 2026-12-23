import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';
import 'operations_tables.dart';

const _uuid = Uuid();

/// بيانات إنشاء/تعديل مشروع.
class ProjectDraft {
  const ProjectDraft({
    required this.name,
    this.code,
    this.customerId,
    this.customerName,
    this.location,
    this.description,
    this.budgetMinor = 0,
    this.startAt,
    this.dueAt,
  });

  final String name;
  final String? code;
  final String? customerId;
  final String? customerName;
  final String? location;
  final String? description;
  final int budgetMinor;
  final DateTime? startAt;
  final DateTime? dueAt;
}

/// ملخص مالي وتشغيلي لمشروع: التكلفة المحققة من الفواتير والمصروفات
/// المباشرة، والإيراد من فواتير البيع المرتبطة، والتقدم من البنود.
class ProjectSummary {
  const ProjectSummary({
    required this.project,
    required this.tasksTotal,
    required this.tasksDone,
    required this.directExpensesMinor,
    required this.purchaseInvoicesMinor,
    required this.saleInvoicesMinor,
    required this.salePaidMinor,
  });

  final Project project;
  final int tasksTotal;
  final int tasksDone;

  /// مصروفات مباشرة بلا فاتورة (أو بفاتورة لم تعد موجودة/ملغاة).
  final int directExpensesMinor;

  /// مشتريات مرتبطة بالمشروع (فواتير شراء غير ملغاة).
  final int purchaseInvoicesMinor;

  /// مبيعات مرتبطة بالمشروع (فواتير بيع غير ملغاة).
  final int saleInvoicesMinor;

  /// المحصّل فعليًا من فواتير البيع المرتبطة.
  final int salePaidMinor;

  /// إجمالي التكلفة المحققة: مشتريات + مصروفات مباشرة.
  int get totalCostMinor => purchaseInvoicesMinor + directExpensesMinor;

  /// هامش المشروع التقريبي: مبيعات − تكلفة.
  int get marginMinor => saleInvoicesMinor - totalCostMinor;

  /// نسبة التقدم 0..100 من بنود مكتملة.
  int get progressPercent =>
      tasksTotal == 0 ? 0 : (tasksDone * 100) ~/ tasksTotal;

  bool get isOverBudget =>
      project.budgetMinor > 0 && totalCostMinor > project.budgetMinor;
}

/// مستودع المشاريع: دورة حالة محكومة، بنود تقدم، مصروفات، ربط فواتير.
class ProjectsRepository {
  ProjectsRepository(this._db);

  final AppDatabase _db;

  Stream<List<Project>> watchActive() =>
      (_db.select(_db.projects)
            ..where((t) => t.archivedAt.isNull())
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Stream<List<Project>> watchArchived() =>
      (_db.select(_db.projects)
            ..where((t) => t.archivedAt.isNotNull())
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Future<Project> create(ProjectDraft draft) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db
        .into(_db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: draft.name.trim(),
            code: Value(_trimOrNull(draft.code)),
            customerId: Value(draft.customerId),
            customerName: Value(_trimOrNull(draft.customerName)),
            location: Value(_trimOrNull(draft.location)),
            description: Value(_trimOrNull(draft.description)),
            budgetMinor: Value(draft.budgetMinor),
            startAt: Value(draft.startAt),
            dueAt: Value(draft.dueAt),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return _byId(id);
  }

  Future<void> update(String id, ProjectDraft draft) async {
    await (_db.update(_db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        name: Value(draft.name.trim()),
        code: Value(_trimOrNull(draft.code)),
        customerId: Value(draft.customerId),
        customerName: Value(_trimOrNull(draft.customerName)),
        location: Value(_trimOrNull(draft.location)),
        description: Value(_trimOrNull(draft.description)),
        budgetMinor: Value(draft.budgetMinor),
        startAt: Value(draft.startAt),
        dueAt: Value(draft.dueAt),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// انتقال حالة محكوم: لا إكمال لمشروع ملغى، ولا إلغاء لمكتمل.
  Future<void> setStatus(String id, ProjectStatus status) async {
    final project = await _byId(id);
    final current = ProjectStatus.values.byName(project.status);
    if (current == ProjectStatus.cancelled && status != ProjectStatus.planned) {
      throw StateError('مشروع ملغى لا يمكن تغيير حالته إلا إلى مخطط');
    }
    if (current == ProjectStatus.completed &&
        status == ProjectStatus.cancelled) {
      throw StateError('مشروع مكتمل لا يُلغى؛ أعد فتحه أولًا');
    }
    final now = DateTime.now();
    await (_db.update(_db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        status: Value(status.name),
        completedAt: Value(status == ProjectStatus.completed ? now : null),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> archive(String id) => _setArchived(id, DateTime.now());
  Future<void> restore(String id) => _setArchived(id, null);

  Future<void> _setArchived(String id, DateTime? at) async {
    await (_db.update(_db.projects)..where((t) => t.id.equals(id))).write(
      ProjectsCompanion(
        archivedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<Project> _byId(String id) =>
      (_db.select(_db.projects)..where((t) => t.id.equals(id))).getSingle();

  // ---------- بنود التقدم ----------

  Stream<List<ProjectTask>> watchTasks(String projectId) =>
      (_db.select(_db.projectTasks)
            ..where((t) => t.projectId.equals(projectId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .watch();

  Future<ProjectTask> addTask({
    required String projectId,
    required String title,
    String? notes,
    DateTime? dueAt,
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    final siblings = await (_db.select(
      _db.projectTasks,
    )..where((t) => t.projectId.equals(projectId))).get();
    await _db
        .into(_db.projectTasks)
        .insert(
          ProjectTasksCompanion.insert(
            id: id,
            projectId: projectId,
            title: title.trim(),
            notes: Value(_trimOrNull(notes)),
            dueAt: Value(dueAt),
            sortOrder: Value(siblings.length),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (_db.select(
      _db.projectTasks,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  Future<void> setTaskDone(String taskId, bool done) async {
    final now = DateTime.now();
    await (_db.update(
      _db.projectTasks,
    )..where((t) => t.id.equals(taskId))).write(
      ProjectTasksCompanion(
        isDone: Value(done),
        completedAt: Value(done ? now : null),
        updatedAt: Value(now),
      ),
    );
  }

  // ---------- المصروفات المباشرة ----------

  Stream<List<ProjectExpense>> watchExpenses(String projectId) =>
      (_db.select(_db.projectExpenses)
            ..where((t) => t.projectId.equals(projectId))
            ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
          .watch();

  Future<void> addExpense({
    required String projectId,
    required String title,
    required int amountMinor,
    String category = 'عام',
    String? invoiceId,
    DateTime? occurredAt,
  }) async {
    if (amountMinor <= 0) {
      throw ArgumentError('مبلغ المصروف يجب أن يكون موجبًا');
    }
    await _db
        .into(_db.projectExpenses)
        .insert(
          ProjectExpensesCompanion.insert(
            id: _uuid.v4(),
            projectId: projectId,
            title: title.trim(),
            amountMinor: amountMinor,
            category: Value(category),
            invoiceId: Value(invoiceId),
            occurredAt: occurredAt ?? DateTime.now(),
            createdAt: DateTime.now(),
          ),
        );
  }

  Future<void> removeExpense(String expenseId) => (_db.delete(
    _db.projectExpenses,
  )..where((t) => t.id.equals(expenseId))).go();

  // ---------- الملخص المالي ----------

  /// ملخص مشروع: يجمع الفواتير المرتبطة عبر معرفات المصروفات وبنود
  /// الصيانة المرتبطة بالمشروع لاحقًا؛ هنا المصدر فواتير مرتبطة
  /// بمصروفات المشروع وبفواتير تُنشأ من المشروع (مرتبطة عبر
  /// `ProjectExpenses.invoiceId`) إضافة إلى فواتير البيع المسجلة
  /// باسم المشروع في ملاحظاتها — المصدر الموثوق هو الروابط الصريحة:
  /// فواتير شراء في المصروفات، وفواتير بيع مرتبطة بطلبات صيانة المشروع.
  Future<ProjectSummary> summary(String projectId) async {
    final project = await _byId(projectId);
    final tasks = await (_db.select(
      _db.projectTasks,
    )..where((t) => t.projectId.equals(projectId))).get();
    final expenses = await (_db.select(
      _db.projectExpenses,
    )..where((t) => t.projectId.equals(projectId))).get();

    final invoiceIds = <String>{
      for (final e in expenses)
        if (e.invoiceId != null) e.invoiceId!,
    };
    // فواتير صيانة طلبات هذا المشروع لا تُربط هنا؛ المشاريع تُربط
    // بفواتيرها عبر المصروفات وفواتير البيع المخصصة من صفحة المشروع
    // عبر جدول الربط الخفيف أدناه.
    final links = await (_db.select(
      _db.projectInvoices,
    )..where((t) => t.projectId.equals(projectId))).get();
    invoiceIds.addAll(links.map((l) => l.invoiceId));

    var purchase = 0;
    var sale = 0;
    var salePaid = 0;
    if (invoiceIds.isNotEmpty) {
      final invoices = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.isIn(invoiceIds))).get();
      for (final inv in invoices) {
        if (inv.cancelledAt != null) continue;
        if (inv.kind == 'purchase') {
          purchase += inv.totalMinor;
        } else {
          sale += inv.totalMinor;
          salePaid += inv.paidMinor;
        }
      }
    }
    // المصروفات المباشرة بلا فاتورة صالحة تُحسب كما هي؛ المرتبطة
    // بفاتورة ملغاة/غير موجودة تُحسب مباشرة حتى لا يختفي المصروف.
    final validInvoiceIds = <String>{};
    if (invoiceIds.isNotEmpty) {
      final rows = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.isIn(invoiceIds) & t.cancelledAt.isNull())).get();
      validInvoiceIds.addAll(rows.map((r) => r.id));
    }
    var direct = 0;
    for (final e in expenses) {
      if (e.invoiceId == null || !validInvoiceIds.contains(e.invoiceId)) {
        direct += e.amountMinor;
      }
    }
    return ProjectSummary(
      project: project,
      tasksTotal: tasks.length,
      tasksDone: tasks.where((t) => t.isDone).length,
      directExpensesMinor: direct,
      purchaseInvoicesMinor: purchase,
      saleInvoicesMinor: sale,
      salePaidMinor: salePaid,
    );
  }

  /// ربط فاتورة موجودة بالمشروع (بيعًا أو شراءً) لاحتسابها في الملخص.
  Future<void> linkInvoice(String projectId, String invoiceId) async {
    await _db
        .into(_db.projectInvoices)
        .insert(
          ProjectInvoicesCompanion.insert(
            id: _uuid.v4(),
            projectId: projectId,
            invoiceId: invoiceId,
            createdAt: DateTime.now(),
          ),
        );
  }

  Future<void> unlinkInvoice(String projectId, String invoiceId) =>
      (_db.delete(_db.projectInvoices)..where(
            (t) =>
                t.projectId.equals(projectId) & t.invoiceId.equals(invoiceId),
          ))
          .go();

  Stream<List<Invoice>> watchLinkedInvoices(String projectId) async* {
    await for (final links in (_db.select(
      _db.projectInvoices,
    )..where((t) => t.projectId.equals(projectId))).watch()) {
      final ids = links.map((l) => l.invoiceId).toList();
      if (ids.isEmpty) {
        yield const <Invoice>[];
        continue;
      }
      final rows =
          await (_db.select(_db.invoices)
                ..where((t) => t.id.isIn(ids))
                ..orderBy([(t) => OrderingTerm.desc(t.issuedAt)]))
              .get();
      yield rows;
    }
  }
}

/// بيانات إنشاء طلب صيانة.
class MaintenanceDraft {
  const MaintenanceDraft({
    this.customerId,
    this.customerName,
    this.phone,
    required this.device,
    this.serialNumber,
    this.faultDescription,
    this.estimatedCostMinor = 0,
    this.promisedAt,
    this.notes,
  });

  final String? customerId;
  final String? customerName;
  final String? phone;
  final String device;
  final String? serialNumber;
  final String? faultDescription;
  final int estimatedCostMinor;
  final DateTime? promisedAt;
  final String? notes;
}

/// ملخص طلب صيانة: قطع + عمالة + فاتورة مرتبطة.
class MaintenanceSummary {
  const MaintenanceSummary({
    required this.order,
    required this.partsMinor,
    required this.invoiceTotalMinor,
  });

  final MaintenanceOrder order;
  final int partsMinor;
  final int invoiceTotalMinor;

  int get totalMinor => partsMinor + order.laborCostMinor;
}

/// مستودع الصيانة: أرقام متسلسلة، دورة حالة، قطع وعمالة وفاتورة.
class MaintenanceRepository {
  MaintenanceRepository(this._db);

  final AppDatabase _db;

  Stream<List<MaintenanceOrder>> watchActive() =>
      (_db.select(_db.maintenanceOrders)
            ..where((t) => t.archivedAt.isNull())
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Stream<List<MaintenanceOrder>> watchArchived() =>
      (_db.select(_db.maintenanceOrders)
            ..where((t) => t.archivedAt.isNotNull())
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Future<String> _nextNumber() async {
    final count = await (_db.selectOnly(
      _db.maintenanceOrders,
    )..addColumns([_db.maintenanceOrders.id.count()])).getSingle();
    final n = (count.read(_db.maintenanceOrders.id.count()) ?? 0) + 1;
    return 'MNT-${n.toString().padLeft(4, '0')}';
  }

  Future<MaintenanceOrder> create(MaintenanceDraft draft) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db
        .into(_db.maintenanceOrders)
        .insert(
          MaintenanceOrdersCompanion.insert(
            id: id,
            number: await _nextNumber(),
            customerId: Value(draft.customerId),
            customerName: Value(_trimOrNull(draft.customerName)),
            phone: Value(_trimOrNull(draft.phone)),
            device: draft.device.trim(),
            serialNumber: Value(_trimOrNull(draft.serialNumber)),
            faultDescription: Value(_trimOrNull(draft.faultDescription)),
            estimatedCostMinor: Value(draft.estimatedCostMinor),
            receivedAt: now,
            promisedAt: Value(draft.promisedAt),
            notes: Value(_trimOrNull(draft.notes)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return _byId(id);
  }

  /// انتقال حالة محكوم مع ختم تواريخ الإكمال/التسليم.
  Future<void> setStatus(String id, MaintenanceStatus status) async {
    final order = await _byId(id);
    final current = MaintenanceStatus.values.byName(order.status);
    if (current == MaintenanceStatus.delivered &&
        status != MaintenanceStatus.received) {
      throw StateError('طلب مُسلَّم لا يمكن تغيير حالته');
    }
    if (current == MaintenanceStatus.cancelled &&
        status != MaintenanceStatus.received) {
      throw StateError('طلب ملغى لا يمكن تغيير حالته إلا إلى مستلم');
    }
    final now = DateTime.now();
    await (_db.update(
      _db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        status: Value(status.name),
        completedAt: Value(
          status == MaintenanceStatus.ready
              ? now
              : (status == MaintenanceStatus.delivered
                    ? (order.completedAt ?? now)
                    : null),
        ),
        deliveredAt: Value(status == MaintenanceStatus.delivered ? now : null),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> setDiagnosis(String id, String diagnosis) =>
      (_db.update(_db.maintenanceOrders)..where((t) => t.id.equals(id))).write(
        MaintenanceOrdersCompanion(
          diagnosis: Value(_trimOrNull(diagnosis)),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> setLaborCost(String id, int amountMinor) {
    if (amountMinor < 0) {
      throw ArgumentError('تكلفة العمالة لا يمكن أن تكون سالبة');
    }
    return (_db.update(
      _db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        laborCostMinor: Value(amountMinor),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// ربط فاتورة بيع أُصدرت لهذا الطلب (تُستخدم في الملخص والطباعة).
  Future<void> linkInvoice(String id, String invoiceId) =>
      (_db.update(_db.maintenanceOrders)..where((t) => t.id.equals(id))).write(
        MaintenanceOrdersCompanion(
          invoiceId: Value(invoiceId),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> archive(String id) => _setArchived(id, DateTime.now());
  Future<void> restore(String id) => _setArchived(id, null);

  Future<void> _setArchived(String id, DateTime? at) async {
    await (_db.update(
      _db.maintenanceOrders,
    )..where((t) => t.id.equals(id))).write(
      MaintenanceOrdersCompanion(
        archivedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<MaintenanceOrder> _byId(String id) => (_db.select(
    _db.maintenanceOrders,
  )..where((t) => t.id.equals(id))).getSingle();

  // ---------- القطع ----------

  Stream<List<MaintenancePart>> watchParts(String orderId) =>
      (_db.select(_db.maintenanceParts)
            ..where((t) => t.orderId.equals(orderId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch();

  Future<MaintenancePart> addPart({
    required String orderId,
    required String name,
    String? productId,
    required int quantityMilli,
    required int unitPriceMinor,
  }) async {
    if (quantityMilli <= 0 || unitPriceMinor < 0) {
      throw ArgumentError('كمية وسعر القطعة غير صالحين');
    }
    final lineTotal = (quantityMilli * unitPriceMinor + 500) ~/ 1000;
    final id = _uuid.v4();
    final now = DateTime.now();
    // خصم المخزون عند التسجيل داخل نفس المعاملة حتى لا تتسرب قطعة
    // مسجلة بلا أثر مخزوني، مع منع تجاوز المخزون المتاح.
    await _db.transaction(() async {
      if (productId != null) {
        final product = await (_db.select(
          _db.products,
        )..where((t) => t.id.equals(productId))).getSingleOrNull();
        if (product == null) {
          throw StateError('الصنف المرتبط بالقطعة غير موجود');
        }
        if (product.stockMilli < quantityMilli) {
          throw StateError(
            'المخزون المتاح (${product.stockMilli}) أقل من كمية القطعة',
          );
        }
        await (_db.update(
          _db.products,
        )..where((t) => t.id.equals(productId))).write(
          ProductsCompanion(
            stockMilli: Value(product.stockMilli - quantityMilli),
            updatedAt: Value(now),
          ),
        );
        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                productId: productId,
                deltaMilli: -quantityMilli,
                reason: 'maintenance',
                createdAt: now,
              ),
            );
      }
      await _db
          .into(_db.maintenanceParts)
          .insert(
            MaintenancePartsCompanion.insert(
              id: id,
              orderId: orderId,
              productId: Value(productId),
              name: name.trim(),
              quantityMilli: quantityMilli,
              unitPriceMinor: unitPriceMinor,
              lineTotalMinor: lineTotal,
              createdAt: now,
            ),
          );
    });
    return (_db.select(
      _db.maintenanceParts,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  /// حذف قطعة مع إرجاع كميتها إلى المخزون داخل نفس المعاملة.
  Future<void> removePart(String partId) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      final part = await (_db.select(
        _db.maintenanceParts,
      )..where((t) => t.id.equals(partId))).getSingleOrNull();
      if (part == null) return;
      final productId = part.productId;
      if (productId != null) {
        final product = await (_db.select(
          _db.products,
        )..where((t) => t.id.equals(productId))).getSingleOrNull();
        if (product != null) {
          await (_db.update(
            _db.products,
          )..where((t) => t.id.equals(productId))).write(
            ProductsCompanion(
              stockMilli: Value(product.stockMilli + part.quantityMilli),
              updatedAt: Value(now),
            ),
          );
          await _db
              .into(_db.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: _uuid.v4(),
                  productId: productId,
                  deltaMilli: part.quantityMilli,
                  reason: 'maintenance_return',
                  createdAt: now,
                ),
              );
        }
      }
      await (_db.delete(
        _db.maintenanceParts,
      )..where((t) => t.id.equals(partId))).go();
    });
  }

  Future<MaintenanceSummary> summary(String orderId) async {
    final order = await _byId(orderId);
    final parts = await (_db.select(
      _db.maintenanceParts,
    )..where((t) => t.orderId.equals(orderId))).get();
    var partsTotal = 0;
    for (final p in parts) {
      partsTotal += p.lineTotalMinor;
    }
    var invoiceTotal = 0;
    final invId = order.invoiceId;
    if (invId != null) {
      final inv = await (_db.select(
        _db.invoices,
      )..where((t) => t.id.equals(invId))).getSingleOrNull();
      if (inv != null && inv.cancelledAt == null) {
        invoiceTotal = inv.totalMinor;
      }
    }
    return MaintenanceSummary(
      order: order,
      partsMinor: partsTotal,
      invoiceTotalMinor: invoiceTotal,
    );
  }

  /// طلبات متأخرة: وعد التسليم انقضى والحالة لم تصل «جاهز/مُسلَّم».
  Future<List<MaintenanceOrder>> overdue() async {
    final now = DateTime.now();
    final rows =
        await (_db.select(_db.maintenanceOrders)
              ..where(
                (t) =>
                    t.archivedAt.isNull() &
                    t.promisedAt.isNotNull() &
                    t.promisedAt.isSmallerThanValue(now) &
                    t.status.isNotIn(['ready', 'delivered', 'cancelled']),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.promisedAt)]))
            .get();
    return rows;
  }
}

String? _trimOrNull(String? v) {
  final s = v?.trim() ?? '';
  return s.isEmpty ? null : s;
}
