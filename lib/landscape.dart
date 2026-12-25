import 'dart:math';

import 'package:material_ui/material_ui.dart';

class Landscape extends CustomPainter {
  const Landscape();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final random = Random(32);
    final rect = Offset.zero & size;
    final brush = Paint();
    canvas.drawRect(
      rect,
      brush
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff35246b), Color(0xff975adb), Color(0xffffb28a)],
          stops: [0, .54, .87],
        ).createShader(rect),
    );
    final moon = Offset(w * .765, h * .36);
    canvas.drawRect(
      rect,
      brush
        ..shader = const RadialGradient(
          colors: [Color(0x99ffceae), Color(0x00ffceae)],
        ).createShader(Rect.fromCircle(center: moon, radius: h * .55)),
    );
    brush.shader = null;
    for (int i = 0; i < 100; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * w, random.nextDouble() * h * .56),
        .3 + random.nextDouble(),
        brush..color = Colors.white54,
      );
    }
    canvas.drawCircle(moon, h * .16, brush..color = const Color(0xffffebcc));
    for (int i = 0; i < 4; i++) {
      final x = w * (.58 + i * .032), y = h * (.34 + .055 * sin(i * 2));
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..relativeLineTo(7, 2)
          ..relativeLineTo(6, -5)
          ..relativeLineTo(-6, 8)
          ..close(),
        brush..color = const Color(0xff43265f),
      );
    }
    void ridge(int color, List<double> points, {bool trees = false}) {
      brush.color = Color(color);
      final path = Path()..moveTo(0, h);
      final n = points.length - 1;
      for (int i = 0; i <= w.ceil(); i += 2) {
        final t = min(i / w * n, n - .0001), k = t.floor();
        final y =
            h * (points[k] + (points[k + 1] - points[k]) * (t - k)) +
            random.nextDouble() * 3;
        final x = i.toDouble();
        path.lineTo(x, y);
        if (trees && random.nextDouble() < .19) {
          final height =
              (.04 + random.nextDouble() * .22) *
              h *
              (.35 + max(0, x / w - .75) * 5);
          for (int j = 0; j < 4; j++) {
            final a = height * (.055 + j * .029),
                b = y - height * (.64 - j * .23);
            canvas.drawPath(
              Path()
                ..moveTo(x - a, b)
                ..lineTo(x, b - height * .42)
                ..lineTo(x + a, b)
                ..close(),
              brush,
            );
          }
        }
      }
      canvas.drawPath(
        path
          ..lineTo(w, h)
          ..close(),
        brush,
      );
    }

    ridge(0xff8953b2, [
      .5,
      .4,
      .5,
      .5,
      .48,
      .41,
      .57,
      .45,
      .6,
      .51,
      .44,
      .55,
      .49,
      .35,
      .47,
    ]);
    ridge(0xff613d97, [
      .6,
      .5,
      .51,
      .64,
      .59,
      .65,
      .56,
      .47,
      .59,
      .68,
      .59,
      .66,
      .53,
      .58,
      .46,
    ]);
    ridge(0xff422976, [
      .8,
      .7,
      .5,
      .55,
      .65,
      .5,
      .6,
      .63,
      .74,
      .72,
      .81,
      .7,
      .66,
      .56,
      .53,
    ]);
    ridge(0xff271d4e, [
      .5,
      .6,
      .7,
      .5,
      .69,
      .79,
      .78,
      .85,
      .9,
      .82,
      .77,
      .62,
    ], trees: true);
    ridge(0xff171430, [
      .8,
      .9,
      .8,
      .68,
      .75,
      .86,
      .92,
      1,
      .95,
      .8,
      .73,
    ], trees: true);
    canvas.drawRect(
      rect,
      brush
        ..shader = const LinearGradient(
          colors: [Color(0xff241d44), Color(0xee271d49), Color(0x00271d49)],
          stops: [0, .33, .74],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(Landscape oldDelegate) => false;
}
