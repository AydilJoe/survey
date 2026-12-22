import 'package:material_ui/material_ui.dart';

/// The web app's inline SVG icons, drawn from the same 24×24 paths
/// (`app/index.html`), stroke 1.8, round caps and joins. Drawing them keeps
/// the look without an SVG package.
enum Glyph {
  home,
  monthly,
  debts,
  savings,
  wallet,
  plus,
  scan,
  moneyOut,
  moneyIn,
  sparkle,
  docs,
  close,
  tag,
  split,
  menu,
  search,
  reports,
  settings,
  more,
  check,
  back,
  chevronDown,
  chevronUp,
  lock,
  mic,
  send,
  sound,
  soundOff,
}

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
    // Centred and square whatever box it lands in, so a glyph is never
    // stretched by a parent's tight height or width.
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _GlyphPainter(glyph, c, stroke)),
      ),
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
    // One scale for both axes: a glyph never warps.
    final k = (size.shortestSide) / 24;
    canvas.translate((size.width - 24 * k) / 2, (size.height - 24 * k) / 2);
    canvas.scale(k, k);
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
      case Glyph.scan:
        // M4 7V5a1 1 0 011-1h3l1.5-2h5L16 4h3a1 1 0 011 1v13a1 1 0 01-1 1H5
        // a1 1 0 01-1-1V7z, circle 12,13 r4
        const r1 = Radius.circular(1);
        final p = Path()
          ..moveTo(4, 7)
          ..lineTo(4, 5)
          ..arcToPoint(const Offset(5, 4), radius: r1)
          ..lineTo(8, 4)
          ..lineTo(9.5, 2)
          ..lineTo(14.5, 2)
          ..lineTo(16, 4)
          ..lineTo(19, 4)
          ..arcToPoint(const Offset(20, 5), radius: r1)
          ..lineTo(20, 18)
          ..arcToPoint(const Offset(19, 19), radius: r1)
          ..lineTo(5, 19)
          ..arcToPoint(const Offset(4, 18), radius: r1)
          ..close();
        canvas.drawPath(p, line);
        canvas.drawCircle(const Offset(12, 13), 4, line);
      case Glyph.moneyOut:
        // M7 17L17 7M9 7h8v8
        canvas.drawLine(const Offset(7, 17), const Offset(17, 7), line);
        canvas.drawPath(
          Path()
            ..moveTo(9, 7)
            ..lineTo(17, 7)
            ..lineTo(17, 15),
          line,
        );
      case Glyph.moneyIn:
        // M17 7L7 17M15 17H7V9
        canvas.drawLine(const Offset(17, 7), const Offset(7, 17), line);
        canvas.drawPath(
          Path()
            ..moveTo(15, 17)
            ..lineTo(7, 17)
            ..lineTo(7, 9),
          line,
        );
      case Glyph.sparkle:
        final big = Path()
          ..moveTo(12, 3)
          ..lineTo(13.9, 8.1)
          ..lineTo(19, 10)
          ..lineTo(13.9, 11.9)
          ..lineTo(12, 17)
          ..lineTo(10.1, 11.9)
          ..lineTo(5, 10)
          ..lineTo(10.1, 8.1)
          ..close();
        final small = Path()
          ..moveTo(18.5, 16)
          ..lineTo(19.4, 18.1)
          ..lineTo(21.5, 19)
          ..lineTo(19.4, 19.9)
          ..lineTo(18.5, 22)
          ..lineTo(17.6, 19.9)
          ..lineTo(15.5, 19)
          ..lineTo(17.6, 18.1)
          ..close();
        canvas.drawPath(big, line);
        canvas.drawPath(small, line);
      case Glyph.docs:
        // M14 3H7a2 2 0 00-2 2v14a2 2 0 002 2h10a2 2 0 002-2V8z
        // M14 3v5h5M9 13h6M9 17h4
        final p = Path()
          ..moveTo(14, 3)
          ..lineTo(7, 3)
          ..arcToPoint(const Offset(5, 5), radius: r2, clockwise: false)
          ..lineTo(5, 19)
          ..arcToPoint(const Offset(7, 21), radius: r2, clockwise: false)
          ..lineTo(17, 21)
          ..arcToPoint(const Offset(19, 19), radius: r2, clockwise: false)
          ..lineTo(19, 8)
          ..close();
        canvas.drawPath(p, line);
        canvas.drawPath(
          Path()
            ..moveTo(14, 3)
            ..lineTo(14, 8)
            ..lineTo(19, 8),
          line,
        );
        canvas.drawLine(const Offset(9, 13), const Offset(15, 13), line);
        canvas.drawLine(const Offset(9, 17), const Offset(13, 17), line);
      case Glyph.menu:
        // M4 7h16M4 12h16M4 17h16
        for (final y in const [7.0, 12.0, 17.0]) {
          canvas.drawLine(Offset(4, y), Offset(20, y), line);
        }
      case Glyph.mic:
        // #voice-mic-btn: rect x9 y2 w6 h12 rx3, M5 10a7 7 0 0 0 14 0 M12 17v5 M8 22h8
        canvas.drawRRect(
          RRect.fromLTRBR(9, 2, 15, 14, const Radius.circular(3)),
          line,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 10), radius: 7),
          0,
          3.14159265,
          false,
          line,
        );
        canvas.drawLine(const Offset(12, 17), const Offset(12, 22), line);
        canvas.drawLine(const Offset(8, 22), const Offset(16, 22), line);
      case Glyph.sound || Glyph.soundOff:
        // A speaker, with two waves or a cross.
        canvas.drawPath(
          Path()
            ..moveTo(3, 9.5)
            ..lineTo(3, 14.5)
            ..lineTo(7, 14.5)
            ..lineTo(12, 19)
            ..lineTo(12, 5)
            ..lineTo(7, 9.5)
            ..close(),
          line,
        );
        if (glyph == Glyph.sound) {
          for (final r in const [4.2, 8.0]) {
            canvas.drawArc(
              Rect.fromCircle(center: const Offset(12, 12), radius: r),
              -0.85,
              1.7,
              false,
              line,
            );
          }
        } else {
          canvas.drawLine(const Offset(16, 9.5), const Offset(21, 14.5), line);
          canvas.drawLine(const Offset(21, 9.5), const Offset(16, 14.5), line);
        }
      case Glyph.send:
        // An arrow up: M12 19V5 M5 12l7-7 7 7
        canvas.drawLine(const Offset(12, 19), const Offset(12, 5), line);
        canvas.drawLine(const Offset(5, 12), const Offset(12, 5), line);
        canvas.drawLine(const Offset(12, 5), const Offset(19, 12), line);
      case Glyph.search:
        // circle cx11 cy11 r6.5, M20 20l-4.2-4.2
        canvas.drawCircle(const Offset(11, 11), 6.5, line);
        canvas.drawLine(const Offset(20, 20), const Offset(15.8, 15.8), line);
      case Glyph.settings:
        // Three sliders: M4 7h16 M4 12h16 M4 17h16, knobs at 9 / 15 / 7.
        for (final (y, x) in const [(7.0, 9.0), (12.0, 15.0), (17.0, 7.0)]) {
          canvas.drawLine(Offset(4, y), Offset(x - 2.2, y), line);
          canvas.drawLine(Offset(x + 2.2, y), Offset(20, y), line);
          canvas.drawCircle(Offset(x, y), 2.2, line);
        }
      case Glyph.reports:
        // Three bars on a baseline: M4 20h16 M7 16v-5 M12 16V6 M17 16v-8
        canvas.drawLine(const Offset(4, 20), const Offset(20, 20), line);
        canvas.drawLine(const Offset(7, 16), const Offset(7, 11), line);
        canvas.drawLine(const Offset(12, 16), const Offset(12, 6), line);
        canvas.drawLine(const Offset(17, 16), const Offset(17, 8), line);
      case Glyph.more:
        // Three dots in a row.
        for (final x in const [6.0, 12.0, 18.0]) {
          canvas.drawCircle(Offset(x, 12), 1.6, fill);
        }
      case Glyph.check:
        final p = Path()
          ..moveTo(5, 12.5)
          ..lineTo(10, 17.5)
          ..lineTo(19, 7);
        canvas.drawPath(p, line);
      case Glyph.back:
        final p = Path()
          ..moveTo(19, 12)
          ..lineTo(5, 12)
          ..moveTo(11, 6)
          ..lineTo(5, 12)
          ..lineTo(11, 18);
        canvas.drawPath(p, line);
      case Glyph.chevronDown:
        final p = Path()
          ..moveTo(6, 9.5)
          ..lineTo(12, 15.5)
          ..lineTo(18, 9.5);
        canvas.drawPath(p, line);
      case Glyph.chevronUp:
        final p = Path()
          ..moveTo(6, 14.5)
          ..lineTo(12, 8.5)
          ..lineTo(18, 14.5);
        canvas.drawPath(p, line);
      case Glyph.lock:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 10.5, 14, 10),
            const Radius.circular(2.5),
          ),
          line,
        );
        final p = Path()
          ..moveTo(8.5, 10.5)
          ..lineTo(8.5, 7.5)
          ..arcToPoint(
            const Offset(15.5, 7.5),
            radius: const Radius.circular(3.5),
          )
          ..lineTo(15.5, 10.5);
        canvas.drawPath(p, line);
      case Glyph.close:
        canvas.drawLine(const Offset(6, 6), const Offset(18, 18), line);
        canvas.drawLine(const Offset(18, 6), const Offset(6, 18), line);
      case Glyph.tag:
        // M20.6 13.4l-7.2 7.2a2 2 0 01-2.8 0L3 13V3h10l7.6 7.6a2 2 0 010 2.8z
        final p = Path()
          ..moveTo(20.6, 13.4)
          ..lineTo(13.4, 20.6)
          ..arcToPoint(const Offset(10.6, 20.6), radius: r2)
          ..lineTo(3, 13)
          ..lineTo(3, 3)
          ..lineTo(13, 3)
          ..lineTo(20.6, 10.6)
          ..arcToPoint(const Offset(20.6, 13.4), radius: r2)
          ..close();
        canvas.drawPath(p, line);
        canvas.drawCircle(const Offset(8, 8), 1.5, line);
      case Glyph.split:
        // M7 7h11l-3-3M17 17H6l3 3
        canvas.drawPath(
          Path()
            ..moveTo(7, 7)
            ..lineTo(18, 7)
            ..lineTo(15, 4),
          line,
        );
        canvas.drawPath(
          Path()
            ..moveTo(17, 17)
            ..lineTo(6, 17)
            ..lineTo(9, 20),
          line,
        );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color || old.stroke != stroke;
}
