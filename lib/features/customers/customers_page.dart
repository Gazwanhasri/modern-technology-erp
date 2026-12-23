import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/parties_repository.dart';
import '../../shared/entity_list.dart';

/// صفحة العملاء: قائمة قابلة للبحث مع إضافة وتحرير وأرشفة واستعادة.
class CustomersPage extends StatelessWidget {
  const CustomersPage({super.key, required this.repository});

  final CustomersRepository repository;

  Future<void> _showForm(BuildContext context, {Customer? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PartyFormSheet(
        title: existing == null ? 'عميل جديد' : 'تحرير عميل',
        initialName: existing?.name,
        initialPhone: existing?.phone,
        initialEmail: existing?.email,
        initialAddress: existing?.address,
        initialNotes: existing?.notes,
        initialBalanceMinor: existing?.openingBalanceMinor ?? 0,
        balanceLabel: 'الرصيد الافتتاحي (مستحق عليه)',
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
    Customer customer,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${customer.name}؟'),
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
      await repository.archive(customer.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'العملاء',
      icon: Icons.people_alt_outlined,
      emptyMessage: 'أضف أول عميل لبدء تسجيل العمليات معه.',
      onAdd: () => _showForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<Customer>(
        stream: repository.watchActive(),
        query: query,
        emptyTitle: 'لا يوجد عملاء بعد',
        emptyMessage: 'أضف أول عميل لبدء تسجيل العمليات معه.',
        itemIcon: Icons.person_outline,
        itemTitle: (c) => c.name,
        itemSubtitle: (c) {
          final parts = <String>[];
          if (c.phone != null) parts.add(c.phone!);
          if (c.openingBalanceMinor != 0) {
            parts.add('رصيد افتتاحي: ${formatMoney(c.openingBalanceMinor)}');
          }
          return parts.isEmpty ? null : parts.join(' · ');
        },
        onTap: (c) => _showForm(context, existing: c),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (c) => _confirmArchive(context, c),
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
                'العملاء المؤرشفون',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<Customer>(
                stream: repository.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد عملاء مؤرشفون.',
                itemTitle: (c) => c.name,
                itemSubtitle: (c) => c.phone,
                onTap: (c) async {
                  await repository.restore(c.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (c) => repository.restore(c.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// نموذج عميل/مورد مشترك: الاسم والتواصل والعنوان والرصيد الافتتاحي.
class PartyFormSheet extends StatefulWidget {
  const PartyFormSheet({
    super.key,
    required this.title,
    required this.onSave,
    this.balanceLabel = 'الرصيد الافتتاحي',
    this.initialName,
    this.initialPhone,
    this.initialEmail,
    this.initialAddress,
    this.initialNotes,
    this.initialBalanceMinor = 0,
  });

  final String title;
  final Future<void> Function(PartyDraft draft) onSave;
  final String balanceLabel;
  final String? initialName;
  final String? initialPhone;
  final String? initialEmail;
  final String? initialAddress;
  final String? initialNotes;
  final int initialBalanceMinor;

  @override
  State<PartyFormSheet> createState() => _PartyFormSheetState();
}

class _PartyFormSheetState extends State<PartyFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);
  late final _phone = TextEditingController(text: widget.initialPhone);
  late final _email = TextEditingController(text: widget.initialEmail);
  late final _address = TextEditingController(text: widget.initialAddress);
  late final _notes = TextEditingController(text: widget.initialNotes);
  late final _balance = TextEditingController(
    text: widget.initialBalanceMinor == 0
        ? ''
        : formatMoney(widget.initialBalanceMinor),
  );
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    _notes.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final balanceText = _balance.text.trim();
    final balance = balanceText.isEmpty ? 0 : parseMoney(balanceText);
    if (balance == null) {
      setState(() {});
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(
        PartyDraft(
          name: _name.text,
          phone: _phone.text,
          email: _email.text,
          address: _address.text,
          notes: _notes.text,
          openingBalanceMinor: balance,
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
    final balanceInvalid =
        _balance.text.trim().isNotEmpty &&
        parseMoney(_balance.text) == null;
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
                label: 'الاسم *',
                validator: (x) => v.requiredText(x),
              ),
              FormTextField(
                controller: _phone,
                label: 'الجوال',
                keyboardType: TextInputType.phone,
                validator: (x) => v.phoneNumber(x),
              ),
              FormTextField(
                controller: _email,
                label: 'البريد الإلكتروني',
                keyboardType: TextInputType.emailAddress,
                validator: (x) => v.emailAddress(x),
              ),
              FormTextField(
                controller: _address,
                label: 'العنوان',
                maxLines: 2,
              ),
              FormTextField(
                controller: _balance,
                label: widget.balanceLabel,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                hint: '0.00',
              ),
              if (balanceInvalid)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'مبلغ غير صالح',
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
