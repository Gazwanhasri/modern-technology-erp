import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/invoice_tables.dart';
import '../../data/invoices_repository.dart';
import '../../data/messaging_repository.dart';
import '../../data/parties_repository.dart';
import '../../data/products_repository.dart';
import '../../shared/empty_state.dart';
import 'invoice_create_sheet.dart';
import 'invoice_details_sheet.dart';

export 'invoice_create_sheet.dart';
export 'invoice_details_sheet.dart';

/// صفحة الفواتير: تبويبا بيع/شراء، قائمة، إنشاء، تفاصيل، دفع، إلغاء، طباعة.
class InvoicesPage extends StatefulWidget {
  const InvoicesPage({
    super.key,
    required this.invoices,
    required this.customers,
    required this.suppliers,
    required this.products,
    required this.messaging,
  });

  final InvoicesRepository invoices;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final ProductsRepository products;
  final MessagingRepository messaging;

  @override
  State<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends State<InvoicesPage> {
  InvoiceKind _kind = InvoiceKind.sale;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final selector = SegmentedButton<InvoiceKind>(
                segments: const [
                  ButtonSegment(
                    value: InvoiceKind.sale,
                    icon: Icon(Icons.sell_outlined),
                    label: Text('مبيعات'),
                  ),
                  ButtonSegment(
                    value: InvoiceKind.purchase,
                    icon: Icon(Icons.shopping_cart_outlined),
                    label: Text('مشتريات'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              );
              if (constraints.maxWidth < 600) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long_outlined, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'الفواتير',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: selector,
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () => _showCreate(context),
                      icon: const Icon(Icons.add),
                      label: const Text('إنشاء فاتورة'),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'الفواتير',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  selector,
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _showCreate(context),
                    icon: const Icon(Icons.add),
                    label: const Text('فاتورة'),
                  ),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Invoice>>(
            stream: widget.invoices.watchAll(kind: _kind),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: EmptyState(
                    icon: Icons.error_outline,
                    title: 'تعذر تحميل الفواتير',
                    message: '${snapshot.error}',
                  ),
                );
              }
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty) {
                return Center(
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: _kind == InvoiceKind.sale
                        ? 'لا توجد فواتير مبيعات بعد'
                        : 'لا توجد فواتير مشتريات بعد',
                    message: 'أنشئ أول فاتورة من زر «فاتورة».',
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final inv = rows[i];
                  final cancelled = inv.cancelledAt != null;
                  final remaining = inv.totalMinor - inv.paidMinor;
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        cancelled
                            ? Icons.cancel_outlined
                            : _kind == InvoiceKind.sale
                            ? Icons.sell_outlined
                            : Icons.shopping_cart_outlined,
                        color: cancelled ? Colors.red : null,
                      ),
                      title: Text(
                        '${inv.number} · ${inv.partyName}',
                        style: TextStyle(
                          decoration: cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: Text(
                        '${_fmtDate(inv.issuedAt)} · الإجمالي ${formatMoney(inv.totalMinor)}'
                        '${cancelled ? '' : ' · المتبقي ${formatMoney(remaining)}'}'
                        '${cancelled ? ' · ملغاة' : ' · ${_status(inv)}'}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _showDetails(context, inv.id),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  String _status(Invoice inv) => switch (inv.status) {
    'paid' => 'مدفوعة',
    'partial' => 'جزئية',
    'cancelled' => 'ملغاة',
    _ => 'مفتوحة',
  };

  String _fmtDate(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  Future<void> _showCreate(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InvoiceCreateSheet(
        kind: _kind,
        invoices: widget.invoices,
        customers: widget.customers,
        suppliers: widget.suppliers,
        products: widget.products,
      ),
    );
  }

  Future<void> _showDetails(BuildContext context, String id) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InvoiceDetailsSheet(
        repository: widget.invoices,
        invoiceId: id,
        messaging: widget.messaging,
        customers: widget.customers,
        suppliers: widget.suppliers,
      ),
    );
  }
}
