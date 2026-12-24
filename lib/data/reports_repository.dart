import 'package:drift/drift.dart';

import 'app_database.dart';

/// نطاق فترة التقرير.
enum ReportRange {
  all('الكل'),
  today('اليوم'),
  thisWeek('هذا الأسبوع'),
  thisMonth('هذا الشهر'),
  lastMonth('الشهر الماضي'),
  thisYear('هذه السنة');

  const ReportRange(this.label);

  final String label;
}

/// حدود الفترة شاملة الطرفين، أو `null` للكل.
({DateTime? from, DateTime? to}) rangeBounds(
  ReportRange range, {
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return switch (range) {
    ReportRange.all => (from: null, to: null),
    ReportRange.today => (from: today, to: today.add(const Duration(days: 1))),
    ReportRange.thisWeek => (
      from: today.subtract(Duration(days: n.weekday - 1)),
      to: today.add(const Duration(days: 1)),
    ),
    ReportRange.thisMonth => (
      from: DateTime(n.year, n.month, 1),
      to: DateTime(n.year, n.month + 1, 1),
    ),
    ReportRange.lastMonth => (
      from: DateTime(n.year, n.month - 1, 1),
      to: DateTime(n.year, n.month, 1),
    ),
    ReportRange.thisYear => (
      from: DateTime(n.year, 1, 1),
      to: DateTime(n.year + 1, 1, 1),
    ),
  };
}

/// ملخص مالي لفترة واحدة (كل المبالغ بأصغر وحدة للعملة).
class FinancialSummary {
  const FinancialSummary({
    required this.salesTotalMinor,
    required this.salesPaidMinor,
    required this.purchasesTotalMinor,
    required this.purchasesPaidMinor,
    required this.salesCount,
    required this.purchasesCount,
    required this.openInvoicesCount,
    required this.overdueCount,
  });

  final int salesTotalMinor;
  final int salesPaidMinor;
  final int purchasesTotalMinor;
  final int purchasesPaidMinor;
  final int salesCount;
  final int purchasesCount;
  final int openInvoicesCount;
  final int overdueCount;

  /// المستحق على العملاء من فواتير البيع في الفترة.
  int get dueFromCustomersMinor => salesTotalMinor - salesPaidMinor;

  /// المستحق للموردين من فواتير الشراء في الفترة.
  int get dueToSuppliersMinor => purchasesTotalMinor - purchasesPaidMinor;
}

/// صف تقرير طرف (عميل أو مورد) مرتب تنازليًا بالمبلغ.
class PartyTotal {
  const PartyTotal({
    required this.partyId,
    required this.partyName,
    required this.totalMinor,
    required this.paidMinor,
    required this.count,
  });

  final String partyId;
  final String partyName;
  final int totalMinor;
  final int paidMinor;
  final int count;

  int get remainingMinor => totalMinor - paidMinor;
}

/// مبيعات/مشتريات شهر واحد في الرسم البياني.
class MonthlyPoint {
  const MonthlyPoint({
    required this.year,
    required this.month,
    required this.salesMinor,
    required this.purchasesMinor,
  });

  final int year;
  final int month;
  final int salesMinor;
  final int purchasesMinor;
}

/// صنف منخفض المخزون أو منعدم للتنبيه.
class LowStockItem {
  const LowStockItem({required this.product, required this.valueMinor});

  final Product product;

  /// قيمة المخزون الحالي بسعر التكلفة (أصغر وحدة).
  final int valueMinor;
}

/// مستودع التقارير (المرحلة 9): يقرأ من الفواتير والمخزون والمشاريع
/// والصيانة الحالية فقط، دون نسخ أي منطق كتابة. الفواتير الملغاة
/// مستبعدة دائمًا من كل الأرقام.
class ReportsRepository {
  ReportsRepository(this._db);

  final AppDatabase _db;

  Future<List<Invoice>> _invoicesInRange(ReportRange range) async {
    final bounds = rangeBounds(range);
    final rows = await (_db.select(
      _db.invoices,
    )..orderBy([(t) => OrderingTerm.asc(t.issuedAt)])).get();
    return rows.where((r) {
      if (r.cancelledAt != null) return false;
      final at = r.issuedAt;
      if (bounds.from != null && at.isBefore(bounds.from!)) return false;
      if (bounds.to != null && !at.isBefore(bounds.to!)) return false;
      return true;
    }).toList();
  }

  /// ملخص مالي للفترة.
  Future<FinancialSummary> financialSummary(ReportRange range) async {
    final rows = await _invoicesInRange(range);
    final now = DateTime.now();
    var sales = 0, salesPaid = 0, purchases = 0, purchasesPaid = 0;
    var salesCount = 0, purchasesCount = 0, openCount = 0, overdue = 0;
    for (final r in rows) {
      if (r.kind == 'sale') {
        sales += r.totalMinor;
        salesPaid += r.paidMinor;
        salesCount++;
      } else {
        purchases += r.totalMinor;
        purchasesPaid += r.paidMinor;
        purchasesCount++;
      }
      if (r.paidMinor < r.totalMinor) {
        openCount++;
        if (r.dueAt != null && r.dueAt!.isBefore(now)) overdue++;
      }
    }
    return FinancialSummary(
      salesTotalMinor: sales,
      salesPaidMinor: salesPaid,
      purchasesTotalMinor: purchases,
      purchasesPaidMinor: purchasesPaid,
      salesCount: salesCount,
      purchasesCount: purchasesCount,
      openInvoicesCount: openCount,
      overdueCount: overdue,
    );
  }

  /// آخر [months] أشهر: مبيعات مقابل مشتريات لكل شهر (الفواتير غير
  /// الملغاة فقط). الأشهر الخالية تظهر بصفر حتى يستقيم المحور.
  Future<List<MonthlyPoint>> monthlySalesPurchases({int months = 6}) async {
    final now = DateTime.now();
    final buckets = <(int, int), ({int sales, int purchases})>{};
    for (var i = months - 1; i >= 0; i--) {
      final d = DateTime(now.year, now.month - i, 1);
      buckets[(d.year, d.month)] = (sales: 0, purchases: 0);
    }
    final rows = await (_db.select(_db.invoices)).get();
    for (final r in rows) {
      if (r.cancelledAt != null) continue;
      final key = (r.issuedAt.year, r.issuedAt.month);
      final cur = buckets[key];
      if (cur == null) continue;
      buckets[key] = r.kind == 'sale'
          ? (sales: cur.sales + r.totalMinor, purchases: cur.purchases)
          : (sales: cur.sales, purchases: cur.purchases + r.totalMinor);
    }
    return [
      for (final e in buckets.entries)
        MonthlyPoint(
          year: e.key.$1,
          month: e.key.$2,
          salesMinor: e.value.sales,
          purchasesMinor: e.value.purchases,
        ),
    ];
  }

  /// أكبر الأطراف تعاملًا في الفترة (بيع للعملاء / شراء للموردين).
  Future<List<PartyTotal>> topParties(
    ReportRange range, {
    required bool sale,
    int limit = 10,
  }) async {
    final rows = (await _invoicesInRange(range))
        .where((r) => sale ? r.kind == 'sale' : r.kind == 'purchase')
        .toList();
    final byParty = <String, ({String name, int total, int paid, int n})>{};
    for (final r in rows) {
      final cur = byParty[r.partyId];
      byParty[r.partyId] = (
        name: r.partyName,
        total: (cur?.total ?? 0) + r.totalMinor,
        paid: (cur?.paid ?? 0) + r.paidMinor,
        n: (cur?.n ?? 0) + 1,
      );
    }
    final list = [
      for (final e in byParty.entries)
        PartyTotal(
          partyId: e.key,
          partyName: e.value.name,
          totalMinor: e.value.total,
          paidMinor: e.value.paid,
          count: e.value.n,
        ),
    ]..sort((a, b) => b.totalMinor.compareTo(a.totalMinor));
    return list.take(limit).toList();
  }

  /// أصناف بمخزون صفر أو سالب أو قيمة مخزون منخفضة، مرتبة بقيمة المخزون.
  /// [thresholdMilli] حد الكمية المعتبر منخفضًا (افتراضيًا حبة واحدة).
  Future<List<LowStockItem>> lowStock({int thresholdMilli = 1000}) async {
    final rows = await (_db.select(
      _db.products,
    )..where((t) => t.archivedAt.isNull())).get();
    final items = [
      for (final p in rows)
        if (p.stockMilli <= thresholdMilli)
          LowStockItem(
            product: p,
            valueMinor: (p.stockMilli * p.costPriceMinor) ~/ 1000,
          ),
    ]..sort((a, b) => a.valueMinor.compareTo(b.valueMinor));
    return items;
  }

  /// إجمالي قيمة المخزون الحالي بسعر التكلفة.
  Future<int> stockValueMinor() async {
    final rows = await (_db.select(
      _db.products,
    )..where((t) => t.archivedAt.isNull())).get();
    return rows.fold<int>(
      0,
      (s, p) => s + (p.stockMilli * p.costPriceMinor) ~/ 1000,
    );
  }

  /// لقطة مؤشرات مجمعة فقط لتحليل Gemini؛ لا تتضمن أسماء أطراف أو أصناف
  /// أو أرقام فواتير أو أي نص حر من قاعدة البيانات.
  Future<Map<String, dynamic>> analysisMetrics(ReportRange range) async {
    final values = await Future.wait<Object>([
      financialSummary(range),
      monthlySalesPurchases(months: 6),
      lowStock(),
      opsCounts(),
    ]);
    final summary = values[0] as FinancialSummary;
    final monthly = values[1] as List<MonthlyPoint>;
    final lowStockItems = values[2] as List<LowStockItem>;
    final operations =
        values[3] as ({int activeProjects, int openMaintenance});
    return {
      'salesTotalMinor': summary.salesTotalMinor,
      'salesPaidMinor': summary.salesPaidMinor,
      'purchasesTotalMinor': summary.purchasesTotalMinor,
      'purchasesPaidMinor': summary.purchasesPaidMinor,
      'salesCount': summary.salesCount,
      'purchasesCount': summary.purchasesCount,
      'openInvoicesCount': summary.openInvoicesCount,
      'overdueCount': summary.overdueCount,
      'monthly': [
        for (final point in monthly)
          {
            'year': point.year,
            'month': point.month,
            'salesMinor': point.salesMinor,
            'purchasesMinor': point.purchasesMinor,
          },
      ],
      'lowStockCount': lowStockItems.length,
      'activeProjects': operations.activeProjects,
      'openMaintenance': operations.openMaintenance,
    };
  }

  /// عدد المشاريع النشطة وطلبات الصيانة المفتوحة (للبطاقات السريعة).
  Future<({int activeProjects, int openMaintenance})> opsCounts() async {
    final projects = await (_db.select(
      _db.projects,
    )..where((t) => t.archivedAt.isNull() & t.status.equals('active'))).get();
    final orders =
        await (_db.select(_db.maintenanceOrders)..where(
              (t) =>
                  t.archivedAt.isNull() &
                  t.status.isNotIn(['delivered', 'cancelled']),
            ))
            .get();
    return (activeProjects: projects.length, openMaintenance: orders.length);
  }
}
