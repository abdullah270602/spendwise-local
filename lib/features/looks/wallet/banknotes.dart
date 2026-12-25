import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';
import 'wallet_kit.dart';

/// Room round a piece of paper for the shadow it throws on the one behind.
const _margin = 12.0;

/// A note is paper and ink in the palette's own colour, with no country's
/// drawing on it: a border, two roundels and engine turning.
ui.Image _note(Size size, double ratio, {required bool saved}) => Baked.of(
  ('note', saved),
  Size(size.width + _margin * 2, size.height + _margin * 2),
  ratio,
  (c) {
    c.translate(_margin, _margin);
    final tone = saved
        ? SpendWiseColors.palette.mine
        : SpendWiseColors.palette.keep;
    final paper = Color.lerp(tone, Colors.white, .42)!;
    final ink = Color.lerp(tone, Ground.graphite.bg, .58)!;
    final box = Offset.zero & size;
    final sheet = RRect.fromRectAndRadius(box, const Radius.circular(3));
    c
      ..drawRRect(
        sheet.shift(const Offset(1, -2)),
        Paint()
          ..color = Colors.black.withValues(alpha: .55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
      )
      ..drawRRect(
        sheet,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, size.height * .5),
            [paper, Color.lerp(paper, tone, .45)!],
          ),
      )
      ..save()
      ..clipRRect(sheet);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .55
      ..color = ink.withValues(alpha: .5);
    final frame = box.deflate(5);
    c.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(1.5)),
      line
        ..strokeWidth = .8
        ..color = ink.withValues(alpha: .62),
    );
    line
      ..strokeWidth = .5
      ..color = ink.withValues(alpha: .42);
    // Two waves that cross make the plait along the top.
    final from = frame.left + 44, to = frame.right - 44;
    for (final (phase, tall) in [
      (0.0, 3.4),
      (.5, 3.4),
      (.25, 2.0),
      (.75, 2.0),
    ]) {
      final wave = Path();
      for (var x = from; x <= to; x += 1) {
        final y =
            frame.top + 6.2 + tall * math.sin((x - from) * .42 + phase * 6.283);
        x == from ? wave.moveTo(x, y) : wave.lineTo(x, y);
      }
      c.drawPath(wave, line);
    }
    for (var y = frame.top + 14; y < frame.bottom; y += 2.6) {
      c.drawLine(Offset(from, y), Offset(to, y), line);
    }
    for (final x in [frame.left + 22, frame.right - 22]) {
      final middle = Offset(x, frame.top + 17);
      c.drawCircle(middle, 12.5, Paint()..color = ink.withValues(alpha: .16));
      for (var i = 0; i < 12; i++) {
        c
          ..save()
          ..translate(middle.dx, middle.dy)
          ..rotate(i * math.pi / 12)
          ..drawOval(
            Rect.fromCenter(center: Offset.zero, width: 25, height: 9),
            line,
          )
          ..restore();
      }
      c.drawCircle(middle, 4.2, Paint()..color = ink.withValues(alpha: .75));
    }
    c
      ..restore()
      // The cut edge of the paper.
      ..drawLine(
        const Offset(2, .5),
        Offset(size.width - 2, .5),
        Paint()
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: .7),
      );
  },
);

/// What was bought with money that was not there.
ui.Image _receipt(Size size, double ratio) => Baked.of(
  'receipt',
  Size(size.width + _margin * 2, size.height + _margin * 2),
  ratio,
  (c) {
    c.translate(_margin, _margin);
    final torn = Path()..moveTo(0, size.height);
    const teeth = 14;
    for (var i = 0; i <= teeth; i++) {
      torn.lineTo(size.width * i / teeth, i.isEven ? 3 : 0);
    }
    torn
      ..lineTo(size.width, size.height)
      ..close();
    final paper = Color.lerp(Ground.graphite.fg, walletGone, .07)!;
    final print = Ground.graphite.bg.withValues(alpha: .5);
    c
      ..drawPath(
        torn.shift(const Offset(1, -1)),
        Paint()
          ..color = Colors.black.withValues(alpha: .5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawPath(torn, Paint()..color = paper);
    final line = Paint()
      ..color = print
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    c.drawLine(
      Offset(size.width * .3, 14),
      Offset(size.width * .7, 14),
      line..strokeWidth = 2.4,
    );
    line.strokeWidth = 1.5;
    const names = [.34, .22, .40, .28, .18, .36, .25];
    for (var i = 0; 26 + i * 9.0 < size.height; i++) {
      final y = 26 + i * 9.0;
      c
        ..drawLine(
          Offset(10, y),
          Offset(10 + size.width * names[i % names.length], y),
          line,
        )
        ..drawLine(
          Offset(size.width - 10 - size.width * (.11 + .04 * (i % 3)), y),
          Offset(size.width - 10, y),
          line,
        );
    }
  },
);

const _columns = 10;
final _indices = Uint16List.fromList([
  for (var i = 0; i < _columns; i++) ...[
    i * 2, i * 2 + 1, i * 2 + 2, //
    i * 2 + 1, i * 2 + 3, i * 2 + 2,
  ],
]);

/// Draws a sheet standing with the middle of its top edge at [top]. [curl]
/// bends that edge and with it the light on the paper.
void _paintSheet(
  Canvas canvas,
  ui.Image image,
  Size size,
  double ratio, {
  required Offset top,
  required double turn,
  required double curl,
  required double bend,
  required double alpha,
  double shade = 0,
}) {
  final w = size.width + _margin * 2, h = size.height + _margin * 2;
  final at = Float32List((_columns + 1) * 4);
  final uv = Float32List((_columns + 1) * 4);
  final colors = Int32List((_columns + 1) * 2);
  for (var i = 0; i <= _columns; i++) {
    final u = i / _columns;
    final v = u * 2 - 1;
    final x = v * w / 2;
    // A sheet that has been folded once keeps a wave in it.
    final y = -_margin + curl * v * v + bend * math.sin(v * 2.6);
    at
      ..[i * 4] = x
      ..[i * 4 + 1] = y
      ..[i * 4 + 2] = x
      ..[i * 4 + 3] = y + h;
    uv
      ..[i * 4] = u * w * ratio
      ..[i * 4 + 1] = 0
      ..[i * 4 + 2] = u * w * ratio
      ..[i * 4 + 3] = h * ratio;
    final slope = curl * 2 * v + bend * 2.6 * math.cos(v * 2.6);
    final light = (.95 - slope * .022 - shade).clamp(0.0, 1.0);
    final color = Color.from(
      alpha: alpha,
      red: light,
      green: light,
      blue: light,
    ).toARGB32();
    colors
      ..[i * 2] = color
      ..[i * 2 + 1] = color;
  }
  final mesh = ui.Vertices.raw(
    ui.VertexMode.triangles,
    at,
    textureCoordinates: uv,
    colors: colors,
    indices: _indices,
  );
  canvas
    ..save()
    ..translate(top.dx, top.dy)
    ..rotate(turn)
    ..drawVertices(
      mesh,
      BlendMode.modulate,
      Paint()
        ..shader = ui.ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          _identity,
          filterQuality: FilterQuality.medium,
        ),
    )
    ..restore();
  mesh.dispose();
}

final _identity = Matrix4.identity().storage;

/// One note's place in the wallet: how high it stands and whether it is in.
class Note {
  final stands = Sprung(0);
  final present = Sprung(0);
}

/// The month's money. A full wallet holds [count] notes and each is an equal
/// part of everything that came in; between two whole notes they close up, so
/// the top edge is always exactly what is left.
class Cash {
  static const count = 8;

  final notes = List.generate(count, (_) => Note());
  final owed = Sprung(0);

  /// The wallet giving under what lands in it.
  final give = Sprung(0);

  /// What is shown now and what it is on its way to, 0..1 of what came in.
  double shown = 0;
  double target = 0;

  /// Takes every note straight to where it belongs.
  void settle() {
    shown = target;
    _place();
    for (final note in notes) {
      note.stands.settle();
      note.present.settle();
    }
    owed.settle();
    give.settle();
  }

  void _place() {
    final many = (shown * count - .001).ceil().clamp(0, count);
    for (final (i, note) in notes.indexed) {
      final inside = i < many;
      note.present.to = inside ? 1 : 0;
      if (!inside) continue;
      note.stands.to = shown * (i + 1) / many;
      if (note.present.at < .02) note.stands.settle();
    }
  }

  /// [pace] is how much of a full wallet may change hands in a second.
  bool step(double dt, double pace) {
    final far = target - shown;
    shown = far.abs() <= pace * dt ? target : shown + pace * dt * far.sign;
    _place();
    var moving = shown != target;
    for (final note in notes) {
      final before = note.present.at;
      note.stands.step(dt, 20, .85);
      note.present.to == 1
          ? note.present.step(dt, 17, .74)
          : note.present.step(dt, 11);
      if (before < .94 && note.present.at >= .94) give.speed += 46;
      moving |= !note.stands.rests() || !note.present.rests(.004);
    }
    owed.step(dt, 15, .8);
    give.step(dt, 24, .5);
    return moving || !owed.rests() || !give.rests(.02);
  }

  void paint(
    Canvas canvas, {
    required Rect inside,
    required double ratio,

    /// How much of what is left was put away, 0..1 of what came in.
    required double saved,
  }) {
    final size = Size(inside.width - 20, inside.height * .8);
    final middle = inside.center.dx;
    final plain = _note(size, ratio, saved: false);
    final gold = saved > 0 ? _note(size, ratio, saved: true) : null;
    for (var i = count - 1; i >= 0; i--) {
      final note = notes[i];
      final here = note.present.at;
      if (here < .01 && note.present.to == 0) continue;
      final leaving = note.present.to == 0;
      final away = 1 - here;
      // Paper never stacks true.
      final odd = _odd[i % _odd.length];
      final mid = note.stands.at - shown / count / 2;
      // It comes and goes over the wallet, never over the figure above it.
      final above = (1 - note.stands.at) * inside.height + 26;
      _paintSheet(
        canvas,
        gold != null && mid < saved ? gold : plain,
        size,
        ratio,
        top: Offset(
          middle + odd.$1 + (leaving ? 16 * away : -6 * away),
          inside.bottom -
              note.stands.at * inside.height -
              away * math.min(leaving ? 62 : 78, above),
        ),
        turn: odd.$2 + away * (leaving ? .09 : -.05),
        curl: odd.$3 + away.clamp(0.0, 1.0) * 5,
        bend: odd.$4,
        shade: .012 * i,
        alpha: (here / .32).clamp(0.0, 1.0),
      );
    }
    if (owed.at > .002) {
      final slip = Size(104, inside.height + 26);
      _paintSheet(
        canvas,
        _receipt(slip, ratio),
        slip,
        ratio,
        top: Offset(middle - 14, inside.bottom - owed.at * inside.height),
        turn: -.028,
        curl: 1.5,
        bend: 1.2,
        alpha: 1,
      );
    }
  }

  // Across, turned, curled at the ends, waved.
  static const _odd = [
    (-1.5, .004, 1.6, .5),
    (2.5, -.007, .6, -1.1),
    (-3.0, .009, 2.2, .7),
    (1.0, -.003, 1.0, 1.2),
    (3.5, .006, 1.8, -.6),
    (-2.0, -.009, .4, .9),
    (0.5, .007, 2.4, -1.0),
    (-3.5, -.004, 1.2, .4),
  ];
}
