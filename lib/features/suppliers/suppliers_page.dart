import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/parties_repository.dart';
import '../../shared/entity_list.dart';
import '../customers/customers_page.dart' show PartyFormSheet;

/// صفحة الموردين: قائمة قابلة للبحث مع إضافة وتحرير وأرشفة واستعادة.
class SuppliersPage extends StatelessWidget {
  const SuppliersPage({super.key, required this.repository});

  final SuppliersRepository repository;

  Future<void> _showForm(BuildContext context, {Supplier? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PartyFormSheet(
        title: existing == null ? 'مورد جديد' : 'تحرير مورد',
        initialName: existing?.name,
        initialPhone: existing?.phone,
        initialEmail: existing?.email,
        initialAddress: existing?.address,
        initialNotes: existing?.notes,
        initialBalanceMinor: existing?.openingBalanceMinor ?? 0,
        balanceLabel: 'الرصيد الافتتاحي (مستحق له)',
        onSave: (draft) async {
          if (existing == null) {
            await repository.create(draft);
          } else {
            await repository.update(existing.id, draft);
          }
        },
      ),
    );
  }

  Future<void> _confirmArchive(
    BuildContext context,
    Supplier supplier,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${supplier.name}؟'),
        content: const Text(
          'سيُخفى من القائمة الرئيسية ويمكن استعادته لاحقًا من الأرشيف. '
          'لا يُحذف أي سجل فعليًا.',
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
      await repository.archive(supplier.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'الموردون',
      icon: Icons.local_shipping_outlined,
      emptyMessage: 'أضف أول مورد لبدء تسجيل المشتريات منه.',
      onAdd: () => _showForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<Supplier>(
        stream: repository.watchActive(),
        query: query,
        emptyTitle: 'لا يوجد موردون بعد',
        emptyMessage: 'أضف أول مورد لبدء تسجيل المشتريات منه.',
        itemIcon: Icons.local_shipping_outlined,
        itemTitle: (s) => s.name,
        itemSubtitle: (s) {
          final parts = <String>[];
          if (s.phone != null) parts.add(s.phone!);
          if (s.openingBalanceMinor != 0) {
            parts.add('رصيد افتتاحي: ${formatMoney(s.openingBalanceMinor)}');
          }
          return parts.isEmpty ? null : parts.join(' · ');
        },
        onTap: (s) => _showForm(context, existing: s),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (s) => _confirmArchive(context, s),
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
                'الموردون المؤرشفون',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<Supplier>(
                stream: repository.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد موردون مؤرشفون.',
                itemTitle: (s) => s.name,
                itemSubtitle: (s) => s.phone,
                onTap: (s) async {
                  await repository.restore(s.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (s) => repository.restore(s.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
