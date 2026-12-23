import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../app/theme.dart';
import '../../shared/empty_state.dart';

typedef _Kpi = (String, IconData, Section);

const _kpis = <_Kpi>[
  ('مبيعات اليوم', Icons.today_outlined, Section.invoices),
  ('مبيعات الشهر', Icons.trending_up, Section.invoices),
  ('المشتريات', Icons.shopping_cart_outlined, Section.invoices),
  ('المصروفات', Icons.payments_outlined, Section.cash),
  ('صافي الربح', Icons.savings_outlined, Section.reports),
  ('المقبوضات', Icons.call_received, Section.cash),
  ('المدفوعات', Icons.call_made, Section.cash),
  ('رصيد الصندوق', Icons.account_balance_wallet_outlined, Section.cash),
  ('أرصدة العملاء', Icons.people_alt_outlined, Section.customers),
  ('أرصدة الموردين', Icons.local_shipping_outlined, Section.suppliers),
  ('فواتير مستحقة', Icons.pending_actions_outlined, Section.invoices),
  ('دفعات متأخرة', Icons.warning_amber_outlined, Section.invoices),
  ('مشاريع جارية', Icons.solar_power_outlined, Section.projects),
  ('صيانة مفتوحة', Icons.build_outlined, Section.maintenance),
];

const _recent = <(String, Section)>[
  ('آخر الفواتير', Section.invoices),
  ('آخر العمليات المالية', Section.cash),
  ('آخر المشاريع', Section.projects),
  ('آخر أعمال الصيانة', Section.maintenance),
];

/// لوحة التحكم. لا تعرض أي أرقام قبل وجود بيانات حقيقية.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.onOpen});

  final ValueChanged<Section> onOpen;

  @override
  Widget build(BuildContext context) {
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
        final half = width >= 700 ? (width - gap) / 2 : width;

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
                      for (final kpi in _kpis)
                        SizedBox(
                          width: cardWidth,
                          child: _KpiCard(kpi: kpi, onOpen: onOpen),
                        ),
                    ],
                  ),
                  const SizedBox(height: gap),
                  const Card(
                    child: EmptyState(
                      icon: Icons.insert_chart_outlined,
                      title: 'المبيعات والمشتريات والمصروفات والأرباح',
                      message: 'يظهر الرسم البياني بعد تسجيل أول العمليات.',
                    ),
                  ),
                  const SizedBox(height: gap),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final (title, section) in _recent)
                        SizedBox(
                          width: half,
                          child: Card(
                            child: InkWell(
                              onTap: () => onOpen(section),
                              child: EmptyState(
                                icon: section.icon,
                                title: title,
                                message: 'لا توجد سجلات بعد',
                              ),
                            ),
                          ),
                        ),
                    ],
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
            'ملخص المؤسسة المالي والتشغيلي. تظهر الأرقام بعد إضافة أقسام البيانات.',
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
    final (label, icon, section) = kpi;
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
                '—',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'لا توجد بيانات بعد',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
