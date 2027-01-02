import 'package:material_ui/material_ui.dart';

import 'empty_state.dart';

/// Shown when a section cannot load its data.
class LoadError extends StatelessWidget {
  const LoadError({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: EmptyState(
        icon: Icons.error_outline,
        title: 'تعذر تحميل البيانات',
        message: 'أعد فتح القسم للمحاولة مجدداً.',
      ),
    );
  }
}
