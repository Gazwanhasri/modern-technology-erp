import 'package:drift/drift.dart';

class SolarPackages extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get category => text().withDefault(const Constant('solar'))();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get defaultLaborCents => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class SolarPackageItems extends Table {
  TextColumn get id => text()();
  TextColumn get packageId =>
      text().references(SolarPackages, #id, onDelete: KeyAction.cascade)();
  TextColumn get productId => text().nullable()();
  TextColumn get label => text()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitPriceCents => integer()();
  IntColumn get defaultWarrantyMonths =>
      integer().withDefault(const Constant(12))();

  @override
  Set<Column> get primaryKey => {id};
}

class ProjectQuotes extends Table {
  TextColumn get id => text()();
  TextColumn get quoteNumber => text()();
  TextColumn get customerId => text()();
  TextColumn get title => text()();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  IntColumn get subtotalCents => integer()();
  IntColumn get discountCents => integer().withDefault(const Constant(0))();
  IntColumn get totalCents => integer()();
  IntColumn get validUntil => integer().nullable()();
  TextColumn get convertedProjectId => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class ProjectQuoteItems extends Table {
  TextColumn get id => text()();
  TextColumn get quoteId =>
      text().references(ProjectQuotes, #id, onDelete: KeyAction.cascade)();
  TextColumn get productId => text().nullable()();
  TextColumn get description => text()();
  IntColumn get quantity => integer()();
  IntColumn get unitPriceCents => integer()();
  IntColumn get lineTotalCents => integer()();
  IntColumn get warrantyMonths => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class ProjectMilestones extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get title => text()();
  IntColumn get sequenceOrder => integer()();
  IntColumn get amountCents => integer()();
  IntColumn get dueDate => integer().nullable()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get paidAt => integer().nullable()();
  TextColumn get linkedPaymentId => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

class EquipmentWarranties extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get customerId => text()();
  TextColumn get deviceType => text()();
  TextColumn get brandModel => text()();
  TextColumn get serialNumber => text()();
  IntColumn get installedAt => integer()();
  IntColumn get warrantyMonths => integer()();
  IntColumn get expiresAt => integer()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

class ProjectPhotos extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get phase => text().withDefault(const Constant('after'))();
  TextColumn get localPath => text()();
  TextColumn get caption => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
