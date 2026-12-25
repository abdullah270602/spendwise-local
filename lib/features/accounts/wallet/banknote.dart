import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';
import 'wallet_kit.dart';

Color get _tone => SpendWiseColors.palette.keep;

Color get notePaper => SpendWiseColors.ground.isLight
    ? Color.lerp(_tone, Colors.white, .42)!
    : Color.lerp(_tone, Ground.graphite.bg, .14)!;

/// Print on a note, dark on either ground.
Color get noteInk => Color.lerp(_tone, Ground.graphite.bg, .84)!;
Color get noteInkDim => Color.lerp(_tone, Ground.graphite.bg, .82)!;

/// Money gone, as it reads on paper.
Color get noteGone =>
    Color.lerp(SpendWiseColors.palette.spend, Ground.graphite.bg, .75)!;

/// Cash as it stands in the wallet: a note in the palette's own colour with
/// two more behind it, or a single one when there is none to speak of.
class NotePainter extends CustomPainter with GroundAware {
  NotePainter(this.ratio, {required this.empty});

  final double ratio;
  final bool empty;

  static const _page = Size(360, 202);
  static const _margin = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final image = Baked.of(
      'note',
      Size(_page.width + _margin * 2, _page.height + _margin * 2),
      ratio,
      _print,
    );
    // The margin holds the shadow, so it scales with the note.
    final x = _margin * size.width / _page.width;
    final y = _margin * size.height / _page.height;
    void sheet(Offset by, double turn, double light) {
      canvas
        ..save()
        ..translate(size.width / 2 + by.dx, by.dy)
        ..rotate(turn)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width + .0, image.height + .0),
          Rect.fromLTRB(
            -size.width / 2 - x,
            -y,
            size.width / 2 + x,
            size.height + y,
          ),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = light == 1
                ? null
                : ColorFilter.mode(
                    Color.from(alpha: 1, red: light, green: light, blue: light),
                    BlendMode.modulate,
                  ),
        )
        ..restore();
    }

    if (!empty) {
      sheet(const Offset(2, -9), .011, .8);
      sheet(const Offset(-2, -5), -.009, .9);
    }
    sheet(Offset.zero, 0, 1);
  }

  static void _print(Canvas c) {
    c.translate(_margin, _margin);
    const size = _page;
    final light = SpendWiseColors.ground.isLight;
    final paper = notePaper;
    final ink = noteInk;
    final box = Offset.zero & size;
    final sheet = RRect.fromRectAndRadius(box, const Radius.circular(5));
    c
      ..drawRRect(
        sheet.shift(const Offset(0, -1)),
        Paint()
          ..color = Colors.black.withValues(alpha: light ? .2 : .4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      )
      ..drawRRect(
        sheet,
        Paint()
          ..shader = ui.Gradient.linear(
            box.topLeft,
            box.bottomRight,
            [
              Color.lerp(paper, Colors.white, light ? .22 : .16)!,
              paper,
              Color.lerp(paper, _tone.darker(.25), .5)!,
            ],
            const [0, .45, 1],
          ),
      )
      ..save()
      ..clipRRect(sheet);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .55
      ..color = ink.withValues(alpha: .10);
    // Engine turning: one wave, drawn again a little lower and a little later.
    for (var row = 0; row < 26; row++) {
      final wave = Path();
      for (var x = 0.0; x <= size.width; x += 3) {
        final y =
            row * 8.4 +
            5 * math.sin(x * .034 + row * .42) +
            2.2 * math.sin(x * .09 - row * .3);
        x == 0 ? wave.moveTo(x, y) : wave.lineTo(x, y);
      }
      c.drawPath(wave, line);
    }
    // A rosette where a portrait would be: nobody's country, nobody's face.
    const middle = Offset(284, 122);
    c.drawCircle(middle, 57, Paint()..color = paper.withValues(alpha: .7));
    line.color = ink.withValues(alpha: .34);
    for (final (petals, reach, turns) in [(9, 13.0, 0.0), (14, 7.0, .5)]) {
      for (var ring = 0; ring < 4; ring++) {
        final rose = Path();
        for (var i = 0; i <= 220; i++) {
          final a = i / 220 * 2 * math.pi;
          final r =
              (petals == 9 ? 41 : 21) +
              reach * math.sin(a * petals + turns + ring * math.pi / 2);
          final at = middle + Offset(math.cos(a), math.sin(a)) * r;
          i == 0 ? rose.moveTo(at.dx, at.dy) : rose.lineTo(at.dx, at.dy);
        }
        c.drawPath(rose, line);
      }
    }
    c
      ..drawCircle(middle, 57, line..strokeWidth = .9)
      ..drawCircle(middle, 8, Paint()..color = ink.withValues(alpha: .55));
    c
      ..drawRRect(
        RRect.fromRectAndRadius(box.deflate(6), const Radius.circular(2)),
        line
          ..strokeWidth = .9
          ..color = ink.withValues(alpha: .28),
      )
      ..restore()
      ..drawLine(
        const Offset(4, .5),
        Offset(size.width - 4, .5),
        Paint()
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: .6),
      );
  }

  @override
  bool shouldRepaint(NotePainter old) =>
      groundMoved(old) || old.ratio != ratio || old.empty != empty;
}
