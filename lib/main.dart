import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/sync_settings.dart';
import 'app/theme_controller.dart';
import 'data/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ModernTechApp(
      theme: ThemeController(prefs),
      syncSettings: SyncSettings(prefs),
      database: AppDatabase(),
    ),
  );
}
