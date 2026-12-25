import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';

/// The lacquer shader, loaded once for the life of the app.
abstract final class FlowShader {
  static final ready = ValueNotifier<ui.FragmentProgram?>(null);

  /// True on a phone that cannot run it: plain bands are then the picture.
  static final failed = ValueNotifier(false);
  static bool _asked = false;

  static void load() {
    if (_asked) return;
    _asked = true;
    ui.FragmentProgram.fromAsset('shaders/flow_ribbon.frag').then<void>(
      (program) => ready.value = program,
      onError: (_) => failed.value = true,
    );
  }
}

/// A value with weight: critically damped, so it lands and does not wobble.
class Weighted {
  Weighted(this.value) : target = value;

  double value;
  double target;
  double speed = 0;

  void step(double dt, double rate) {
    speed += (rate * rate * (target - value) - 2 * rate * speed) * dt;
    value += speed * dt;
  }

  bool get still => (target - value).abs() < .0005 && speed.abs() < .005;

  void settle() {
    value = target;
    speed = 0;
  }
}

/// One share of the money and where it goes. Sizes are shares of the most
/// that came in or went out over the period.
typedef Share = ({
  double size,

  /// How much of its way it has grown, 0..1.
  double reach,
  double presence,
  Color tone,
});

/// Where everything stands on the picture. The shares keep their places all
/// period long, so a branch is always found where it was.
class FlowPlan {
  FlowPlan({
    required this.width,
    required List<double> widest,
    required double row,
    required int apart,
    bool drawn = false,
  }) : trunk = math.min(158, width * .37) {
    var y = top + 24;
    for (final (i, share) in widest.indexed) {
      final tall = math.max(row, share * trunk + 18);
      if (i == apart && i > 0) y += 12;
      // The first leaves only once the whole has been seen whole.
      if (i == 0) y = math.max(y, top + 60 + bend + share * trunk - tall / 2);
      slots.add(y + tall / 2);
      y += tall;
    }
    // Money drawn up from the foot needs a run at its first bend too.
    foot = math.max(y + (drawn ? 58 : 14), top + 210);
  }

  static const top = 4.0;
  static const left = SpendWiseTheme.gutter;
  static const mark = 30.0;

  /// The inside of every bend.
  static const bend = 22.0;

  final double width;

  /// How wide everything is, drawn as one band.
  final double trunk;
  final slots = <double>[];
  late final double foot;

  double get markLeft => left + trunk + 44;
  double get labelLeft => markLeft + mark + 8;

  double _wide(double share) =>
      // Next to nothing is still a thread.
      math.max(share * trunk, math.min(2.4, share * trunk * 6));

  /// The bands these shares make, lowest first. What came in runs down from
  /// the top; what it did not cover is drawn up from the foot.
  List<Band> bands({
    required double received,
    required double saved,
    required List<Share> shares,
    required double keptPresence,
    required double head,
  }) {
    final gone = shares.fold(0.0, (sum, share) => sum + share.size);
    final kept = received - gone;
    final down = <({int i, double wide, double y})>[];
    final up = <({int i, double wide, double y})>[];
    var covered = kept >= 0 ? double.infinity : received;
    for (final (i, share) in shares.indexed) {
      if (share.size <= 1e-5) continue;
      final paid = math.min(share.size, math.max(0.0, covered));
      covered -= paid;
      final wide = _wide(share.size);
      final above = wide * paid / share.size;
      if (above > .1) {
        down.add((i: i, wide: above, y: slots[i] - (wide - above) / 2));
      }
      if (wide - above > .1) {
        up.add((i: i, wide: wide - above, y: slots[i] + above / 2));
      }
    }

    final bands = <Band>[];
    final keptWide = kept > 0 ? _wide(kept) : 0.0;
    final whole = keptWide + down.fold(0.0, (sum, part) => sum + part.wide);
    var right = left + whole;
    var parts = double.negativeInfinity;
    Band turned(
      ({int i, double wide, double y}) part, {
      required bool falls,
      required double x,
      required bool edge,
    }) {
      final share = shares[part.i];
      final from = falls ? top : foot;
      final y = part.y;
      final half = part.wide / 2;
      final radius = math.max(
        half + 2,
        [bend + half, markLeft - 16 - x, (y - from).abs() - 8].reduce(math.min),
      );
      final turn = (y - from).abs() - radius;
      final end = markLeft - 4;
      return Band(
        x: x,
        half: half,
        falls: falls,
        y: y,
        from: from,
        radius: radius,
        length: turn + radius * math.pi / 2 + end - x - radius,
        share: share,
        index: part.i,
        head: head,
        edge: edge,
        parts: turn,
      );
    }

    for (final (n, part) in down.indexed) {
      final band = turned(
        part,
        falls: true,
        x: right - part.wide / 2,
        edge: kept <= 0 && n == down.length - 1,
      )..farParts = parts;
      parts = band.parts;
      right -= part.wide;
      bands.add(band);
    }
    if (keptWide > 0) {
      Band straight(double x, double wide, Color tone) => Band(
        x: x,
        half: wide / 2,
        falls: true,
        y: 1e4,
        from: top,
        radius: 10,
        length: foot - top,
        share: (size: 0, reach: 1, presence: keptPresence, tone: tone),
        index: null,
        head: head,
        edge: true,
        parts: 1e6,
      )..farParts = parts;
      final aside = keptWide * (saved / math.max(kept, 1e-6)).clamp(0.0, 1.0);
      if (aside > .5) {
        // Still yours, put away: a stripe inside what is left.
        final from = parts.isFinite ? parts : 60.0;
        bands.add(
          straight(right - aside / 2, aside, SpendWiseColors.mine)
            ..parts = from
            ..edge = false,
        );
        parts = from;
      }
      bands.add(
        straight(
          left + (keptWide - aside) / 2,
          keptWide - aside,
          SpendWiseColors.keep,
        )..farParts = parts,
      );
    }
    for (final band in bands) {
      band
        ..trunkX = left + whole / 2
        ..trunkHalf = whole / 2;
    }

    // Drawn up from the foot, the lowest is the one that leaves first.
    final rise = up.fold(0.0, (sum, part) => sum + part.wide);
    right = left + rise;
    parts = double.negativeInfinity;
    for (final (n, part) in up.reversed.indexed) {
      final band =
          turned(
              part,
              falls: false,
              x: right - part.wide / 2,
              edge: n == up.length - 1,
            )
            ..farParts = parts
            ..trunkX = left + rise / 2
            ..trunkHalf = rise / 2;
      parts = band.parts;
      right -= part.wide;
      // Nothing is left, so these follow straight on from the ones above.
      bands.insert(down.length, band);
    }
    return bands.reversed.toList();
  }
}

/// One band of lacquer: down (or up), round, and across to its mark.
class Band {
  Band({
    required this.x,
    required this.half,
    required this.falls,
    required this.y,
    required this.from,
    required this.radius,
    required this.length,
    required this.share,
    required this.index,
    required double head,
    required this.edge,
    required this.parts,
  }) : seen = math.min(
         head,
         // It grows from where it parts: up to there it is still the trunk.
         index == null ? length : parts + (length - parts) * share.reach,
       );

  final double x, half, y, from, radius, length, seen;
  final bool falls;
  final Share share;

  /// Which share it is, or null for what is left.
  final int? index;

  /// Whether its near side is the outside of the trunk.
  bool edge;

  /// How far along it comes away from the bands on either side of it.
  double parts;
  double farParts = double.negativeInfinity;
  double trunkX = 0, trunkHalf = 0;
}

/// Most bands there can be: five shares, one of them half covered, and what
/// is left in two.
const _most = 7;

void paintBands(
  Canvas canvas,
  Size size, {
  required ui.FragmentShader? shader,
  required List<Band> bands,
  required double glow,
  required double glowing,
  required double pixel,
}) {
  if (shader == null) return _paintPlain(canvas, bands);
  var i = 0;
  void set(double value) => shader.setFloat(i++, value);
  void tint(Color c) {
    set(c.r * c.r);
    set(c.g * c.g);
    set(c.b * c.b);
  }

  set(pixel);
  set(SpendWiseColors.ground.isLight ? 1 : 0);
  set(glow);
  set(glowing);
  tint(SpendWiseColors.bg);
  tint(SpendWiseColors.keep);
  tint(SpendWiseColors.spend);
  for (var n = 0; n < _most; n++) {
    if (n >= bands.length) {
      for (var j = 0; j < 16; j++) {
        set(0);
      }
      continue;
    }
    final band = bands[n];
    set(band.x);
    set(band.half);
    set(band.falls ? 1 : -1);
    set(band.y);
    set(-(band.y - band.from).abs());
    set(band.radius);
    set(band.seen);
    set(band.share.presence);
    tint(band.share.tone);
    set(band.edge ? 1 : 0);
    set(band.trunkX);
    set(band.trunkHalf);
    set(math.max(band.farParts, -1e4));
    set(band.parts);
  }
  canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
}

/// The same bands in flat colour, for a phone that cannot run the shader.
void _paintPlain(Canvas canvas, List<Band> bands) {
  for (final band in bands) {
    if (band.half <= 0 || band.seen <= 0) continue;
    final way = band.falls ? 1.0 : -1.0;
    final path = Path()..moveTo(band.x, band.from);
    if (band.index == null) {
      path.lineTo(band.x, band.from + band.length);
    } else {
      path
        ..lineTo(band.x, band.y - way * band.radius)
        ..arcToPoint(
          Offset(band.x + band.radius, band.y),
          radius: Radius.circular(band.radius),
          clockwise: !band.falls,
        )
        ..relativeLineTo(
          band.length -
              (band.y - band.from).abs() +
              band.radius * (1 - math.pi / 2),
          0,
        );
    }
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, band.seen),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = band.half * 2
        ..color = Color.lerp(
          SpendWiseColors.bg,
          band.share.tone,
          band.share.presence,
        )!,
    );
  }
}
