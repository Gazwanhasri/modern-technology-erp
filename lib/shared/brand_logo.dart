import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// الشعار: شمس ذهبية يتوسطها برق، مرسوم برمجياً (Vector).
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'شعار التقنية الحديثة',
    child: CustomPaint(size: Size.square(size), painter: const _LogoPainter()),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = Offset(s / 2, s / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * .26)),
      Paint()..color = Brand.royal,
    );
    final ray = Paint()
      ..color = Brand.gold
      ..strokeWidth = s * .055
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final d = Offset.fromDirection(i * pi / 4);
      canvas.drawLine(center + d * s * .31, center + d * s * .39, ray);
    }
    canvas.drawCircle(center, s * .23, Paint()..color = Brand.gold);
    final bolt = Path()
      ..moveTo(s * .54, s * .32)
      ..lineTo(s * .40, s * .53)
      ..lineTo(s * .49, s * .53)
      ..lineTo(s * .46, s * .68)
      ..lineTo(s * .61, s * .46)
      ..lineTo(s * .51, s * .46)
      ..close();
    canvas.drawPath(bolt, Paint()..color = Brand.navy);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
