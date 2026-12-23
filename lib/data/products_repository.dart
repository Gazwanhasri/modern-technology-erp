import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

/// بيانات إدخال صنف.
class ProductDraft {
  const ProductDraft({
    required this.name,
    this.sku,
    this.unit = 'حبة',
    this.salePriceMinor = 0,
    this.costPriceMinor = 0,
    this.stockMilli = 0,
    this.notes,
  });

  final String name;
  final String? sku;
  final String unit;

  /// سعر البيع والتكلفة بأصغر وحدة للعملة.
  final int salePriceMinor;
  final int costPriceMinor;

  /// الكمية الافتتاحية مضروبة في 1000 (ثلاث خانات عشرية).
  final int stockMilli;

  final String? notes;
}

String? _trimOrNull(String? v) {
  final s = v?.trim() ?? '';
  return s.isEmpty ? null : s;
}

/// مستودع الأصناف.
class ProductsRepository {
  ProductsRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<Product>> watchActive() {
    final q = _db.select(_db.products)
      ..where((t) => t.archivedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Stream<List<Product>> watchArchived() {
    final q = _db.select(_db.products)
      ..where((t) => t.archivedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return q.watch();
  }

  Future<Product> create(ProductDraft draft) async {
    final now = DateTime.now();
    final row = ProductsCompanion.insert(
      id: _uuid.v4(),
      name: draft.name.trim(),
      sku: Value(_trimOrNull(draft.sku)),
      unit: Value(draft.unit.trim().isEmpty ? 'حبة' : draft.unit.trim()),
      salePriceMinor: Value(draft.salePriceMinor),
      costPriceMinor: Value(draft.costPriceMinor),
      stockMilli: Value(draft.stockMilli),
      notes: Value(_trimOrNull(draft.notes)),
      createdAt: now,
      updatedAt: now,
    );
    await _db.into(_db.products).insert(row);
    return _byId(row.id.value);
  }

  Future<void> update(String id, ProductDraft draft) async {
    await (_db.update(_db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        name: Value(draft.name.trim()),
        sku: Value(_trimOrNull(draft.sku)),
        unit: Value(draft.unit.trim().isEmpty ? 'حبة' : draft.unit.trim()),
        salePriceMinor: Value(draft.salePriceMinor),
        costPriceMinor: Value(draft.costPriceMinor),
        stockMilli: Value(draft.stockMilli),
        notes: Value(_trimOrNull(draft.notes)),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// تعديل المخزون الافتتاحي فقط عبر نموذج التحرير؛ حركات المخزون
  /// المرتبطة بالفواتير تأتي في المرحلة 4.
  Future<void> archive(String id) => _setArchived(id, DateTime.now());

  Future<void> restore(String id) => _setArchived(id, null);

  Future<void> _setArchived(String id, DateTime? at) async {
    await (_db.update(_db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        archivedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<Product> _byId(String id) async {
    final row = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(id))).getSingle();
    return row;
  }
}
