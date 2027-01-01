import 'package:material_ui/material_ui.dart';

Path _glint(double x, double y, double r) {
  final path = Path()..moveTo(x, y - r);
  final k = r * .18;
  path
    ..cubicTo(x + k, y - k, x + k, y - k, x + r, y)
    ..cubicTo(x + k, y + k, x + k, y + k, x, y + r)
    ..cubicTo(x - k, y + k, x - k, y + k, x - r, y)
    ..cubicTo(x - k, y - k, x - k, y - k, x, y - r)
    ..close();
  return path;
}

/// Hand-drawn lettering in a 300 × 64 design grid.
class ScorateLettering extends CustomPainter {
  const ScorateLettering(this.ink, this.accent);
  final Color ink, accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 300, size.height / 64);
    canvas.translate(8, 0);
    canvas.skew(-.11, 0);
    final fill = Paint()..color = ink;
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // s
    canvas.drawPath(
      Path()
        ..moveTo(33, 22)
        ..cubicTo(23, 16, 7, 18, 7, 26)
        ..cubicTo(7, 36, 33, 30, 33, 43)
        ..cubicTo(33, 53, 14, 54, 5.5, 47),
      stroke,
    );
    // c
    canvas.drawPath(
      Path()
        ..moveTo(74, 23)
        ..cubicTo(63, 13, 46, 20, 46, 35)
        ..cubicTo(46, 50, 62, 57, 74, 47),
      stroke,
    );
    // A counter shaped like the cut-out in the bookmark.
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(const Rect.fromLTWH(82, 13.4, 44, 43.2))
        ..addPath(_glint(104, 35, 16.3), Offset.zero),
      Paint()..color = accent,
    );
    // r
    canvas.drawPath(
      Path()
        ..moveTo(136, 51)
        ..lineTo(136, 19)
        ..moveTo(136, 34)
        ..quadraticBezierTo(139, 19, 154, 19),
      stroke,
    );
    // a
    canvas.drawOval(const Rect.fromLTWH(163, 18.6, 31.5, 32.8), stroke);
    canvas.drawLine(const Offset(194.5, 19), const Offset(194.5, 51), stroke);
    // t
    canvas.drawPath(
      Path()
        ..moveTo(214, 7)
        ..lineTo(214, 39)
        ..quadraticBezierTo(214, 54, 228, 50)
        ..moveTo(208, 20)
        ..lineTo(229, 20),
      stroke,
    );
    // e
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..moveTo(244, 38.5)
        ..lineTo(272, 38.5)
        ..quadraticBezierTo(276, 38.5, 276, 34)
        ..cubicTo(276, 5, 233, 7, 233, 35)
        ..cubicTo(233, 55, 254, 62, 271, 52)
        ..cubicTo(277, 48, 272, 41, 266, 44.5)
        ..quadraticBezierTo(249, 53, 244, 38.5)
        ..close()
        ..moveTo(244, 31)
        ..cubicTo(246, 19, 264, 19, 265.5, 31)
        ..close(),
      fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ScorateLettering oldDelegate) =>
      ink != oldDelegate.ink || accent != oldDelegate.accent;
}

/// Master for the transparent Windows icon, exported by the preview test.
class BookmarkMark extends CustomPainter {
  const BookmarkMark();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 128, size.height / 128);
    final ribbon = Path()
      ..moveTo(-35, -34)
      ..quadraticBezierTo(-35, -49, -20, -49)
      ..lineTo(20, -49)
      ..quadraticBezierTo(35, -49, 35, -34)
      ..lineTo(35, 42)
      ..quadraticBezierTo(35, 52, 26, 47)
      ..lineTo(3, 33)
      ..quadraticBezierTo(0, 31, -3, 33)
      ..lineTo(-26, 47)
      ..quadraticBezierTo(-35, 52, -35, 42)
      ..close();
    const area = Rect.fromLTWH(-35, -49, 70, 98);
    canvas.save();
    canvas.translate(50, 61);
    canvas.rotate(-.30);
    canvas.drawPath(
      ribbon,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffff9a64), Color(0xffe04132), Color(0xff792148)],
        ).createShader(area),
    );
    canvas.restore();
    canvas.translate(78, 66);
    canvas.rotate(.20);
    canvas.drawPath(
      ribbon,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffffe8ad), Color(0xffffa366), Color(0xffff613f)],
          stops: [0, .54, 1],
        ).createShader(area),
    );
    canvas.drawPath(
      _glint(0, -10, 25),
      Paint()..color = const Color(0xff391e2c),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(BookmarkMark oldDelegate) => false;
}
