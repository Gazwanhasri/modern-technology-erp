import 'package:material_ui/material_ui.dart';

/// أقسام النظام. `phase` رقم المرحلة التي يُنفذ فيها القسم.
enum Section {
  dashboard('لوحة التحكم', Icons.space_dashboard_outlined, 2),
  invoices('الفواتير', Icons.receipt_long_outlined, 4),
  customers('العملاء', Icons.people_alt_outlined, 3),
  suppliers('الموردون', Icons.local_shipping_outlined, 3),
  products('الأصناف', Icons.category_outlined, 3),
  cash('الصندوق والحسابات', Icons.account_balance_wallet_outlined, 5),
  projects('المشاريع', Icons.solar_power_outlined, 6),
  maintenance('الصيانة', Icons.build_outlined, 6),
  whatsapp('WhatsApp', Icons.chat_outlined, 7),
  reports('التقارير', Icons.bar_chart_outlined, 9),
  settings('الإعدادات', Icons.settings_outlined, 2);

  const Section(this.label, this.icon, this.phase);

  final String label;
  final IconData icon;
  final int phase;
}
