import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'accounting_repository.dart';
import 'app_database.dart';

/// بيانات إدخال طرف (عميل أو مورد).
class PartyDraft {
  const PartyDraft({
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.notes,
    this.openingBalanceMinor = 0,
  });

  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? notes;

  /// الرصيد الافتتاحي بأصغر وحدة للعملة. موجب = لهم علينا؟ لا:
  /// للعميل موجب يعني مستحق عليه، وللمورد موجب يعني مستحق له.
  final int openingBalanceMinor;
}

String? _trimOrNull(String? v) {
  final s = v?.trim() ?? '';
  return s.isEmpty ? null : s;
}

/// مستودع العملاء: الواجهة لا تتعامل مع القاعدة مباشرة بل عبر هذا المستودع.
class CustomersRepository {
  CustomersRepository(this._db, {AccountingRepository? accounting})
    : _accounting = accounting ?? AccountingRepository(_db);

  final AppDatabase _db;
  final AccountingRepository _accounting;
  static const _uuid = Uuid();

  Stream<List<Customer>> watchActive() {
    final q = _db.select(_db.customers)
      ..where((t) => t.archivedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Stream<List<Customer>> watchArchived() {
    final q = _db.select(_db.customers)
      ..where((t) => t.archivedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Future<Customer> create(PartyDraft draft) async {
    final now = DateTime.now();
    final row = CustomersCompanion.insert(
      id: _uuid.v4(),
      name: draft.name.trim(),
      phone: Value(_trimOrNull(draft.phone)),
      email: Value(_trimOrNull(draft.email)),
      address: Value(_trimOrNull(draft.address)),
      notes: Value(_trimOrNull(draft.notes)),
      openingBalanceMinor: Value(draft.openingBalanceMinor),
      createdAt: now,
      updatedAt: now,
    );
    await _db.transaction(() async {
      await _accounting.ensureSystemAccounts();
      await _db.into(_db.customers).insert(row);
      await _accounting.postOpeningBalance(
        partyId: row.id.value,
        partyName: draft.name.trim(),
        partyKind: 'sale',
        balanceMinor: draft.openingBalanceMinor,
      );
    });
    return _byId(row.id.value);
  }

  Future<void> update(String id, PartyDraft draft) async {
    final old = await _byId(id);
    await _db.transaction(() async {
      await _accounting.ensureSystemAccounts();
      await (_db.update(_db.customers)..where((t) => t.id.equals(id))).write(
        CustomersCompanion(
          name: Value(draft.name.trim()),
          phone: Value(_trimOrNull(draft.phone)),
          email: Value(_trimOrNull(draft.email)),
          address: Value(_trimOrNull(draft.address)),
          notes: Value(_trimOrNull(draft.notes)),
          openingBalanceMinor: Value(draft.openingBalanceMinor),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _accounting.syncOpeningBalance(
        partyId: id,
        partyName: draft.name.trim(),
        partyKind: 'sale',
        oldBalanceMinor: old.openingBalanceMinor,
        newBalanceMinor: draft.openingBalanceMinor,
      );
    });
  }

  /// أرشفة بدل الحذف الفعلي.
  Future<void> archive(String id) => _setArchived(id, DateTime.now());

  Future<void> restore(String id) => _setArchived(id, null);

  Future<void> _setArchived(String id, DateTime? at) async {
    await (_db.update(_db.customers)..where((t) => t.id.equals(id))).write(
      CustomersCompanion(
        archivedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// العميل النقدي المشترك: سجل واحد ثابت الاسم يُعاد استخدامه لكل
  /// فاتورة بلا عميل مسجل، بدل إنشاء عميل جديد عند كل عملية.
  /// يُستعاد تلقائيًا إن كان مؤرشفًا.
  Future<Customer> ensureCashCustomer() async {
    final matches = await (_db.select(
      _db.customers,
    )..where((t) => t.name.equals('عميل نقدي'))).get();
    if (matches.isNotEmpty) {
      final active = matches.where((c) => c.archivedAt == null).toList();
      final chosen = active.isNotEmpty ? active.first : matches.first;
      if (chosen.archivedAt != null) {
        await restore(chosen.id);
        return _byId(chosen.id);
      }
      return chosen;
    }
    return create(const PartyDraft(name: 'عميل نقدي'));
  }

  Future<Customer> _byId(String id) async {
    final row = await (_db.select(
      _db.customers,
    )..where((t) => t.id.equals(id))).getSingle();
    return row;
  }
}

/// مستودع الموردين بنفس قواعد العملاء.
class SuppliersRepository {
  SuppliersRepository(this._db, {AccountingRepository? accounting})
    : _accounting = accounting ?? AccountingRepository(_db);

  final AppDatabase _db;
  final AccountingRepository _accounting;
  static const _uuid = Uuid();

  Stream<List<Supplier>> watchActive() {
    final q = _db.select(_db.suppliers)
      ..where((t) => t.archivedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Stream<List<Supplier>> watchArchived() {
    final q = _db.select(_db.suppliers)
      ..where((t) => t.archivedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Future<Supplier> create(PartyDraft draft) async {
    final now = DateTime.now();
    final row = SuppliersCompanion.insert(
      id: _uuid.v4(),
      name: draft.name.trim(),
      phone: Value(_trimOrNull(draft.phone)),
      email: Value(_trimOrNull(draft.email)),
      address: Value(_trimOrNull(draft.address)),
      notes: Value(_trimOrNull(draft.notes)),
      openingBalanceMinor: Value(draft.openingBalanceMinor),
      createdAt: now,
      updatedAt: now,
    );
    await _db.transaction(() async {
      await _accounting.ensureSystemAccounts();
      await _db.into(_db.suppliers).insert(row);
      await _accounting.postOpeningBalance(
        partyId: row.id.value,
        partyName: draft.name.trim(),
        partyKind: 'purchase',
        balanceMinor: draft.openingBalanceMinor,
      );
    });
    return _byId(row.id.value);
  }

  Future<void> update(String id, PartyDraft draft) async {
    final old = await _byId(id);
    await _db.transaction(() async {
      await _accounting.ensureSystemAccounts();
      await (_db.update(_db.suppliers)..where((t) => t.id.equals(id))).write(
        SuppliersCompanion(
          name: Value(draft.name.trim()),
          phone: Value(_trimOrNull(draft.phone)),
          email: Value(_trimOrNull(draft.email)),
          address: Value(_trimOrNull(draft.address)),
          notes: Value(_trimOrNull(draft.notes)),
          openingBalanceMinor: Value(draft.openingBalanceMinor),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _accounting.syncOpeningBalance(
        partyId: id,
        partyName: draft.name.trim(),
        partyKind: 'purchase',
        oldBalanceMinor: old.openingBalanceMinor,
        newBalanceMinor: draft.openingBalanceMinor,
      );
    });
  }

  Future<void> archive(String id) => _setArchived(id, DateTime.now());

  Future<void> restore(String id) => _setArchived(id, null);

  Future<void> _setArchived(String id, DateTime? at) async {
    await (_db.update(_db.suppliers)..where((t) => t.id.equals(id))).write(
      SuppliersCompanion(
        archivedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<Supplier> _byId(String id) async {
    final row = await (_db.select(
      _db.suppliers,
    )..where((t) => t.id.equals(id))).getSingle();
    return row;
  }
}
