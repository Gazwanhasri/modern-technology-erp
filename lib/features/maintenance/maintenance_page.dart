import 'package:material_ui/material_ui.dart';

import '../../core/date_format.dart';
import '../../data/app_database.dart';
import '../../data/invoices_repository.dart';
import '../../data/messaging_repository.dart';
import '../../data/operations_repository.dart';
import '../../data/parties_repository.dart';
import '../../data/products_repository.dart';
import '../../shared/entity_list.dart';
import 'maintenance_details_sheet.dart';
import 'maintenance_form_sheet.dart';
import 'maintenance_labels.dart';

export 'maintenance_details_sheet.dart';
export 'maintenance_form_sheet.dart';
export 'maintenance_labels.dart';

/// صفحة الصيانة: استلام أجهزة، حالات، قطع وعمالة، ربط بفاتورة بيع.
class MaintenancePage extends StatelessWidget {
  const MaintenancePage({
    super.key,
    required this.maintenance,
    required this.customers,
    required this.products,
    required this.invoices,
    required this.messaging,
  });

  final MaintenanceRepository maintenance;
  final CustomersRepository customers;
  final ProductsRepository products;
  final InvoicesRepository invoices;
  final MessagingRepository messaging;

  Future<void> _showForm(
    BuildContext context, {
    MaintenanceOrder? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MaintenanceFormSheet(
        title: existing == null ? 'طلب صيانة جديد' : 'تحرير طلب صيانة',
        customers: customers,
        initial: existing,
        onSave: (draft) async {
          if (existing == null) {
            await maintenance.create(draft);
          }
        },
      ),
    );
  }

  Future<void> _showDetails(
    BuildContext context,
    MaintenanceOrder order,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MaintenanceDetailsSheet(
        maintenance: maintenance,
        products: products,
        invoices: invoices,
        customers: customers,
        messaging: messaging,
        orderId: order.id,
      ),
    );
  }

  Future<void> _confirmArchive(
    BuildContext context,
    MaintenanceOrder order,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${order.number}؟'),
        content: const Text(
          'سيُخفى الطلب من القائمة الرئيسية ويمكن استعادته من الأرشيف.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('أرشفة'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await maintenance.archive(order.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'الصيانة',
      icon: Icons.build_outlined,
      searchHint: 'بحث برقم الطلب أو الجهاز أو العميل…',
      emptyMessage: 'استلم أول جهاز لبدء متابعة الصيانة.',
      onAdd: () => _showForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<MaintenanceOrder>(
        stream: maintenance.watchActive(),
        query: query,
        emptyTitle: 'لا توجد طلبات صيانة بعد',
        emptyMessage: 'استلم أول جهاز لبدء متابعة الصيانة.',
        itemIcon: Icons.build_outlined,
        itemTitle: (o) => '${o.number} · ${o.device}',
        itemSubtitle: (o) {
          final parts = <String>[maintenanceStatusLabel(o.status)];
          if (o.customerName != null) parts.add(o.customerName!);
          if (o.promisedAt != null) {
            parts.add('الوعد ${fmtDate(o.promisedAt!)}');
          }
          return parts.join(' · ');
        },
        matches: (o, q) =>
            '${o.number} ${o.device} ${o.customerName ?? ''} ${o.serialNumber ?? ''}'
                .toLowerCase()
                .contains(q),
        onTap: (o) => _showDetails(context, o),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (o) => _confirmArchive(context, o),
      ),
    );
  }

  Future<void> _showArchived(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'طلبات الصيانة المؤرشفة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<MaintenanceOrder>(
                stream: maintenance.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد طلبات مؤرشفة.',
                itemTitle: (o) => '${o.number} · ${o.device}',
                itemSubtitle: (o) => maintenanceStatusLabel(o.status),
                onTap: (o) async {
                  await maintenance.restore(o.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (o) => maintenance.restore(o.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
