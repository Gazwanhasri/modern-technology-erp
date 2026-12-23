import 'package:material_ui/material_ui.dart';

import 'app_shell.dart';
import 'theme.dart';
import 'theme_controller.dart';

/// جذر التطبيق: اللغة العربية واتجاه RTL والمظهر.
class ModernTechApp extends StatelessWidget {
  const ModernTechApp({super.key, required this.theme});

  static const title = 'التقنية الحديثة ERP';

  final ThemeController theme;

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
        home: AppShell(theme: theme),
      ),
    );
  }
}
