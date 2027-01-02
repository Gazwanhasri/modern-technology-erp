import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/invoices_repository.dart';
import '../../data/messaging_repository.dart';
import '../../data/parties_repository.dart';
import '../../printing/invoice_pdf.dart';
import '../../shared/load_error.dart';
import '../../whatsapp/launcher.dart';

/// تفاصيل فاتورة: بنود، إجماليات، دفع، إلغاء، طباعة PDF.
class InvoiceDetailsSheet extends StatelessWidget {
  const InvoiceDetailsSheet({
    super.key,
    required this.repository,
    required this.invoiceId,
    required this.messaging,
    required this.customers,
    required this.suppliers,
  });

  final InvoicesRepository repository;
  final String invoiceId;
  final MessagingRepository messaging;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<InvoiceWithItems>(
      future: repository.getWithItems(invoiceId),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const LoadError();
        if (!snapshot.hasData) {
          return const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final inv = snapshot.data!.invoice;
        final items = snapshot.data!.items;
        final cancelled = inv.cancelledAt != null;
        final remaining = inv.totalMinor - inv.paidMinor;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${inv.number} · ${inv.partyName}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${inv.kind == 'sale' ? 'مبيعات' : 'مشتريات'} · ${inv.issuedAt.year}/${inv.issuedAt.month.toString().padLeft(2, '0')}/${inv.issuedAt.day.toString().padLeft(2, '0')}'
                  '${cancelled ? ' · ملغاة' : ''}',
                ),
                const SizedBox(height: 16),
                for (final item in items)
                  ListTile(
                    dense: true,
                    title: Text(item.name),
                    subtitle: Text(
                      '${v.formatQuantity(item.quantityMilli)} ${item.unit} × ${formatMoney(item.unitPriceMinor)}',
                    ),
                    trailing: Text(formatMoney(item.lineTotalMinor)),
                  ),
                const Divider(),
                _sumRow('المجموع الفرعي', formatMoney(inv.subtotalMinor)),
                if (inv.discountMinor != 0)
                  _sumRow('الخصم', formatMoney(inv.discountMinor)),
                if (inv.taxMinor != 0)
                  _sumRow('الضريبة', formatMoney(inv.taxMinor)),
                _sumRow('الإجمالي', formatMoney(inv.totalMinor), bold: true),
                _sumRow('المدفوع', formatMoney(inv.paidMinor)),
                _sumRow('المتبقي', formatMoney(remaining), bold: true),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _print(context, inv, items),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('طباعة / PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _sendWhatsApp(context, inv, remaining),
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('WhatsApp'),
                    ),
                    if (!cancelled && remaining > 0)
                      OutlinedButton.icon(
                        onPressed: () => _pay(context, inv),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('تسجيل دفعة'),
                      ),
                    if (!cancelled)
                      OutlinedButton.icon(
                        onPressed: () => _cancel(context, inv),
                        icon: const Icon(Icons.cancel_outlined),
                        label: const Text('إلغاء الفاتورة'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// إرسال تفاصيل الفاتورة عبر WhatsApp: يجلب هاتف الطرف من مستودعه،
  /// يبني نصًا من القالب الافتراضي، يفتح الرابط، ويسجل الرسالة.
  Future<void> _sendWhatsApp(
    BuildContext context,
    Invoice inv,
    int remaining,
  ) async {
    String? phone;
    if (inv.kind == 'sale') {
      final rows = await customers.watchActive().first;
      final archived = await customers.watchArchived().first;
      final found = [...rows, ...archived].where((c) => c.id == inv.partyId);
      if (found.isNotEmpty) phone = found.first.phone;
    } else {
      final rows = await suppliers.watchActive().first;
      final archived = await suppliers.watchArchived().first;
      final found = [...rows, ...archived].where((c) => c.id == inv.partyId);
      if (found.isNotEmpty) phone = found.first.phone;
    }
    if (!context.mounted) return;
    final normalized = normalizePhone(phone);
    if (normalized == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            phone == null
                ? 'لا يوجد رقم هاتف مسجل لهذا الطرف'
                : 'رقم هاتف الطرف غير صالح',
          ),
        ),
      );
      return;
    }
    final body = remaining > 0
        ? renderTemplate(defaultTemplates[1].body, {
            'name': inv.partyName,
            'remaining': formatMoney(remaining),
            'number': inv.number,
            'total': formatMoney(inv.totalMinor),
          })
        : renderTemplate(defaultTemplates[0].body, {
            'name': inv.partyName,
            'number': inv.number,
            'total': formatMoney(inv.totalMinor),
            'remaining': formatMoney(remaining),
          });
    final opened = await openExternal(whatsappUri(normalized, body));
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح WhatsApp على هذا الجهاز')),
      );
      return;
    }
    await messaging.logMessage(
      MessageLogDraft(
        recipientName: inv.partyName,
        recipientPhone: normalized,
        body: body,
        referenceType: 'invoice',
        referenceId: inv.id,
      ),
    );
  }

  Widget _sumRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
          Text(
            value,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
        ],
      ),
    );
  }

  Future<void> _print(
    BuildContext context,
    Invoice inv,
    List<InvoiceItem> items,
  ) async {
    final doc = await buildInvoicePdf(invoice: inv, items: items);
    final bytes = await doc.save();
    if (!context.mounted) return;
    await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: 'invoice-${inv.number}.pdf',
    );
  }

  Future<void> _pay(BuildContext context, Invoice inv) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل دفعة'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'المبلغ',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final amount = parseMoney(controller.text);
    if (amount == null || amount <= 0) return;
    await repository.recordPayment(inv.id, amount);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _cancel(BuildContext context, Invoice inv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إلغاء ${inv.number}؟'),
        content: const Text(
          'ستُعكس حركات المخزون وستبقى الفاتورة ظاهرة كملغاة. لا يمكن التراجع من هنا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('عودة'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إلغاء الفاتورة'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repository.cancel(inv.id);
    if (context.mounted) Navigator.pop(context);
  }
}
