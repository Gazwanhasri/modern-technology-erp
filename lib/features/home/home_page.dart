import 'package:material_ui/material_ui.dart';

/// شاشة البداية للمرحلة الأولى: تعرض الأقسام وتوضّح أنها لم تُنفذ بعد.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  static const notImplemented = 'لم يُنفذ بعد';

  static const sections = <(String, IconData, int)>[
    ('لوحة التحكم', Icons.dashboard_outlined, 2),
    ('العملاء', Icons.people_outline, 3),
    ('الموردون', Icons.local_shipping_outlined, 3),
    ('الأصناف', Icons.category_outlined, 3),
    ('الفواتير', Icons.receipt_long_outlined, 4),
    ('الصندوق والحسابات', Icons.account_balance_wallet_outlined, 5),
    ('المشاريع', Icons.solar_power_outlined, 6),
    ('الصيانة', Icons.build_outlined, 6),
    ('WhatsApp', Icons.chat_outlined, 7),
    ('التقارير', Icons.bar_chart_outlined, 9),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التقنية الحديثة ERP')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Modern Technology ERP',
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              for (final (name, icon, phase) in sections)
                Card(
                  child: ListTile(
                    leading: Icon(icon),
                    title: Text(name),
                    subtitle: Text('$notImplemented · المرحلة $phase'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
