import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../shared/empty_state.dart';

/// قسم لم يُبنَ بعد، ويصرّح بذلك.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.section});

  final Section section;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: EmptyState(
        icon: section.icon,
        title: section.label,
        message: 'لم يُنفذ بعد · المرحلة ${section.phase}',
      ),
    ),
  );
}
