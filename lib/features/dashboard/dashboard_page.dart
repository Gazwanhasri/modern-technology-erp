import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../data/accounting_repository.dart';
import '../../data/app_database.dart';
import '../../data/invoices_repository.dart';
import '../../shared/empty_state.dart';
import 'widgets/today_collections_card.dart';

typedef _Kpi = (String, IconData, Section, String);

/// لوحة التحكم بأرقام حقيقية من الفواتير، ورسم آخر 7 أيام.
class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.onOpen,
    this.invoices,
    this.accounting,
  });

  final ValueChanged<Section> onOpen;
  final InvoicesRepository? invoices;
  final AccountingRepository? accounting;

  @override
  Widget build(BuildContext context) {
    final repo = invoices;
    if (repo == null) {
      return const Center(
        child: EmptyState(
          icon: Icons.space_dashboard_outlined,
          title: 'لوحة التحكم',
          message: 'لا توجد بيانات بعد',
        ),
      );
    }
    final acc = accounting;
    if (acc == null) {
      return StreamBuilder<List<Invoice>>(
        stream: repo.watchAll(),
        builder: (context, snapshot) {
          final rows = (snapshot.data ?? const <Invoice>[])
              .where((r) => r.cancelledAt == null)
              .toList();
          return _body(
            context,
            rows,
            cashBalance: null,
            dueFromCustomers: null,
          );
        },
      );
    }
    return StreamBuilder<List<CashMovement>>(
      stream: acc.watchCash(),
      builder: (context, cashSnapshot) {
        final cashRows = cashSnapshot.data ?? const <CashMovement>[];
        var cashIn = 0;
        var cashOut = 0;
        for (final r in cashRows) {
          if (r.direction == 'in') {
            cashIn += r.amountMinor;
          } else {
            cashOut += r.amountMinor;
          }
        }
        return StreamBuilder<List<Invoice>>(
          stream: repo.watchAll(),
          builder: (context, snapshot) {
            final rows = (snapshot.data ?? const <Invoice>[])
                .where((r) => r.cancelledAt == null)
                .toList();
            var dueCustomers = 0;
            for (final r in rows) {
              if (r.kind == 'sale') dueCustomers += r.totalMinor - r.paidMinor;
            }
            return _body(
              context,
              rows,
              cashBalance: cashIn - cashOut,
              dueFromCustomers: dueCustomers,
            );
          },
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    List<Invoice> rows, {
    required int? cashBalance,
    required int? dueFromCustomers,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var salesToday = 0, salesMonth = 0, purchasesMonth = 0;
    var received = 0, paidOut = 0, overdue = 0, openCount = 0;
    for (final r in rows) {
      final isSale = r.kind == 'sale';
      final issuedDay = DateTime(
        r.issuedAt.year,
        r.issuedAt.month,
        r.issuedAt.day,
      );
      if (isSale) {
        if (issuedDay == today) salesToday += r.totalMinor;
        if (r.issuedAt.year == now.year && r.issuedAt.month == now.month) {
          salesMonth += r.totalMinor;
        }
        received += r.paidMinor;
      } else {
        if (r.issuedAt.year == now.year && r.issuedAt.month == now.month) {
          purchasesMonth += r.totalMinor;
        }
        paidOut += r.paidMinor;
      }
      if (r.paidMinor < r.totalMinor) {
        openCount++;
        if (r.dueAt != null && r.dueAt!.isBefore(now)) overdue++;
      }
    }
    final profit = salesMonth - purchasesMonth;

    // آخر 7 أيام: مبيعات مقابل مشتريات
    final days = List.generate(7, (i) {
      final d = today.subtract(Duration(days: 6 - i));
      var s = 0, p = 0;
      for (final r in rows) {
        final day = DateTime(r.issuedAt.year, r.issuedAt.month, r.issuedAt.day);
        if (day == d) {
          if (r.kind == 'sale') {
            s += r.totalMinor;
          } else {
            p += r.totalMinor;
          }
        }
      }
      return (d, s, p);
    });
    final maxVal = days.fold<int>(
      0,
      (m, d) => d.$2 > m ? d.$2 : (d.$3 > m ? d.$3 : m),
    );

    final kpis = <_Kpi>[
      (
        'مبيعات اليوم',
        Icons.today_outlined,
        Section.invoices,
        formatMoney(salesToday),
      ),
      (
        'مبيعات الشهر',
        Icons.trending_up,
        Section.invoices,
        formatMoney(salesMonth),
      ),
      (
        'مشتريات الشهر',
        Icons.shopping_cart_outlined,
        Section.invoices,
        formatMoney(purchasesMonth),
      ),
      (
        'صافي الشهر (مبيعات-مشتريات)',
        Icons.savings_outlined,
        Section.reports,
        formatMoney(profit),
      ),
      (
        'المقبوضات',
        Icons.call_received,
        Section.invoices,
        formatMoney(received),
      ),
      ('المدفوعات', Icons.call_made, Section.invoices, formatMoney(paidOut)),
      (
        'فواتير مفتوحة',
        Icons.pending_actions_outlined,
        Section.invoices,
        '$openCount',
      ),
      ('متأخرة', Icons.warning_amber_outlined, Section.invoices, '$overdue'),
      if (cashBalance != null)
        (
          'رصيد الصندوق',
          Icons.account_balance_wallet_outlined,
          Section.cash,
          formatMoney(cashBalance),
        ),
      if (dueFromCustomers != null)
        (
          'المستحق على العملاء',
          Icons.people_alt_outlined,
          Section.cash,
          formatMoney(dueFromCustomers),
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = constraints.maxWidth < 600 ? 12.0 : 24.0;
        final width = (constraints.maxWidth - padding * 2).clamp(0.0, 1400.0);
        const gap = 12.0;
        final columns = width >= 1150
            ? 5
            : width >= 850
            ? 4
            : width >= 560
            ? 3
            : 2;
        final cardWidth = (width - gap * (columns - 1)) / columns;
        return SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: Center(
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Banner(),
                  const SizedBox(height: gap),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final kpi in kpis)
                        SizedBox(
                          width: cardWidth,
                          child: _KpiCard(kpi: kpi, onOpen: onOpen),
                        ),
                    ],
                  ),
                  const SizedBox(height: gap),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: rows.isEmpty
                          ? const EmptyState(
                              icon: Icons.insert_chart_outlined,
                              title: 'لا توجد عمليات بعد',
                              message: 'أنشئ فاتورة بيع أو شراء ليظهر الرسم البياني.',
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'المبيعات والمشتريات — آخر 7 أيام',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 220,
                                  child: BarChart(
                                    BarChartData(
                                      maxY: maxVal == 0
                                          ? 1
                                          : maxVal.toDouble() * 1.15,
                                      gridData: const FlGridData(
                                        show: true,
                                        drawVerticalLine: false,
                                      ),
                                      borderData: FlBorderData(show: false),
                                      titlesData: FlTitlesData(
                                        leftTitles: const AxisTitles(
                                          sideTitles: SideTitles(
                                            showTitles: false,
                                          ),
                                        ),
                                        topTitles: const AxisTitles(
                                          sideTitles: SideTitles(
                                            showTitles: false,
                                          ),
                                        ),
                                        rightTitles: const AxisTitles(
                                          sideTitles: SideTitles(
                                            showTitles: false,
                                          ),
                                        ),
                                        bottomTitles: AxisTitles(
                                          sideTitles: SideTitles(
                                            showTitles: true,
                                            getTitlesWidget: (value, meta) {
                                              final i = value.toInt();
                                              if (i < 0 || i >= days.length) {
                                                return const SizedBox.shrink();
                                              }
                                              final d = days[i].$1;
                                              return Text(
                                                '${d.day}/${d.month}',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                      barGroups: [
                                        for (var i = 0; i < days.length; i++)
                                          BarChartGroupData(
                                            x: i,
                                            barRods: [
                                              BarChartRodData(
                                                toY: days[i].$2.toDouble(),
                                                color: Brand.royal,
                                                width: 10,
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(4),
                                                    ),
                                              ),
                                              BarChartRodData(
                                                toY: days[i].$3.toDouble(),
                                                color: Brand.gold,
                                                width: 10,
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(4),
                                                    ),
                                              ),
                                            ],
                                            barsSpace: 4,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _LegendDot(
                                      color: Brand.royal,
                                      label: 'مبيعات',
                                    ),
                                    SizedBox(width: 20),
                                    _LegendDot(
                                      color: Brand.gold,
                                      label: 'مشتريات',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: gap),
                  TodayCollectionsCard(
                    items: [
                      for (final r in rows)
                        if (r.kind == 'sale' && r.paidMinor < r.totalMinor)
                          PendingCollectionItem(
                            customerName: r.partyName,
                            phoneE164: '',
                            projectTitle: 'فاتورة ${r.number}',
                            stageTitle: 'متبقي للتحصيل',
                            amountFormatted: formatMoney(
                              r.totalMinor - r.paidMinor,
                            ),
                          ),
                    ],
                    onRemindWhatsApp: (_) => onOpen(Section.whatsapp),
                  ),
                  const SizedBox(height: gap),
                  Card(
                    child: InkWell(
                      onTap: () => onOpen(Section.invoices),
                      child: const EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'أحدث الفواتير',
                        message: 'اضغط لفتح قسم الفواتير وإنشاء أو مراجعة أي فاتورة.',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(label),
    ],
  );
}

class _Banner extends StatelessWidget {
  const _Banner();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(colors: [Brand.navy, Brand.royal]),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'أهلاً بك',
            style: TextStyle(
              color: Brand.gold,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'ملخص المؤسسة المالي والتشغيلي — أرقام حقيقية من فواتيرك.',
            style: TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.kpi, required this.onOpen});
  final _Kpi kpi;
  final ValueChanged<Section> onOpen;
  @override
  Widget build(BuildContext context) {
    final (label, icon, section, value) = kpi;
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: () => onOpen(section),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(height: 10),
              Text(label, style: theme.textTheme.bodyMedium),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
