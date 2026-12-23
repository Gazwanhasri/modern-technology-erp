import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:modern_tech_erp/app/app.dart';
import 'package:modern_tech_erp/features/home/home_page.dart';

void main() {
  testWidgets('يعرض اسم النظام باتجاه من اليمين إلى اليسار', (tester) async {
    await tester.pumpWidget(const ModernTechApp());
    await tester.pumpAndSettle();

    expect(find.text(ModernTechApp.title), findsOneWidget);
    final context = tester.element(find.byType(HomePage));
    expect(Directionality.of(context), TextDirection.rtl);
  });

  testWidgets('يعرض شاشة هاتف صغيرة دون تجاوز', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ModernTechApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
