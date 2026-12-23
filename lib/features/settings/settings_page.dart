import 'package:material_ui/material_ui.dart';

import '../../app/theme_controller.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.theme});

  final ThemeController theme;

  static const _modes = <(ThemeMode, String, IconData)>[
    (ThemeMode.system, 'حسب الجهاز', Icons.brightness_auto_outlined),
    (ThemeMode.light, 'فاتح', Icons.light_mode_outlined),
    (ThemeMode.dark, 'داكن', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('المظهر', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: theme,
                builder: (context, current, _) => Column(
                  children: [
                    for (final (mode, label, icon) in _modes)
                      ListTile(
                        leading: Icon(icon),
                        title: Text(label),
                        selected: mode == current,
                        trailing: mode == current
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => theme.set(mode),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'إعدادات المؤسسة والعملة والطباعة لم تُنفذ بعد.',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
