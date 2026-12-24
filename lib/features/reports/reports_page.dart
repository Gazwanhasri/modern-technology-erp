import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sync_settings.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../data/reports_repository.dart';
import '../../shared/empty_state.dart';
import 'report_analysis_card.dart';

/// صفحة التقارير (المرحلة 9): ملخص مالي بفلتر فترة، رسم آخر 6 أشهر،
/// كبار العملاء والموردين، تنبيهات المخزون والعمليات. كل الأرقام من
/// [ReportsRepository] والفواتير الملغاة مستبعدة دائمًا.
class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.reports,
    required this.syncSettings,
  });

  final ReportsRepository reports;
  final SyncSettings syncSettings;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  ReportRange _range = ReportRange.thisMonth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.bar_chart_outlined, size: 28),
                  const SizedBox(width: 10),
                  Expanded(child: Text('التقارير', style: text.titleLarge)),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in ReportRange.values)
                    ChoiceChip(
                      label: Text(r.label),
                      selected: r == _range,
                      onSelected: (_) => setState(() => _range = r),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FutureBuilder<FinancialSummary>(
                future: widget.reports.financialSummary(_range),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final s = snap.data;
                  if (s == null) {
                    return const EmptyState(
                      icon: Icons.bar_chart_outlined,
                      title: 'لا توجد بيانات',
                      message: 'تعذر تحميل الملخص المالي.',
                    );
                  }
                  return _summaryCards(context, s);
                },
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final analysis = ReportAnalysisCard(
                    reports: widget.reports,
                    settings: widget.syncSettings,
                    range: _range,
                  );
                  final chart = _monthlyChartCard();
                  final lowStock = _lowStockCard();
                  if (constraints.maxWidth >= 900) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: chart),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            children: [
                              analysis,
                              const SizedBox(height: 12),
                              lowStock,
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      analysis,
                      const SizedBox(height: 16),
                      chart,
                      const SizedBox(height: 16),
                      lowStock,
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 760;
                  final customers = _topPartiesCard(sale: true);
                  final suppliers = _topPartiesCard(sale: false);
                  return wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: customers),
                            const SizedBox(width: 12),
                            Expanded(child: suppliers),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            customers,
                            const SizedBox(height: 12),
                            suppliers,
                          ],
                        );
                },
              ),
              const SizedBox(height: 16),
              _opsCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryCards(BuildContext context, FinancialSummary s) {
    final cards = <(String, IconData, String, String?)>[
      (
        'مبيعات الفترة',
        Icons.trending_up,
        formatMoney(s.salesTotalMinor),
        '${s.salesCount} فاتورة',
      ),
      (
        'مشتريات الفترة',
        Icons.shopping_cart_outlined,
        formatMoney(s.purchasesTotalMinor),
        '${s.purchasesCount} فاتورة',
      ),
      (
        'المقبوض في الفترة',
        Icons.call_received,
        formatMoney(s.salesPaidMinor),
        null,
      ),
      (
        'المدفوع في الفترة',
        Icons.call_made,
        formatMoney(s.purchasesPaidMinor),
        null,
      ),
      (
        'المستحق على العملاء',
        Icons.people_alt_outlined,
        formatMoney(s.dueFromCustomersMinor),
        null,
      ),
      (
        'المستحق للموردين',
        Icons.local_shipping_outlined,
        formatMoney(s.dueToSuppliersMinor),
        null,
      ),
      (
        'فواتير مفتوحة',
        Icons.pending_actions_outlined,
        '${s.openInvoicesCount}',
        null,
      ),
      ('متأخرة الدفع', Icons.warning_amber_outlined, '${s.overdueCount}', null),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final (title, icon, value, sub) in cards)
          SizedBox(
            width: 250,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, color: Brand.royal),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (sub != null)
                      Text(sub, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _monthlyChartCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<List<MonthlyPoint>>(
          future: widget.reports.monthlySalesPurchases(),
          builder: (context, snap) {
            final points = snap.data ?? const <MonthlyPoint>[];
            final hasData = points.any(
              (p) => p.salesMinor > 0 || p.purchasesMinor > 0,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'المبيعات والمشتريات — آخر 6 أشهر',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (snap.connectionState == ConnectionState.waiting)
                  const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (!hasData)
                  const EmptyState(
                    icon: Icons.insert_chart_outlined,
                    title: 'لا توجد عمليات بعد',
                    message:
                        'أنشئ فاتورة بيع أو شراء ليظهر الرسم البياني الشهري.',
                  )
                else
                  SizedBox(height: 220, child: _barChart(points)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _barChart(List<MonthlyPoint> points) {
    var maxVal = 0;
    for (final p in points) {
      if (p.salesMinor > maxVal) maxVal = p.salesMinor;
      if (p.purchasesMinor > maxVal) maxVal = p.purchasesMinor;
    }
    return BarChart(
      BarChartData(
        maxY: maxVal == 0 ? 1 : maxVal * 1.15,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              getTitlesWidget: (value, _) => Text(
                formatMoney(value.round()),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, _) {
                final i = value.toInt();
                if (i < 0 || i >= points.length) return const SizedBox();
                final p = points[i];
                return Text(
                  '${p.year}/${p.month.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 10),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < points.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: points[i].salesMinor.toDouble(),
                  color: Brand.royal,
                  width: 14,
                ),
                BarChartRodData(
                  toY: points[i].purchasesMinor.toDouble(),
                  color: Brand.gold,
                  width: 14,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _topPartiesCard({required bool sale}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<List<PartyTotal>>(
          future: widget.reports.topParties(_range, sale: sale),
          builder: (context, snap) {
            final rows = snap.data ?? const <PartyTotal>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  sale ? 'كبار العملاء في الفترة' : 'كبار الموردين في الفترة',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (snap.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator())
                else if (rows.isEmpty)
                  const Text('لا توجد فواتير في هذه الفترة.'),
                for (final r in rows)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(r.partyName),
                    subtitle: Text(
                      '${r.count} فاتورة · متبقي ${formatMoney(r.remainingMinor)}',
                    ),
                    trailing: Text(formatMoney(r.totalMinor)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _lowStockCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<List<LowStockItem>>(
          future: widget.reports.lowStock(),
          builder: (context, snap) {
            final rows = snap.data ?? const <LowStockItem>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'تنبيه المخزون المنخفض (حبة أو أقل)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (snap.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator())
                else if (rows.isEmpty)
                  const Text('لا توجد أصناف منخفضة المخزون حاليًا.'),
                for (final r in rows)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      r.product.stockMilli <= 0
                          ? Icons.error_outline
                          : Icons.warning_amber_outlined,
                      color: r.product.stockMilli <= 0
                          ? Colors.red
                          : Brand.gold,
                    ),
                    title: Text(r.product.name),
                    subtitle: Text(
                      'المخزون ${(r.product.stockMilli / 1000).toStringAsFixed(0)} · '
                      'قيمة المخزون ${formatMoney(r.valueMinor)}',
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _opsCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<({int activeProjects, int openMaintenance})>(
          future: widget.reports.opsCounts(),
          builder: (context, snap) {
            final counts = snap.data;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'العمليات الجارية',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (snap.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator())
                else if (counts == null)
                  const Text('تعذر تحميل الأعداد.'),
                if (counts != null &&
                    snap.connectionState != ConnectionState.waiting) ...[
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.solar_power_outlined),
                    title: const Text('مشاريع نشطة'),
                    trailing: Text('${counts.activeProjects}'),
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.build_outlined),
                    title: const Text('طلبات صيانة مفتوحة'),
                    trailing: Text('${counts.openMaintenance}'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
