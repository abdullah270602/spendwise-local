import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';
import 'card_tint.dart';
import 'wallet_kit.dart';

/// The colour a currency's notes are printed in: the palette's own for rupees,
/// and one of its own for each of the others. Two palettes come too close to
/// one of those, and then it is another.
Color noteTone(String currency) =>
    switch ((currency, SpendWiseColors.palette.id)) {
      ('USD', 'orchard') => const Color(0xFF9DB4CC),
      ('USD', _) => const Color(0xFF9EC796),
      ('SAR', 'brass') => const Color(0xFFD3A7A0),
      ('SAR', _) => const Color(0xFFE0BE8C),
      _ => SpendWiseColors.palette.keep,
    };

/// That colour as deep as a card, for a disc that has to stand beside them.
Color noteDisc(String currency) => switch (noteTone(currency)) {
  const Color(0xFF9EC796) => const Color(0xFF4A7948),
  const Color(0xFFE0BE8C) => const Color(0xFF8C6A3A),
  final tone => cardColor(tone, depth: .13),
};

Color notePaper(String currency) => SpendWiseColors.ground.isLight
    ? Color.lerp(noteTone(currency), Colors.white, .42)!
    : Color.lerp(noteTone(currency), Ground.graphite.bg, .14)!;

/// Print on a note, dark on either ground.
Color noteInk(String currency) =>
    Color.lerp(noteTone(currency), Ground.graphite.bg, .84)!;
Color noteInkDim(String currency) =>
    Color.lerp(noteTone(currency), Ground.graphite.bg, .82)!;

/// Money gone, as it reads on paper.
Color get noteGone =>
    Color.lerp(SpendWiseColors.palette.spend, Ground.graphite.bg, .75)!;

/// Cash as it stands in the wallet: a note in its currency's colour with two
/// more behind it, or a single one when there is none to speak of.
class NotePainter extends CustomPainter with GroundAware {
  NotePainter(
    this.ratio, {
    required this.currency,
    required this.empty,
    this.fan = const AlwaysStoppedAnimation(1),
  }) : super(repaint: fan);

  final double ratio;
  final String currency;
  final bool empty;

  /// How far the two behind stand out, 0..1.
  final ValueListenable<double> fan;

  static const _page = Size(360, 202);
  static const _margin = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final image = Baked.of(
      ('note', currency),
      Size(_page.width + _margin * 2, _page.height + _margin * 2),
      ratio,
      (canvas) => _print(canvas, currency),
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

    final out = fan.value.clamp(0.0, 1.0);
    if (!empty && out > 0) {
      sheet(const Offset(2, -9) * out, .011 * out, .8);
      sheet(const Offset(-2, -5) * out, -.009 * out, .9);
    }
    sheet(Offset.zero, 0, 1);
  }

  static void _print(Canvas c, String currency) {
    c.translate(_margin, _margin);
    const size = _page;
    final light = SpendWiseColors.ground.isLight;
    final paper = notePaper(currency);
    final ink = noteInk(currency);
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
              Color.lerp(paper, noteTone(currency).darker(.25), .5)!,
            ],
            const [0, .45, 1],
          ),
      )
      ..save()
      ..clipRRect(sheet);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .55;
    void wave(double Function(double x) at) {
      final path = Path()..moveTo(0, at(0));
      for (var x = 3.0; x <= size.width; x += 3) {
        path.lineTo(x, at(x));
      }
      c.drawPath(path, line);
    }

    // Engine turning, and each currency's its own: they are told apart by the
    // paper first, and by this where colours look alike.
    line.color = ink.withValues(
      alpha: currency == 'USD' || currency == 'SAR' ? .13 : .10,
    );
    switch (currency) {
      case 'USD':
        // Fine and level.
        for (var row = 0; row < 50; row++) {
          wave((x) => row * 4.2 + 3.4 * math.sin(x * .052));
        }
      case 'SAR':
        // Pairs that cross, in a chain of lozenges.
        for (var row = 0; row < 18; row++) {
          for (final way in [1, -1]) {
            wave((x) => row * 13 + way * 6.5 * math.sin(x * .06));
          }
        }
      default:
        // One wave, drawn again a little lower and a little later.
        for (var row = 0; row < 26; row++) {
          wave(
            (x) =>
                row * 8.4 +
                5 * math.sin(x * .034 + row * .42) +
                2.2 * math.sin(x * .09 - row * .3),
          );
        }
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
      groundMoved(old) ||
      old.ratio != ratio ||
      old.currency != currency ||
      old.empty != empty ||
      old.fan != fan;
}
