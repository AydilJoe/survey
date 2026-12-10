import 'package:material_ui/material_ui.dart';

/// The web app's inline SVG icons, drawn from the same 24×24 paths
/// (`app/index.html`), stroke 1.8, round caps and joins. Drawing them keeps
/// the look without an SVG package.
enum Glyph { home, monthly, debts, savings, wallet, plus }

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color,
    this.stroke = 1.8,
  });

  final Glyph glyph;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFF000000);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(glyph, c, stroke)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.stroke);

  final Glyph glyph;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    const r2 = Radius.circular(2);

    switch (glyph) {
      case Glyph.home:
        // M3 11l9-7 9 7v9a2 2 0 01-2 2h-4v-6H9v6H5a2 2 0 01-2-2v-9z
        final p = Path()
          ..moveTo(3, 11)
          ..lineTo(12, 4)
          ..lineTo(21, 11)
          ..lineTo(21, 20)
          ..arcToPoint(const Offset(19, 22), radius: r2)
          ..lineTo(15, 22)
          ..lineTo(15, 16)
          ..lineTo(9, 16)
          ..lineTo(9, 22)
          ..lineTo(5, 22)
          ..arcToPoint(const Offset(3, 20), radius: r2)
          ..close();
        canvas.drawPath(p, line);
      case Glyph.monthly:
        // rect 3,5 18×16 rx2; M3 10h18 M8 3v4 M16 3v4
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(3, 5, 18, 16), r2),
          line,
        );
        canvas.drawLine(const Offset(3, 10), const Offset(21, 10), line);
        canvas.drawLine(const Offset(8, 3), const Offset(8, 7), line);
        canvas.drawLine(const Offset(16, 3), const Offset(16, 7), line);
      case Glyph.debts:
        // rect 3,6 18×12 rx2; M3 10h18
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(3, 6, 18, 12), r2),
          line,
        );
        canvas.drawLine(const Offset(3, 10), const Offset(21, 10), line);
      case Glyph.savings:
        // circles r9, r5 and a filled r1 at 12,12
        canvas.drawCircle(const Offset(12, 12), 9, line);
        canvas.drawCircle(const Offset(12, 12), 5, line);
        canvas.drawCircle(const Offset(12, 12), 1, fill);
      case Glyph.wallet:
        // M3 7a2 2 0 012-2h13v4H5a2 2 0 00-2 2v6a2 2 0 002 2h14V9
        final p = Path()
          ..moveTo(3, 7)
          ..arcToPoint(const Offset(5, 5), radius: r2)
          ..lineTo(18, 5)
          ..lineTo(18, 9)
          ..lineTo(5, 9)
          ..arcToPoint(const Offset(3, 11), radius: r2, clockwise: false)
          ..lineTo(3, 17)
          ..arcToPoint(const Offset(5, 19), radius: r2, clockwise: false)
          ..lineTo(19, 19)
          ..lineTo(19, 9);
        canvas.drawPath(p, line);
        canvas.drawCircle(const Offset(17, 13), 1.5, fill);
      case Glyph.plus:
        canvas.drawLine(const Offset(12, 5), const Offset(12, 19), line);
        canvas.drawLine(const Offset(5, 12), const Offset(19, 12), line);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color || old.stroke != stroke;
}
