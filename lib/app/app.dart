import 'package:material_ui/material_ui.dart';

import '../features/home/home_page.dart';

/// جذر التطبيق: اللغة العربية واتجاه RTL.
class ModernTechApp extends StatelessWidget {
  const ModernTechApp({super.key});

  static const title = 'التقنية الحديثة ERP';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: title,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1E3FAE)),
      home: const HomePage(),
    );
  }
}
