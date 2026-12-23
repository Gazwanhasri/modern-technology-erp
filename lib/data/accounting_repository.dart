import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';
import 'invoice_tables.dart';

/// أكواد الحسابات النظامية المستخدمة في القيود التلقائية.
class AccountCodes {
  AccountCodes._();

  static const cash = '1001';
  static const receivables = '1101';
  static const inventory = '1201';
  static const payables = '2101';
  static const taxPayable = '2201';
  static const revenue = '4001';
  static const cogs = '5001';
  static const expenses = '5101';
  static const openingEquity = '3001';

  static const defaults = <(String, String, String)>[
    (cash, 'الصندوق', 'asset'),
    (receivables, 'ذمم العملاء', 'asset'),
    (inventory, 'المخزون', 'asset'),
    (payables, 'ذمم الموردين', 'liability'),
    (taxPayable, 'ضريبة مستحقة الدفع', 'liability'),
    (revenue, 'إيرادات المبيعات', 'revenue'),
    (cogs, 'تكلفة البضاعة المباعة', 'expense'),
    (expenses, 'مصروفات تشغيلية', 'expense'),
    (openingEquity, 'رأس المال والأرصدة الافتتاحية', 'equity'),
  ];
}

/// بند قيد واحد كما يُمرَّر للإنشاء.
class JournalLineDraft {
  const JournalLineDraft({
    required this.accountCode,
    this.debitMinor = 0,
    this.creditMinor = 0,
    this.memo,
  });

  final String accountCode;
  final int debitMinor;
  final int creditMinor;
  final String? memo;
}

/// حركة نقدية يدوية.
class CashDraft {
  const CashDraft({
    required this.direction,
    required this.amountMinor,
    this.category = 'عام',
    this.description,
    this.partyId,
    this.partyName,
    this.invoiceId,
    this.occurredAt,
  });

  /// in | out
  final String direction;
  final int amountMinor;
  final String category;
  final String? description;
  final String? partyId;
  final String? partyName;
  final String? invoiceId;
  final DateTime? occurredAt;
}

/// سطر كشف حساب لطرف واحد. الرصيد التراكمي مدين موجب للعميل،
/// وللمورد موجب لصالحه (مستحق له).
class StatementLine {
  const StatementLine({
    required this.at,
    required this.title,
    required this.debitMinor,
    required this.creditMinor,
    required this.balanceMinor,
    this.invoiceId,
  });

  final DateTime at;
  final String title;
  final int debitMinor;
  final int creditMinor;
  final int balanceMinor;
  final String? invoiceId;
}

/// كشف حساب طرف كامل.
class PartyStatement {
  const PartyStatement({
    required this.partyId,
    required this.partyName,
    required this.openingBalanceMinor,
    required this.lines,
    required this.closingBalanceMinor,
  });

  final String partyId;
  final String partyName;
  final int openingBalanceMinor;
  final List<StatementLine> lines;
  final int closingBalanceMinor;
}

/// ملخص الصندوق الحالي.
class CashSummary {
  const CashSummary({
    required this.balanceMinor,
    required this.totalInMinor,
    required this.totalOutMinor,
    required this.count,
  });

  final int balanceMinor;
  final int totalInMinor;
  final int totalOutMinor;
  final int count;
}

/// مستودع المحاسبة: قيود مزدوجة متوازنة، صندوق، كشوف حساب.
///
/// كل عملية مالية تتم داخل معاملة واحدة مع مستودع الفواتير، ولا
/// يُحذف أي قيد أبدًا — الإلغاء يسجّل قيدًا عكسيًا.
class AccountingRepository {
  AccountingRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  // ---------- شجرة الحسابات ----------

  /// إنشاء الحسابات النظامية عند أول فتح (آمنة للتكرار).
  Future<void> ensureSystemAccounts() async {
    final existing = await _db.select(_db.accounts).get();
    final codes = existing.map((a) => a.code).toSet();
    final now = DateTime.now();
    for (final (code, name, type) in AccountCodes.defaults) {
      if (codes.contains(code)) continue;
      await _db
          .into(_db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: _uuid.v4(),
              code: code,
              name: name,
              type: type,
              isSystem: const Value(true),
              createdAt: now,
            ),
          );
    }
  }

  Stream<List<Account>> watchAccounts() => (_db.select(
    _db.accounts,
  )..orderBy([(t) => OrderingTerm.asc(t.code)])).watch();

  Future<Account> _accountByCode(String code) async {
    final row = await (_db.select(
      _db.accounts,
    )..where((t) => t.code.equals(code))).getSingleOrNull();
    if (row == null) {
      throw StateError('الحساب النظامي غير موجود: $code');
    }
    return row;
  }

  // ---------- القيود ----------

  /// إنشاء قيد متوازن. يرمي استثناء عند أي اختلال مدين/دائن.
  Future<JournalEntry> createEntry({
    required String kind,
    required String reference,
    String? description,
    String? partyId,
    String? partyKind,
    String? invoiceId,
    String? reversalOfId,
    DateTime? occurredAt,
    required List<JournalLineDraft> lines,
  }) async {
    final clean = lines
        .where((l) => l.debitMinor > 0 || l.creditMinor > 0)
        .toList();
    if (clean.isEmpty) {
      throw ArgumentError('القيد يحتاج بنودًا بمبالغ موجبة');
    }
    final debits = clean.fold<int>(0, (s, l) => s + l.debitMinor);
    final credits = clean.fold<int>(0, (s, l) => s + l.creditMinor);
    if (debits != credits) {
      throw ArgumentError('قيد غير متوازن: مدين $debits ≠ دائن $credits');
    }
    final now = DateTime.now();
    final entryId = _uuid.v4();
    // ذرّية: القيد وبنوده تُحفظ معًا أو لا تُحفظ (آمنة حتى عند الاستدعاء
    // داخل معاملة خارجية — Drift يشارك نفس المعاملة).
    await _db.transaction(() async {
      await _db
          .into(_db.journalEntries)
          .insert(
            JournalEntriesCompanion.insert(
              id: entryId,
              kind: kind,
              reference: reference,
              description: Value(description),
              partyId: Value(partyId),
              partyKind: Value(partyKind),
              invoiceId: Value(invoiceId),
              reversalOfId: Value(reversalOfId),
              occurredAt: occurredAt ?? now,
              createdAt: now,
            ),
          );
      for (final line in clean) {
        final account = await _accountByCode(line.accountCode);
        await _db
            .into(_db.journalLines)
            .insert(
              JournalLinesCompanion.insert(
                id: _uuid.v4(),
                entryId: entryId,
                accountId: account.id,
                debitMinor: Value(line.debitMinor),
                creditMinor: Value(line.creditMinor),
                memo: Value(line.memo),
              ),
            );
      }
    });
    return (_db.select(
      _db.journalEntries,
    )..where((t) => t.id.equals(entryId))).getSingle();
  }

  /// قيد عكسي كامل لقيد قائم (عند إلغاء فاتورة مدفوعة مثلًا).
  Future<JournalEntry?> reverseEntry(String entryId) async {
    final original = await (_db.select(
      _db.journalEntries,
    )..where((t) => t.id.equals(entryId))).getSingleOrNull();
    if (original == null) return null;
    final already = await (_db.select(
      _db.journalEntries,
    )..where((t) => t.reversalOfId.equals(entryId))).getSingleOrNull();
    if (already != null) return already;
    final lines = await (_db.select(
      _db.journalLines,
    )..where((t) => t.entryId.equals(entryId))).get();
    if (lines.isEmpty) return null;
    final accountById = {
      for (final a in await _db.select(_db.accounts).get()) a.id: a,
    };
    final reversed = <JournalLineDraft>[
      for (final l in lines)
        JournalLineDraft(
          accountCode: accountById[l.accountId]!.code,
          debitMinor: l.creditMinor,
          creditMinor: l.debitMinor,
          memo: 'قيد عكسي',
        ),
    ];
    return createEntry(
      kind: 'reversal',
      reference: '${original.reference} — عكسي',
      description: 'عكس القيد ${original.reference}',
      partyId: original.partyId,
      partyKind: original.partyKind,
      invoiceId: original.invoiceId,
      reversalOfId: entryId,
      lines: reversed,
    );
  }

  Stream<List<JournalEntry>> watchEntries() => (_db.select(
    _db.journalEntries,
  )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).watch();

  Future<List<JournalLine>> linesOf(String entryId) => (_db.select(
    _db.journalLines,
  )..where((t) => t.entryId.equals(entryId))).get();

  /// رصيد حساب واحد (مدين − دائن).
  Future<int> accountBalance(String code) async {
    final account = await _accountByCode(code);
    final rows = await (_db.select(
      _db.journalLines,
    )..where((t) => t.accountId.equals(account.id))).get();
    return rows.fold<int>(0, (s, l) => s + l.debitMinor - l.creditMinor);
  }

  /// ميزان مراجعة مبسّط: رصيد كل حساب.
  Future<List<({Account account, int balanceMinor})>> trialBalance() async {
    final accounts = await (_db.select(
      _db.accounts,
    )..orderBy([(t) => OrderingTerm.asc(t.code)])).get();
    final lines = await _db.select(_db.journalLines).get();
    final byAccount = <String, int>{};
    for (final l in lines) {
      byAccount[l.accountId] =
          (byAccount[l.accountId] ?? 0) + l.debitMinor - l.creditMinor;
    }
    return [
      for (final a in accounts)
        (account: a, balanceMinor: byAccount[a.id] ?? 0),
    ];
  }

  // ---------- الصندوق ----------

  Stream<List<CashMovement>> watchCash() => (_db.select(
    _db.cashMovements,
  )..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])).watch();

  Future<CashSummary> cashSummary() async {
    final rows = await _db.select(_db.cashMovements).get();
    var totalIn = 0;
    var totalOut = 0;
    for (final r in rows) {
      if (r.direction == 'in') {
        totalIn += r.amountMinor;
      } else {
        totalOut += r.amountMinor;
      }
    }
    return CashSummary(
      balanceMinor: totalIn - totalOut,
      totalInMinor: totalIn,
      totalOutMinor: totalOut,
      count: rows.length,
    );
  }

  /// تسجيل حركة صندوق يدوية مع قيدها المحاسبي داخل معاملة واحدة.
  /// وارد: مدين صندوق / دائن إيرادات. صادر: مدين مصروفات / دائن صندوق.
  Future<CashMovement> recordCash(CashDraft draft) async {
    if (draft.amountMinor <= 0) {
      throw ArgumentError('مبلغ الصندوق يجب أن يكون موجبًا');
    }
    final now = DateTime.now();
    final at = draft.occurredAt ?? now;
    late final String cashId;
    await _db.transaction(() async {
      final entry = draft.direction == 'in'
          ? await createEntry(
              kind: 'cash_in',
              reference: 'صندوق وارد',
              description: draft.description,
              partyId: draft.partyId,
              occurredAt: at,
              lines: [
                JournalLineDraft(
                  accountCode: AccountCodes.cash,
                  debitMinor: draft.amountMinor,
                ),
                JournalLineDraft(
                  accountCode: AccountCodes.revenue,
                  creditMinor: draft.amountMinor,
                ),
              ],
            )
          : await createEntry(
              kind: 'cash_out',
              reference: 'صندوق صادر',
              description: draft.description,
              partyId: draft.partyId,
              occurredAt: at,
              lines: [
                JournalLineDraft(
                  accountCode: AccountCodes.expenses,
                  debitMinor: draft.amountMinor,
                ),
                JournalLineDraft(
                  accountCode: AccountCodes.cash,
                  creditMinor: draft.amountMinor,
                ),
              ],
            );
      cashId = _uuid.v4();
      await _db
          .into(_db.cashMovements)
          .insert(
            CashMovementsCompanion.insert(
              id: cashId,
              direction: draft.direction,
              amountMinor: draft.amountMinor,
              category: Value(draft.category),
              description: Value(draft.description),
              partyId: Value(draft.partyId),
              partyName: Value(draft.partyName),
              invoiceId: Value(draft.invoiceId),
              journalEntryId: Value(entry.id),
              occurredAt: at,
              createdAt: now,
            ),
          );
    });
    return (_db.select(
      _db.cashMovements,
    )..where((t) => t.id.equals(cashId))).getSingle();
  }

  /// حركة صندوق مرتبطة بفاتورة (القيد يكتبه مستودع الفواتير بنفس المعاملة).
  Future<void> insertCashMovement({
    required String direction,
    required int amountMinor,
    String category = 'عام',
    String? description,
    String? partyId,
    String? partyName,
    String? invoiceId,
    String? journalEntryId,
    DateTime? occurredAt,
  }) async {
    final now = DateTime.now();
    await _db
        .into(_db.cashMovements)
        .insert(
          CashMovementsCompanion.insert(
            id: _uuid.v4(),
            direction: direction,
            amountMinor: amountMinor,
            category: Value(category),
            description: Value(description),
            partyId: Value(partyId),
            partyName: Value(partyName),
            invoiceId: Value(invoiceId),
            journalEntryId: Value(journalEntryId),
            occurredAt: occurredAt ?? now,
            createdAt: now,
          ),
        );
  }

  /// قيد رصيد افتتاحي لطرف: للعميل مدين ذمم / دائن رأس مال،
  /// وللمورد دائن ذمم / مدين رأس مال. السالب يُعكس الاتجاه.
  Future<JournalEntry?> postOpeningBalance({
    required String partyId,
    required String partyName,
    required String partyKind,
    required int balanceMinor,
  }) async {
    if (balanceMinor == 0) return null;
    final isSale = partyKind == 'sale';
    final amount = balanceMinor.abs();
    final positive = balanceMinor > 0;
    final partyCode = isSale ? AccountCodes.receivables : AccountCodes.payables;
    // موجب: عميل → مدين ذمم/دائن رأس مال؛ مورد → دائن ذمم/مدين رأس مال.
    final partyDebit = isSale == positive;
    return createEntry(
      kind: 'opening_balance',
      reference: 'رصيد افتتاحي — $partyName',
      description: 'رصيد افتتاحي',
      partyId: partyId,
      partyKind: partyKind,
      lines: [
        JournalLineDraft(
          accountCode: partyCode,
          debitMinor: partyDebit ? amount : 0,
          creditMinor: partyDebit ? 0 : amount,
        ),
        JournalLineDraft(
          accountCode: AccountCodes.openingEquity,
          debitMinor: partyDebit ? 0 : amount,
          creditMinor: partyDebit ? amount : 0,
        ),
      ],
    );
  }

  /// مزامنة الرصيد الافتتاحي عند التعديل: قيد بالفرق فقط.
  Future<void> syncOpeningBalance({
    required String partyId,
    required String partyName,
    required String partyKind,
    required int oldBalanceMinor,
    required int newBalanceMinor,
  }) async {
    final delta = newBalanceMinor - oldBalanceMinor;
    if (delta == 0) return;
    await postOpeningBalance(
      partyId: partyId,
      partyName: partyName,
      partyKind: partyKind,
      balanceMinor: delta,
    );
  }

  // ---------- قيود الفواتير التلقائية ----------

  /// قيد فاتورة معتمدة (بيع أو شراء) شاملًا دفعتها الأولى إن وجدت.
  Future<JournalEntry> postInvoice({
    required Invoice invoice,
    required int netMinor,
    required int taxMinor,
    DateTime? occurredAt,
  }) async {
    final isSale = invoice.kind == InvoiceKind.sale.name;
    final lines = <JournalLineDraft>[];
    if (isSale) {
      if (invoice.paidMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.cash,
            debitMinor: invoice.paidMinor,
            memo: 'دفعة ${invoice.number}',
          ),
        );
      }
      final remaining = invoice.totalMinor - invoice.paidMinor;
      if (remaining > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.receivables,
            debitMinor: remaining,
            memo: invoice.number,
          ),
        );
      }
      if (netMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.revenue,
            creditMinor: netMinor,
            memo: invoice.number,
          ),
        );
      }
      if (taxMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.taxPayable,
            creditMinor: taxMinor,
            memo: invoice.number,
          ),
        );
      }
    } else {
      if (netMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.inventory,
            debitMinor: netMinor,
            memo: invoice.number,
          ),
        );
      }
      if (taxMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.taxPayable,
            debitMinor: taxMinor,
            memo: invoice.number,
          ),
        );
      }
      if (invoice.paidMinor > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.cash,
            creditMinor: invoice.paidMinor,
            memo: 'دفعة ${invoice.number}',
          ),
        );
      }
      final remaining = invoice.totalMinor - invoice.paidMinor;
      if (remaining > 0) {
        lines.add(
          JournalLineDraft(
            accountCode: AccountCodes.payables,
            creditMinor: remaining,
            memo: invoice.number,
          ),
        );
      }
    }
    if (lines.isEmpty) {
      throw ArgumentError('فاتورة بلا مبالغ لا تولّد قيدًا');
    }
    return createEntry(
      kind: isSale ? 'sale_invoice' : 'purchase_invoice',
      reference: invoice.number,
      description: isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',
      partyId: invoice.partyId,
      partyKind: invoice.kind,
      invoiceId: invoice.id,
      occurredAt: occurredAt ?? invoice.issuedAt,
      lines: lines,
    );
  }

  /// قيد دفعة لاحقة على فاتورة.
  Future<JournalEntry> postPayment({
    required Invoice invoice,
    required int amountMinor,
    DateTime? occurredAt,
  }) async {
    final isSale = invoice.kind == InvoiceKind.sale.name;
    final lines = isSale
        ? [
            JournalLineDraft(
              accountCode: AccountCodes.cash,
              debitMinor: amountMinor,
              memo: 'دفعة ${invoice.number}',
            ),
            JournalLineDraft(
              accountCode: AccountCodes.receivables,
              creditMinor: amountMinor,
              memo: invoice.number,
            ),
          ]
        : [
            JournalLineDraft(
              accountCode: AccountCodes.payables,
              debitMinor: amountMinor,
              memo: invoice.number,
            ),
            JournalLineDraft(
              accountCode: AccountCodes.cash,
              creditMinor: amountMinor,
              memo: 'دفعة ${invoice.number}',
            ),
          ];
    return createEntry(
      kind: isSale ? 'payment_in' : 'payment_out',
      reference: 'دفعة ${invoice.number}',
      description: isSale ? 'قبض من عميل' : 'دفع لمورد',
      partyId: invoice.partyId,
      partyKind: invoice.kind,
      invoiceId: invoice.id,
      occurredAt: occurredAt ?? DateTime.now(),
      lines: lines,
    );
  }

  /// كل قيود فاتورة بعينها (الأصلي والدفعات والعكسي).
  Future<List<JournalEntry>> entriesForInvoice(String invoiceId) => (_db.select(
    _db.journalEntries,
  )..where((t) => t.invoiceId.equals(invoiceId))).get();

  // ---------- كشوف الحساب ----------

  /// كشف حساب طرف من القيود المحاسبية مع الرصيد الافتتاحي.
  ///
  /// للعميل: مدين عملاء يرفع الرصيد المستحق عليه، ودائن عملاء يخفضه.
  /// للمورد: دائن موردون يرفع المستحق له، ومدين موردون يخفضه.
  Future<PartyStatement> statementFor({
    required String partyId,
    required String partyName,
    required String partyKind,
    required int openingBalanceMinor,
  }) async {
    final isSale = partyKind == 'sale';
    final entries =
        await (_db.select(_db.journalEntries)
              ..where(
                (t) =>
                    t.partyId.equals(partyId) &
                    t.partyKind.equals(partyKind) &
                    t.kind.equals('opening_balance').not(),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
            .get();
    final partyAccount = await _accountByCode(
      isSale ? AccountCodes.receivables : AccountCodes.payables,
    );
    final lines = <StatementLine>[];
    var balance = openingBalanceMinor;
    for (final e in entries) {
      final jl = await linesOf(e.id);
      var effect = 0;
      for (final l in jl.where((l) => l.accountId == partyAccount.id)) {
        effect += isSale
            ? (l.debitMinor - l.creditMinor)
            : (l.creditMinor - l.debitMinor);
      }
      if (effect == 0) continue;
      balance += effect;
      lines.add(
        StatementLine(
          at: e.occurredAt,
          title: e.description != null
              ? '${e.reference} · ${e.description}'
              : e.reference,
          debitMinor: effect > 0 ? effect : 0,
          creditMinor: effect < 0 ? -effect : 0,
          balanceMinor: balance,
          invoiceId: e.invoiceId,
        ),
      );
    }
    return PartyStatement(
      partyId: partyId,
      partyName: partyName,
      openingBalanceMinor: openingBalanceMinor,
      lines: lines,
      closingBalanceMinor: balance,
    );
  }

  /// أرصدة العملاء والموردين المستحقة من الفواتير غير الملغاة
  /// مضافًا إليها الرصيد الافتتاحي لكل طرف.
  Future<
    List<({String partyId, String partyName, String kind, int balanceMinor})>
  >
  partyBalances() async {
    final invoices = await _db.select(_db.invoices).get();
    final customers = await _db.select(_db.customers).get();
    final suppliers = await _db.select(_db.suppliers).get();
    final balances = <String, int>{};
    final names = <String, String>{};
    final kinds = <String, String>{};
    for (final c in customers) {
      balances[c.id] = (balances[c.id] ?? 0) + c.openingBalanceMinor;
      names[c.id] = c.name;
      kinds[c.id] = 'sale';
    }
    for (final s in suppliers) {
      balances[s.id] = (balances[s.id] ?? 0) + s.openingBalanceMinor;
      names[s.id] = s.name;
      kinds[s.id] = 'purchase';
    }
    for (final inv in invoices) {
      if (inv.cancelledAt != null) continue;
      balances[inv.partyId] =
          (balances[inv.partyId] ?? 0) + (inv.totalMinor - inv.paidMinor);
      names.putIfAbsent(inv.partyId, () => inv.partyName);
      kinds.putIfAbsent(inv.partyId, () => inv.kind);
    }
    final result =
        <({String partyId, String partyName, String kind, int balanceMinor})>[];
    for (final entry in balances.entries) {
      if (entry.value == 0) continue;
      result.add((
        partyId: entry.key,
        partyName: names[entry.key] ?? entry.key,
        kind: kinds[entry.key] ?? 'sale',
        balanceMinor: entry.value,
      ));
    }
    result.sort((a, b) => b.balanceMinor.compareTo(a.balanceMinor));
    return result;
  }
}
