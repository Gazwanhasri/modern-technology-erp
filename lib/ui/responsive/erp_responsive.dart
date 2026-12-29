import 'package:material_ui/material_ui.dart';

class ErpBreakpoints {
  static const double tablet = 720;
  static const double desktop = 1100;
  static const double maxContentWidth = 1440;
}

class ErpResponsiveBody extends StatelessWidget {
  const ErpResponsiveBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = width >= ErpBreakpoints.desktop
        ? 24.0
        : width >= ErpBreakpoints.tablet
        ? 16.0
        : 12.0;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: ErpBreakpoints.maxContentWidth,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: child,
        ),
      ),
    );
  }
}

int crispCacheSize(BuildContext context, double logicalSize) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return (logicalSize * dpr).round();
}
