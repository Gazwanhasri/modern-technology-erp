import 'package:material_ui/material_ui.dart';

import '../data/app_database.dart';
import '../data/accounting_repository.dart';
import '../data/backup_service.dart';
import '../data/invoices_repository.dart';
import '../data/messaging_repository.dart';
import '../data/operations_repository.dart';
import '../data/parties_repository.dart';
import '../data/products_repository.dart';
import '../data/reports_repository.dart';
import '../features/accounting/accounting_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/customers/customers_page.dart';
import '../features/invoices/invoices_page.dart';
import '../features/maintenance/maintenance_page.dart';
import '../features/projects/projects_page.dart';
import '../features/products/products_page.dart';
import '../features/reports/reports_page.dart';
import '../features/settings/settings_page.dart';
import '../features/suppliers/suppliers_page.dart';
import '../features/whatsapp/whatsapp_page.dart';
import '../shared/brand_logo.dart';
import '../sync/sync_client.dart';
import 'sections.dart';
import 'sync_settings.dart';
import 'theme.dart';
import 'theme_controller.dart';

/// الهيكل العام: قائمة جانبية للشاشات الكبيرة وشريط سفلي للهاتف.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.theme,
    required this.syncSettings,
    required this.database,
  });

  final ThemeController theme;
  final SyncSettings syncSettings;
  final AppDatabase database;

  /// أقل عرض تظهر عنده القائمة الجانبية بدل الشريط السفلي.
  static const sidebarBreakpoint = 900.0;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _phoneTabs = [
    Section.dashboard,
    Section.invoices,
    Section.customers,
  ];

  late final _customers = CustomersRepository(widget.database);
  late final _suppliers = SuppliersRepository(widget.database);
  late final _products = ProductsRepository(widget.database);
  late final _accounting = AccountingRepository(widget.database);
  late final _invoices = InvoicesRepository(
    widget.database,
    accounting: _accounting,
  );
  late final _projects = ProjectsRepository(widget.database);
  late final _maintenance = MaintenanceRepository(widget.database);
  late final _messaging = MessagingRepository(widget.database);
  late final _reports = ReportsRepository(widget.database);

  Section _current = Section.dashboard;

  @override
  void initState() {
    super.initState();
    _autoSyncOnOpen();
  }

  /// المزامنة التلقائية عند فتح التطبيق (المرحلة 8): عند تفعيل الخيار
  /// ووجود إعدادات خادم مكتملة، تُرفع نسخة كاملة إلى الخادم في
  /// الخلفية دون حظر الواجهة. أي فشل يُبتلع بصمت؛ العمل المحلي
  /// يبقى مستقلًا والرفع اليدوي متاح دائمًا من الإعدادات.
  /// ملاحظة: لا يوجد جلب من الخادم ولا مزامنة تفاضلية بعد.
  Future<void> _autoSyncOnOpen() async {
    final settings = widget.syncSettings;
    if (!settings.autoSync || !settings.isConfigured) return;
    try {
      final backup = await BackupService(widget.database).exportAll();
      await SyncClient(settings).pushBackup(backup);
    } catch (_) {
      // صامت عمدًا: انقطاع الشبكة لا يجب أن يعطل فتح التطبيق.
    }
  }

  void _open(Section section) => setState(() => _current = section);

  Widget _page() => switch (_current) {
    Section.dashboard => DashboardPage(
      onOpen: _open,
      invoices: _invoices,
      accounting: _accounting,
    ),
    Section.settings => SettingsPage(
      theme: widget.theme,
      syncSettings: widget.syncSettings,
      database: widget.database,
    ),
    Section.cash => AccountingPage(
      accounting: _accounting,
      customers: _customers,
      suppliers: _suppliers,
    ),
    Section.invoices => InvoicesPage(
      invoices: _invoices,
      customers: _customers,
      suppliers: _suppliers,
      products: _products,
      messaging: _messaging,
    ),
    Section.customers => CustomersPage(repository: _customers),
    Section.suppliers => SuppliersPage(repository: _suppliers),
    Section.products => ProductsPage(repository: _products),
    Section.projects => ProjectsPage(
      projects: _projects,
      customers: _customers,
      invoices: _invoices,
    ),
    Section.maintenance => MaintenancePage(
      maintenance: _maintenance,
      customers: _customers,
      products: _products,
      invoices: _invoices,
      messaging: _messaging,
    ),
    Section.whatsapp => WhatsAppPage(messaging: _messaging),
    Section.reports => ReportsPage(reports: _reports),
  };

  Future<void> _showMore() async {
    final picked = await showModalBottomSheet<Section>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in Section.values)
              if (!_phoneTabs.contains(s))
                ListTile(
                  leading: Icon(s.icon),
                  title: Text(s.label),
                  selected: s == _current,
                  onTap: () => Navigator.pop(context, s),
                ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _open(picked);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AppShell.sidebarBreakpoint;
    final tab = _phoneTabs.indexOf(_current);

    // زر الرجوع في Android يعيد إلى لوحة التحكم قبل الخروج من التطبيق.
    return PopScope(
      canPop: _current == Section.dashboard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(Section.dashboard);
      },
      child: Scaffold(
        appBar: wide
            ? null
            : AppBar(
                backgroundColor: Brand.navy,
                foregroundColor: Colors.white,
                title: Row(
                  children: [
                    const BrandLogo(size: 32),
                    const SizedBox(width: 10),
                    Flexible(child: Text(_current.label)),
                  ],
                ),
              ),
        body: wide
            ? Row(
                children: [
                  _Sidebar(current: _current, onOpen: _open),
                  Expanded(child: SafeArea(child: _page())),
                ],
              )
            : _page(),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: tab < 0 ? _phoneTabs.length : tab,
                onDestinationSelected: (i) =>
                    i < _phoneTabs.length ? _open(_phoneTabs[i]) : _showMore(),
                destinations: [
                  for (final s in _phoneTabs)
                    NavigationDestination(
                      icon: Icon(s.icon),
                      label: s == Section.dashboard ? 'الرئيسية' : s.label,
                    ),
                  const NavigationDestination(
                    icon: Icon(Icons.menu),
                    label: 'المزيد',
                  ),
                ],
              ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.current, required this.onOpen});

  final Section current;
  final ValueChanged<Section> onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.navy,
      child: SizedBox(
        width: 250,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 8, 4, 20),
                child: Row(
                  children: [
                    BrandLogo(size: 46),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'التقنية الحديثة',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Modern Technology ERP',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: Brand.gold, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              for (final s in Section.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(s.icon),
                    title: Text(s.label, style: const TextStyle(fontSize: 15)),
                    selected: s == current,
                    iconColor: Colors.white70,
                    textColor: Colors.white70,
                    selectedColor: Brand.gold,
                    selectedTileColor: Colors.white.withValues(alpha: .10),
                    onTap: () => onOpen(s),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
