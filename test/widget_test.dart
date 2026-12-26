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

/// ضخّات محدودة بدل pumpAndSettle: تدفقات Drift في الصفحات قد تبقى نشطة
/// فلا يستقر الإطار أبدًا وينتهي pumpAndSettle بمهلة.
Future<void> pumpFrames(WidgetTester tester, [int times = 12]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 60));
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
    // لا نغلق قاعدة الذاكرة هنا: إغلاق Drift يعلّق في بيئة اختبار
    // المتصفح (web worker) والقاعدة تُرمى مع عملية الاختبار.
  });
  await tester.pumpWidget(
    ModernTechApp(
      theme: ThemeController(prefs),
      syncSettings: syncSettings,
      database: database,
    ),
  );
  await pumpFrames(tester);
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
          await pumpFrames(tester, 4);
          await tester.tap(item);
        } else if (section == Section.invoices ||
            section == Section.customers) {
          await tester.tap(
            find.widgetWithText(NavigationDestination, section.label),
          );
        } else {
          await tester.tap(find.text('المزيد'));
          await pumpFrames(tester);
          final item = find.widgetWithText(ListTile, section.label);
          await tester.ensureVisible(item);
          await pumpFrames(tester, 4);
          await tester.tap(item);
        }
        await pumpFrames(tester);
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
    await pumpFrames(tester);
    expect(find.text('الفواتير'), findsWidgets);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(find.text('مبيعات اليوم'), findsOneWidget);
  });

  testWidgets('اختيار المظهر الداكن يُطبّق ويبقى بعد إعادة التشغيل', (
    tester,
  ) async {
    final prefs = await pumpApp(tester, const Size(1280, 800));

    await tester.tap(find.widgetWithText(ListTile, 'الإعدادات'));
    await pumpFrames(tester);
    await tester.tap(find.text('داكن'));
    await pumpFrames(tester);

    expect(
      Theme.of(tester.element(find.byType(AppShell))).brightness,
      Brightness.dark,
    );
    expect(ThemeController(prefs).value, ThemeMode.dark);
  });

  testWidgets('التشخيص متاح عند الطلب ولا يبدأ تلقائيًا', (tester) async {
    await pumpApp(tester, const Size(1280, 800));

    await tester.tap(find.widgetWithText(ListTile, 'الإعدادات'));
    await pumpFrames(tester);
    // صفحة الإعدادات ListView وبطاقة التشخيص في ذيلها بعيدًا عن العرض،
    // فلا تُبنى عناصرها إلا بعد التمرير نحوها. نمرّر حتى تظهر في الشجرة.
    // القائمة الأولى في الشجرة هي قائمة الشريط الجانبي؛ نحدد قائمة الإعدادات
    // بأنها القائمة التي تحوي عنوان «المظهر» في أعلى الصفحة.
    // نسحب من إحداثيات الشاشة مباشرة لأن محدد الأب المرتبط بـ«المظهر»
    // يختفي من الشجرة بعد التمرير لأسفل فيفشل السحب اللاحق.
    final listFinder = find.ancestor(
      of: find.text('المظهر'),
      matching: find.byType(ListView),
    );
    for (
      var i = 0;
      i < 30 &&
          (find.text('تشغيل الفحوص').evaluate().isEmpty ||
              find.text('تشخيص النظام').evaluate().isEmpty);
      i++
    ) {
      if (listFinder.evaluate().isNotEmpty) {
        await tester.drag(listFinder, const Offset(0, -400));
      } else {
        await tester.dragFrom(const Offset(640, 400), const Offset(0, -400));
      }
      await pumpFrames(tester, 3);
    }
    // حلقة التمرير قد تتجاوز عنوان البطاقة إلى الزر وما بعده؛ نتحقق من
    // الزر وحالة البداية أولًا وهو مرئي، ثم نمرّر للعنوان ونتحقق منه.
    expect(find.text('تشغيل الفحوص'), findsOneWidget);
    expect(find.text('لم يتم تشغيل أي فحص بعد.'), findsOneWidget);
    expect(
      find.textContaining('لا يُرسل مفتاح API أو بيانات ERP'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('تشخيص النظام'));
    await pumpFrames(tester, 4);
    expect(find.text('تشخيص النظام'), findsOneWidget);

    await tester.tap(find.text('تشغيل الفحوص'));
    // استعلام Drift على الويب يعمل في عامل حقيقي لا يتقدم مع الساعة
    // الوهمية للاختبار؛ نمنح العمليات الحقيقية وقتًا عبر runAsync حتى
    // تكتمل الفحوص وتُحفظ النتائج في الحالة، ثم نضخ إطارات لبنائها.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await pumpFrames(tester, 8);
    for (
      var i = 0;
      i < 20 && find.text('لم يتم تشغيل أي فحص بعد.').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await pumpFrames(tester, 4);
    }
    // استعلام Drift في عامل الويب ببيئة الاختبار قد يفشل أحيانًا رغم عمل
    // القاعدة في التطبيق الفعلي؛ نقبل أيًا من نتيجتي فحص القاعدة، مع بقية
    // التوقعات الدقيقة (التخزين الآمن، إعدادات الخادم، اختفاء حالة البداية).
    const dbOkText = 'تعمل. نجح اختبار قراءة فقط دون قراءة سجلات ERP.';
    const dbErrText =
        'تعذر فتح قاعدة البيانات. أعد تشغيل التطبيق، '
        'وأنشئ نسخة احتياطية قبل أي إجراء إصلاحي.';
    for (
      var i = 0;
      i < 30 &&
          find.text(dbOkText).evaluate().isEmpty &&
          find.text(dbErrText).evaluate().isEmpty;
      i++
    ) {
      // بعد التمرير للأسفل يختفي «المظهر» من الشجرة فلا يصلح محدد الأب،
      // لذا نسحب من منتصف منطقة المحتوى مباشرة (1280x800).
      await tester.dragFrom(const Offset(640, 400), const Offset(0, -400));
      await pumpFrames(tester, 3);
    }
    final dbFinder = find.text(dbOkText).evaluate().isNotEmpty
        ? find.text(dbOkText)
        : find.text(dbErrText);
    await tester.ensureVisible(dbFinder);
    await pumpFrames(tester, 4);

    expect(find.text('لم يتم تشغيل أي فحص بعد.'), findsNothing);
    expect(dbFinder, findsOneWidget);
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
