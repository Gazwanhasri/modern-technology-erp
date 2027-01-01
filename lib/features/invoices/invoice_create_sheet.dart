import 'package:material_ui/material_ui.dart';

import '../../core/invoice_calc.dart';
import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/invoice_tables.dart';
import '../../data/invoices_repository.dart';
import '../../data/parties_repository.dart';
import '../../data/products_repository.dart';

/// نموذج إنشاء فاتورة: طرف + بنود ديناميكية + خصم وضريبة ودفعة أولى.
class InvoiceCreateSheet extends StatefulWidget {
  const InvoiceCreateSheet({
    super.key,
    required this.kind,
    required this.invoices,
    required this.customers,
    required this.suppliers,
    required this.products,
  });

  final InvoiceKind kind;
  final InvoicesRepository invoices;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final ProductsRepository products;

  @override
  State<InvoiceCreateSheet> createState() => _InvoiceCreateSheetState();
}

class _Line {
  _Line();
  String? productId;
  final name = TextEditingController();
  final qty = TextEditingController(text: '1');
  final price = TextEditingController();
  String unit = 'حبة';
  void dispose() {
    name.dispose();
    qty.dispose();
    price.dispose();
  }
}

class _InvoiceCreateSheetState extends State<InvoiceCreateSheet> {
  final _formKey = GlobalKey<FormState>();
  final _lines = <_Line>[_Line()];
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  String? _partyId;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _discount.dispose();
    _paid.dispose();
    super.dispose();
  }

  bool get _isSale => widget.kind == InvoiceKind.sale;

  int? _money(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseMoney(c.text);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_partyId == null) {
      setState(() => _error = 'اختر العميل/المورد أولًا');
      return;
    }
    final drafts = <InvoiceLineDraft>[];
    for (final line in _lines) {
      final qty = v.parseQuantityMilli(line.qty.text);
      final price = _money(line.price);
      if (qty == null || qty <= 0 || price == null || price < 0) {
        setState(() => _error = 'تحقق من كميات وأسعار البنود');
        return;
      }
      drafts.add(
        InvoiceLineDraft(
          name: line.name.text.trim(),
          productId: line.productId,
          unit: line.unit,
          quantityMilli: qty,
          unitPriceMinor: price,
        ),
      );
    }
    final discount = _money(_discount) ?? 0;
    final paid = _money(_paid) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // اسم الطرف يُنسخ وقت الإصدار
      String partyName = '';
      if (_isSale) {
        final rows = await widget.customers.watchActive().first;
        partyName = rows.firstWhere((c) => c.id == _partyId).name;
      } else {
        final rows = await widget.suppliers.watchActive().first;
        partyName = rows.firstWhere((s) => s.id == _partyId).name;
      }
      await widget.invoices.create(
        InvoiceDraft(
          kind: widget.kind,
          partyId: _partyId!,
          partyName: partyName,
          lines: drafts,
          discountMinor: discount,
          paidMinor: paid,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر حفظ الفاتورة: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final partyStream = _isSale
        ? widget.customers.watchActive().map(
            (rows) => rows.map((c) => (c.id, c.name)).toList(),
          )
        : widget.suppliers.watchActive().map(
            (rows) => rows.map((s) => (s.id, s.name)).toList(),
          );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isSale ? 'فاتورة مبيعات جديدة' : 'فاتورة مشتريات جديدة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              StreamBuilder<List<(String, String)>>(
                stream: partyStream,
                builder: (context, snapshot) {
                  final parties = snapshot.data ?? const [];
                  return DropdownButtonFormField<String>(
                    initialValue: _partyId,
                    decoration: InputDecoration(
                      labelText: _isSale ? 'العميل *' : 'المورد *',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final p in parties)
                        DropdownMenuItem(value: p.$1, child: Text(p.$2)),
                    ],
                    onChanged: (val) => setState(() => _partyId = val),
                    validator: (_) => _partyId == null ? 'اختر الطرف' : null,
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'البنود',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _lines.length; i++) _lineEditor(i),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() => _lines.add(_Line())),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة بند'),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _discount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'الخصم',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _paid,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'دفعة أولى',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'الإجمالي التقديري: ${_previewTotal()}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('حفظ الفاتورة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _previewTotal() {
    var subtotal = 0;
    for (final line in _lines) {
      final qty = v.parseQuantityMilli(line.qty.text) ?? 0;
      final price = _money(line.price) ?? 0;
      subtotal += lineTotalMinorCalc(qty, price);
    }
    final discount = _money(_discount) ?? 0;
    return formatMoney(subtotal - discount);
  }

  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.name,
                    decoration: const InputDecoration(
                      labelText: 'اسم البند *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (x) => v.requiredText(x),
                  ),
                ),
                if (_lines.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'حذف البند',
                    onPressed: () => setState(() {
                      line.dispose();
                      _lines.removeAt(index);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            StreamBuilder<List<Product>>(
              stream: widget.products.watchActive(),
              builder: (context, snapshot) {
                final products = snapshot.data ?? const [];
                return DropdownButtonFormField<String?>(
                  initialValue: line.productId,
                  decoration: const InputDecoration(
                    labelText: 'صنف من الدليل (اختياري — يحدّث المخزون)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بند حر (بدون مخزون)'),
                    ),
                    for (final p in products)
                      DropdownMenuItem<String?>(
                        value: p.id,
                        child: Text(
                          '${p.name} · مخزون ${v.formatQuantity(p.stockMilli)}',
                        ),
                      ),
                  ],
                  onChanged: (val) {
                    setState(() => line.productId = val);
                    if (val != null) {
                      final p = products.firstWhere((x) => x.id == val);
                      line.name.text = p.name;
                      line.unit = p.unit;
                      final price = _isSale
                          ? p.salePriceMinor
                          : p.costPriceMinor;
                      if (line.price.text.trim().isEmpty && price != 0) {
                        line.price.text = formatMoney(price);
                      }
                    }
                  },
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (x) {
                      final qv = v.parseQuantityMilli(x ?? '');
                      return (qv == null || qv <= 0) ? 'كمية غير صالحة' : null;
                    },
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: line.price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'سعر الوحدة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
