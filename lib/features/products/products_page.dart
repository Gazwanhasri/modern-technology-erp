import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/products_repository.dart';
import '../../shared/entity_list.dart';

const _units = ['حبة', 'كرتون', 'متر', 'كيلو', 'لتر', 'مجموعة', 'خدمة'];

/// صفحة الأصناف: قائمة قابلة للبحث مع إضافة وتحرير وأرشفة واستعادة.
class ProductsPage extends StatelessWidget {
  const ProductsPage({super.key, required this.repository});

  final ProductsRepository repository;

  Future<void> _showForm(BuildContext context, {Product? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProductFormSheet(
        title: existing == null ? 'صنف جديد' : 'تحرير صنف',
        initialName: existing?.name,
        initialSku: existing?.sku,
        initialUnit: existing?.unit ?? 'حبة',
        initialSaleMinor: existing?.salePriceMinor ?? 0,
        initialCostMinor: existing?.costPriceMinor ?? 0,
        initialStockMilli: existing?.stockMilli ?? 0,
        initialNotes: existing?.notes,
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
    Product product,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${product.name}؟'),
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
      await repository.archive(product.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'الأصناف',
      icon: Icons.category_outlined,
      emptyMessage: 'أضف أصنافك وأسعارها لبدء إصدار الفواتير.',
      onAdd: () => _showForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<Product>(
        stream: repository.watchActive(),
        query: query,
        emptyTitle: 'لا توجد أصناف بعد',
        emptyMessage: 'أضف أصنافك وأسعارها لبدء إصدار الفواتير.',
        itemIcon: Icons.category_outlined,
        itemTitle: (p) => p.name,
        itemSubtitle: (p) {
          final parts = <String>[];
          if (p.sku != null) parts.add(p.sku!);
          parts.add('البيع ${formatMoney(p.salePriceMinor)}');
          parts.add('المخزون ${v.formatQuantity(p.stockMilli)} ${p.unit}');
          return parts.join(' · ');
        },
        onTap: (p) => _showForm(context, existing: p),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (p) => _confirmArchive(context, p),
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
                'الأصناف المؤرشفة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<Product>(
                stream: repository.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد أصناف مؤرشفة.',
                itemTitle: (p) => p.name,
                itemSubtitle: (p) => p.sku,
                onTap: (p) async {
                  await repository.restore(p.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (p) => repository.restore(p.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// نموذج صنف: الاسم والرمز والوحدة والسعران والمخزون الافتتاحي.
class ProductFormSheet extends StatefulWidget {
  const ProductFormSheet({
    super.key,
    required this.title,
    required this.onSave,
    this.initialName,
    this.initialSku,
    this.initialUnit = 'حبة',
    this.initialSaleMinor = 0,
    this.initialCostMinor = 0,
    this.initialStockMilli = 0,
    this.initialNotes,
  });

  final String title;
  final Future<void> Function(ProductDraft draft) onSave;
  final String? initialName;
  final String? initialSku;
  final String initialUnit;
  final int initialSaleMinor;
  final int initialCostMinor;
  final int initialStockMilli;
  final String? initialNotes;

  @override
  State<ProductFormSheet> createState() => _ProductFormSheetState();
}

class _ProductFormSheetState extends State<ProductFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);
  late final _sku = TextEditingController(text: widget.initialSku);
  late final _sale = TextEditingController(
    text: widget.initialSaleMinor == 0
        ? ''
        : formatMoney(widget.initialSaleMinor),
  );
  late final _cost = TextEditingController(
    text: widget.initialCostMinor == 0
        ? ''
        : formatMoney(widget.initialCostMinor),
  );
  late final _stock = TextEditingController(
    text: widget.initialStockMilli == 0
        ? ''
        : v.formatQuantity(widget.initialStockMilli),
  );
  late final _notes = TextEditingController(text: widget.initialNotes);
  late String _unit = _units.contains(widget.initialUnit)
      ? widget.initialUnit
      : 'حبة';
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _sku.dispose();
    _sale.dispose();
    _cost.dispose();
    _stock.dispose();
    _notes.dispose();
    super.dispose();
  }

  int? _moneyOrNull(String text) =>
      text.trim().isEmpty ? 0 : parseMoney(text);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final sale = _moneyOrNull(_sale.text);
    final cost = _moneyOrNull(_cost.text);
    final stock = _stock.text.trim().isEmpty
        ? 0
        : v.parseQuantityMilli(_stock.text);
    if (sale == null || cost == null || stock == null || stock < 0) {
      setState(() {});
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(
        ProductDraft(
          name: _name.text,
          sku: _sku.text,
          unit: _unit,
          salePriceMinor: sale,
          costPriceMinor: cost,
          stockMilli: stock,
          notes: _notes.text,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر الحفظ: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final moneyInvalid =
        (_sale.text.trim().isNotEmpty && parseMoney(_sale.text) == null) ||
        (_cost.text.trim().isNotEmpty && parseMoney(_cost.text) == null);
    final stockInvalid =
        _stock.text.trim().isNotEmpty &&
        (v.parseQuantityMilli(_stock.text) == null ||
            v.parseQuantityMilli(_stock.text)! < 0);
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
                widget.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              FormTextField(
                controller: _name,
                label: 'اسم الصنف *',
                validator: (x) => v.requiredText(x),
              ),
              FormTextField(controller: _sku, label: 'الرمز (SKU)'),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: _unit,
                  decoration: const InputDecoration(
                    labelText: 'الوحدة',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final u in _units)
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _unit = val);
                  },
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FormTextField(
                      controller: _sale,
                      label: 'سعر البيع',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      hint: '0.00',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FormTextField(
                      controller: _cost,
                      label: 'التكلفة',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      hint: '0.00',
                    ),
                  ),
                ],
              ),
              FormTextField(
                controller: _stock,
                label: 'المخزون الافتتاحي',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                hint: '0',
                suffixText: _unit,
              ),
              if (moneyInvalid || stockInvalid)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'قيمة رقمية غير صالحة',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              FormTextField(controller: _notes, label: 'ملاحظات', maxLines: 3),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
