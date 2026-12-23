import 'package:material_ui/material_ui.dart';

import '../data/app_database.dart';
import 'app_shell.dart';
import 'sync_settings.dart';
import 'theme.dart';
import 'theme_controller.dart';

/// جذر التطبيق: اللغة العربية واتجاه RTL والمظهر.
class ModernTechApp extends StatelessWidget {
  const ModernTechApp({
    super.key,
    required this.theme,
    required this.syncSettings,
    required this.database,
  });

  static const title = 'التقنية الحديثة ERP';

  final ThemeController theme;
  final SyncSettings syncSettings;
  final AppDatabase database;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: theme,
      builder: (context, mode, _) => MaterialApp(
        title: title,
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: AppShell(
          theme: theme,
          syncSettings: syncSettings,
          database: database,
        ),
      ),
    );
  }
}
