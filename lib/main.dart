import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/sync_settings.dart';
import 'app/theme_controller.dart';
import 'data/app_database.dart';
import 'ui/screens/erp_onboarding_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final syncSettings = SyncSettings(prefs);
  try {
    await syncSettings.initialize();
  } on Object {
    // لا نقرأ السر القديم نصيًا عند فشل التخزين الآمن؛ يظل الاستخدام المحلي
    // متاحًا وتعرض الإعدادات أن المزامنة غير مهيأة.
    syncSettings.continueWithoutSecureStorage();
  }
  final onboardingDone = await ErpOnboardingScreen.isCompleted();
  runApp(
    ModernTechApp(
      theme: ThemeController(prefs),
      syncSettings: syncSettings,
      database: AppDatabase(),
      showAnimatedIntro: true,
      showOnboarding: !onboardingDone,
    ),
  );
}
