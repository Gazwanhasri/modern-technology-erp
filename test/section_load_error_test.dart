import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/messaging_repository.dart';
import 'package:modern_tech_erp/data/operations_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/data/products_repository.dart';
import 'package:modern_tech_erp/features/invoices/invoice_details_sheet.dart';
import 'package:modern_tech_erp/features/maintenance/maintenance_details_sheet.dart';
import 'package:modern_tech_erp/features/projects/project_details_sheet.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.inMemory());
  tearDown(() => db.close());

  for (final section in ['invoices', 'maintenance', 'projects']) {
    testWidgets('$section shows an error for a missing record', (tester) async {
      final invoices = InvoicesRepository(db);
      final customers = CustomersRepository(db);
      final widget = switch (section) {
        'invoices' => InvoiceDetailsSheet(
          repository: invoices,
          invoiceId: 'missing',
          messaging: MessagingRepository(db),
          customers: customers,
          suppliers: SuppliersRepository(db),
        ),
        'maintenance' => MaintenanceDetailsSheet(
          maintenance: MaintenanceRepository(db),
          products: ProductsRepository(db),
          invoices: invoices,
          customers: customers,
          messaging: MessagingRepository(db),
          orderId: 'missing',
        ),
        _ => ProjectDetailsSheet(
          projects: ProjectsRepository(db),
          invoices: invoices,
          projectId: 'missing',
          onEdit: () {},
        ),
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      await tester.pumpAndSettle();
      expect(find.text('تعذر تحميل البيانات'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  }
}
