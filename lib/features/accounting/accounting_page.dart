import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/accounting_repository.dart';
import '../../data/app_database.dart';
import '../../data/parties_repository.dart';
import '../../shared/empty_state.dart';
import '../../shared/entity_list.dart';

/// صفحة الصندوق والحسابات (المرحلة 5): رصيد الصندوق، حركات نقدية،
/// ميزان مراجعة، أرصدة الأطراف، وكشوف حساب العميل/المورد.
class AccountingPage extends StatefulWidget {
  const AccountingPage({
    super.key,
    required this.accounting,
    required this.customers,
    required this.suppliers,
  });

  final AccountingRepository accounting;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;

  @override
  State<AccountingPage> createState() => _AccountingPageState();
}

class _AccountingPageState extends State<AccountingPage> {
  @override
  void initState() {
    super.initState();
    // الحسابات النظامية تُنشأ عند أول فتح للقسم.
    widget.accounting.ensureSystemAccounts();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                const Icon(Icons.account_balance_wallet_outlined, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'الصندوق والحسابات',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _showCashForm(context),
                  icon: const Icon(Icons.add),
                  label: const Text('حركة صندوق'),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) => TabBar(
              isScrollable: constraints.maxWidth < 600,
              tabs: const [
                Tab(icon: Icon(Icons.payments_outlined), text: 'الصندوق'),
                Tab(icon: Icon(Icons.balance_outlined), text: 'ميزان المراجعة'),
                Tab(
                  icon: Icon(Icons.people_alt_outlined),
                  text: 'أرصدة الأطراف',
                ),
                Tab(
                  icon: Icon(Icons.receipt_long_outlined),
                  text: 'كشوف الحساب',
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _CashTab(accounting: widget.accounting),
                _TrialBalanceTab(accounting: widget.accounting),
                _BalancesTab(
                  accounting: widget.accounting,
                  onPick: (partyId, partyKind) =>
                      _showStatement(context, partyId, partyKind),
                ),
                _StatementsTab(
                  customers: widget.customers,
                  suppliers: widget.suppliers,
                  onPick: (partyId, partyKind) =>
                      _showStatement(context, partyId, partyKind),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCashForm(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CashFormSheet(accounting: widget.accounting),
    );
  }

  Future<void> _showStatement(
    BuildContext context,
    String partyId,
    String partyKind,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StatementSheet(
        accounting: widget.accounting,
        customers: widget.customers,
        suppliers: widget.suppliers,
        partyId: partyId,
        partyKind: partyKind,
      ),
    );
  }
}

/// تبويب الصندوق: ملخص + قائمة الحركات النقدية.
class _CashTab extends StatelessWidget {
  const _CashTab({required this.accounting});
  final AccountingRepository accounting;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CashMovement>>(
      stream: accounting.watchCash(),
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <CashMovement>[];
        var totalIn = 0;
        var totalOut = 0;
        for (final r in rows) {
          if (r.direction == 'in') {
            totalIn += r.amountMinor;
          } else {
            totalOut += r.amountMinor;
          }
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _summaryItem(
                          context,
                          'رصيد الصندوق',
                          formatMoney(totalIn - totalOut),
                          bold: true,
                        ),
                      ),
                      Expanded(
                        child: _summaryItem(
                          context,
                          'إجمالي الوارد',
                          formatMoney(totalIn),
                          color: Colors.green,
                        ),
                      ),
                      Expanded(
                        child: _summaryItem(
                          context,
                          'إجمالي الصادر',
                          formatMoney(totalOut),
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: const Center(
                            child: EmptyState(
                              icon: Icons.account_balance_wallet_outlined,
                              title: 'لا حركات صندوق بعد',
                              message: 'تظهر هنا دفعات الفواتير والحركات اليدوية تلقائيًا.',
                            ),
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final isIn = r.direction == 'in';
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              isIn ? Icons.call_received : Icons.call_made,
                              color: isIn ? Colors.green : Colors.red,
                            ),
                            title: Text(
                              '${r.category}${r.description == null ? '' : ' · ${r.description}'}',
                            ),
                            subtitle: Text(
                              '${_fmtDate(r.occurredAt)}'
                              '${r.partyName == null ? '' : ' · ${r.partyName}'}',
                            ),
                            trailing: Text(
                              '${isIn ? '+' : '-'}${formatMoney(r.amountMinor)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isIn ? Colors.green : Colors.red,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _summaryItem(
    BuildContext context,
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

/// تبويب ميزان المراجعة: رصيد كل حساب والتحقق أن المجموع صفر.
class _TrialBalanceTab extends StatelessWidget {
  const _TrialBalanceTab({required this.accounting});
  final AccountingRepository accounting;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<({Account account, int balanceMinor})>>(
      future: accounting.trialBalance(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snapshot.data!;
        final total = rows.fold<int>(0, (s, t) => s + t.balanceMinor);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Card(
              child: ListTile(
                leading: Icon(
                  total == 0 ? Icons.check_circle : Icons.error_outline,
                  color: total == 0 ? Colors.green : Colors.red,
                ),
                title: const Text('توازن الميزان'),
                subtitle: Text(
                  total == 0
                      ? 'مجموع الأرصدة صفر — القيود متوازنة.'
                      : 'تنبيه: مجموع الأرصدة ${formatMoney(total)} وليس صفرًا.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  for (final row in rows)
                    ListTile(
                      title: Text(row.account.name),
                      subtitle: Text(
                        '${row.account.code} · ${row.account.type}',
                      ),
                      trailing: Text(
                        formatMoney(row.balanceMinor),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// تبويب أرصدة الأطراف المستحقة.
class _BalancesTab extends StatelessWidget {
  const _BalancesTab({required this.accounting, required this.onPick});
  final AccountingRepository accounting;
  final void Function(String partyId, String partyKind) onPick;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
      List<({String partyId, String partyName, String kind, int balanceMinor})>
    >(
      future: accounting.partyBalances(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snapshot.data!;
        if (rows.isEmpty) {
          return const Center(
            child: EmptyState(
              icon: Icons.people_alt_outlined,
              title: 'لا أرصدة مستحقة',
              message: 'كل الفواتير مسددة أو لا توجد فواتير بعد.',
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final r = rows[i];
            return Card(
              child: ListTile(
                leading: Icon(
                  r.kind == 'sale'
                      ? Icons.person_outline
                      : Icons.local_shipping_outlined,
                ),
                title: Text(r.partyName),
                subtitle: Text(r.kind == 'sale' ? 'عميل' : 'مورد'),
                trailing: Text(
                  formatMoney(r.balanceMinor),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => onPick(r.partyId, r.kind),
              ),
            );
          },
        );
      },
    );
  }
}

/// تبويب اختيار طرف لعرض كشف حسابه.
class _StatementsTab extends StatelessWidget {
  const _StatementsTab({
    required this.customers,
    required this.suppliers,
    required this.onPick,
  });
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final void Function(String partyId, String partyKind) onPick;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text('عملاء', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        StreamBuilder<List<Customer>>(
          stream: customers.watchActive(),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <Customer>[];
            if (rows.isEmpty) {
              return const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('لا عملاء بعد'),
              );
            }
            return Card(
              child: Column(
                children: [
                  for (final c in rows)
                    ListTile(
                      title: Text(c.name),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => onPick(c.id, 'sale'),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        Text('موردون', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        StreamBuilder<List<Supplier>>(
          stream: suppliers.watchActive(),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <Supplier>[];
            if (rows.isEmpty) {
              return const Text('لا موردون بعد');
            }
            return Card(
              child: Column(
                children: [
                  for (final s in rows)
                    ListTile(
                      title: Text(s.name),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => onPick(s.id, 'purchase'),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// نموذج حركة صندوق يدوية.
class _CashFormSheet extends StatefulWidget {
  const _CashFormSheet({required this.accounting});
  final AccountingRepository accounting;

  @override
  State<_CashFormSheet> createState() => _CashFormSheetState();
}

class _CashFormSheetState extends State<_CashFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _category = TextEditingController(text: 'عام');
  final _description = TextEditingController();
  String _direction = 'in';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _category.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final amount = parseMoney(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغًا موجبًا صالحًا');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.accounting.recordCash(
        CashDraft(
          direction: _direction,
          amountMinor: amount,
          category: _category.text.trim().isEmpty
              ? 'عام'
              : _category.text.trim(),
          description: _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر حفظ الحركة: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                'حركة صندوق جديدة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'in',
                    icon: Icon(Icons.call_received),
                    label: Text('وارد'),
                  ),
                  ButtonSegment(
                    value: 'out',
                    icon: Icon(Icons.call_made),
                    label: Text('صادر'),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: (s) => setState(() => _direction = s.first),
              ),
              const SizedBox(height: 16),
              FormTextField(
                controller: _amount,
                label: 'المبلغ *',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (x) {
                  final a = parseMoney(x ?? '');
                  return (a == null || a <= 0) ? 'مبلغ غير صالح' : null;
                },
              ),
              FormTextField(controller: _category, label: 'التصنيف'),
              FormTextField(
                controller: _description,
                label: 'الوصف',
                validator: (x) => v.optionalText(x),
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
                    : const Text('حفظ الحركة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ورقة كشف حساب طرف واحد مع الأرصدة التراكمية.
class _StatementSheet extends StatelessWidget {
  const _StatementSheet({
    required this.accounting,
    required this.customers,
    required this.suppliers,
    required this.partyId,
    required this.partyKind,
  });

  final AccountingRepository accounting;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final String partyId;
  final String partyKind;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PartyStatement>(
      future: _load(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(
            height: 240,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final stmt = snapshot.data!;
        final isSale = partyKind == 'sale';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'كشف حساب ${stmt.partyName}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(isSale ? 'عميل' : 'مورد'),
                const SizedBox(height: 16),
                _row(
                  context,
                  'الرصيد الافتتاحي',
                  formatMoney(stmt.openingBalanceMinor),
                ),
                if (stmt.lines.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('لا حركات على هذا الحساب بعد.'),
                  )
                else
                  for (final l in stmt.lines)
                    ListTile(
                      dense: true,
                      title: Text(l.title),
                      subtitle: Text(_fmtDate(l.at)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${l.debitMinor > 0 ? formatMoney(l.debitMinor) : ''}'
                            '${l.creditMinor > 0 ? formatMoney(l.creditMinor) : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'الرصيد ${formatMoney(l.balanceMinor)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                const Divider(),
                _row(
                  context,
                  'الرصيد الختامي',
                  formatMoney(stmt.closingBalanceMinor),
                  bold: true,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<PartyStatement> _load() async {
    if (partyKind == 'sale') {
      final rows = await customers.watchActive().first;
      final archived = await customers.watchArchived().first;
      final all = [...rows, ...archived];
      final party = all.firstWhere(
        (c) => c.id == partyId,
        orElse: () => rows.firstWhere((c) => c.id == partyId),
      );
      return accounting.statementFor(
        partyId: party.id,
        partyName: party.name,
        partyKind: 'sale',
        openingBalanceMinor: party.openingBalanceMinor,
      );
    }
    final rows = await suppliers.watchActive().first;
    final archived = await suppliers.watchArchived().first;
    final all = [...rows, ...archived];
    final party = all.firstWhere(
      (s) => s.id == partyId,
      orElse: () => rows.firstWhere((s) => s.id == partyId),
    );
    return accounting.statementFor(
      partyId: party.id,
      partyName: party.name,
      partyKind: 'purchase',
      openingBalanceMinor: party.openingBalanceMinor,
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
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
}

String _fmtDate(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
