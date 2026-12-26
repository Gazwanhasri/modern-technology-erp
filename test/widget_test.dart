import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:modern_tech_erp/app/app.dart';
import 'package:modern_tech_erp/app/app_shell.dart';
import 'package:modern_tech_erp/app/sections.dart';
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/app/theme_controller.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api_key_storage.dart';

void _printOverflowingRenderFlexes(WidgetTester tester) {
  void visit(RenderObject object) {
    if (object is RenderFlex &&
        object.toStringShort().contains('OVERFLOWING')) {
      debugPrint('Overflowing RenderFlex:\n${object.toStringDeep()}');
    }
    object.visitChildren(visit);
  }

  for (final view in tester.binding.renderViews) {
    visit(view);
  }
}

Future<SharedPreferences> pumpApp(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = await SharedPreferences.getInstance();
  final syncSettings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
  await syncSettings.initialize();
  final database = AppDatabase.inMemory();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await database.close();
  });
  await tester.pumpWidget(
    ModernTechApp(
      theme: ThemeController(prefs),
      syncSettings: syncSettings,
      database: database,
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('الكمبيوتر: قائمة جانبية على اليمين دون شريط سفلي', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1920, 1080));

    expect(find.byType(NavigationBar), findsNothing);
    expect(
      Directionality.of(tester.element(find.byType(AppShell))),
      TextDirection.rtl,
    );
    expect(
      tester.getCenter(find.text('Modern Technology ERP')).dx,
      greaterThan(1920 / 2),
    );
  });

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(900, 600),
    Size(1280, 800),
    Size(3840, 2160),
  ]) {
    testWidgets('كل الأقسام تظهر دون تجاوز عند $size', (tester) async {
      await pumpApp(tester, size);
      final wide = size.width >= AppShell.sidebarBreakpoint;

      for (final section in Section.values.skip(1)) {
        if (wide) {
          final item = find.widgetWithText(ListTile, section.label);
          await tester.ensureVisible(item);
          await tester.tap(item);
        } else if (section == Section.invoices ||
            section == Section.customers) {
          await tester.tap(
            find.widgetWithText(NavigationDestination, section.label),
          );
        } else {
          await tester.tap(find.text('المزيد'));
          await tester.pumpAndSettle();
          final item = find.widgetWithText(ListTile, section.label);
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          await tester.tap(item);
        }
        await tester.pumpAndSettle();
        final error = tester.takeException();
        if (error != null) _printOverflowingRenderFlexes(tester);
        expect(
          error,
          isNull,
          reason: error is FlutterError
              ? '${section.label}\n${error.toStringDeep()}'
              : section.label,
        );
      }
    });
  }

  testWidgets('الخط المكبّر على هاتف صغير لا يسبب تجاوزاً', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, const Size(360, 640));

    expect(tester.takeException(), isNull);
  });

  testWidgets('بطاقة لوحة التحكم تفتح قسمها، والرجوع يعيد للوحة', (
    tester,
  ) async {
    await pumpApp(tester, const Size(390, 844));

    await tester.tap(find.text('مبيعات اليوم'));
    await tester.pumpAndSettle();
    expect(find.text('الفواتير'), findsWidgets);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('مبيعات اليوم'), findsOneWidget);
  });

  testWidgets('اختيار المظهر الداكن يُطبّق ويبقى بعد إعادة التشغيل', (
    tester,
  ) async {
    final prefs = await pumpApp(tester, const Size(1280, 800));

    await tester.tap(find.widgetWithText(ListTile, 'الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('داكن'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(AppShell))).brightness,
      Brightness.dark,
    );
    expect(ThemeController(prefs).value, ThemeMode.dark);
  });

  testWidgets('التشخيص متاح عند الطلب ولا يبدأ تلقائيًا', (tester) async {
    await pumpApp(tester, const Size(1280, 800));

    await tester.tap(find.widgetWithText(ListTile, 'الإعدادات'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تشغيل الفحوص'));

    expect(find.text('تشخيص النظام'), findsOneWidget);
    expect(find.text('تشغيل الفحوص'), findsOneWidget);
    expect(find.text('لم يتم تشغيل أي فحص بعد.'), findsOneWidget);
    expect(
      find.textContaining('لا يُرسل مفتاح API أو بيانات ERP'),
      findsOneWidget,
    );

    await tester.tap(find.text('تشغيل الفحوص'));
    await tester.pumpAndSettle();

    expect(
      find.text('تعمل. نجح اختبار قراءة فقط دون قراءة سجلات ERP.'),
      findsOneWidget,
    );
    expect(
      find.text('متاح على هذا الجهاز؛ لم تُقرأ قيمة المفتاح للتقرير.'),
      findsOneWidget,
    );
    expect(
      find.text('أدخل عنوان HTTPS صالحًا ثم احفظه لإجراء فحص الخادم.'),
      findsOneWidget,
    );
  });
}
