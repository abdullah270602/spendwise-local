import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';

/// The leather shader, loaded once. Until it is, and on a phone that cannot
/// run it, the leather is smooth.
abstract final class LeatherShader {
  static final ready = ValueNotifier<ui.FragmentProgram?>(null);
  static bool _asked = false;

  static void load() {
    if (_asked) return;
    _asked = true;
    ui.FragmentProgram.fromAsset('shaders/wallet_leather.frag')
        .then<void>((program) => ready.value = program, onError: (_) {});
  }
}

/// What is printed on leather or on a card. Both are dark on either ground.
Color get walletInk => Ground.graphite.fg;
Color get walletInkDim =>
    Color.lerp(Ground.graphite.dim, Ground.graphite.fg, .45)!;

/// Money gone, as it reads on something dark.
Color get walletGone => SpendWiseColors.palette.spend;

Color get walletLeather => SpendWiseColors.ground.isLight
    ? Color.lerp(Ground.graphite.raised, Ground.graphite.fg, .10)!
    : Color.lerp(Ground.graphite.raised, Ground.graphite.fg, .125)!;

/// The other leather: the colour of money put away, tanned.
Color get savingsLeather {
  final hsl = HSLColor.fromColor(SpendWiseColors.palette.mine);
  final hue = hsl.hue > 30 && hsl.hue < 60 ? 27.0 : hsl.hue;
  return hsl
      .withHue(hue)
      .withSaturation(math.min(hsl.saturation, .46))
      .withLightness(.31)
      .toColor();
}

/// A panel of leather: how it is cut.
@immutable
class Cut {
  const Cut(
    this.size, {
    this.top = 16,
    this.foot = 26,
    this.dip = 0,
    this.thread = 11,
  });

  final Size size;
  final double top;
  final double foot;

  /// How far the lip falls between its shoulders.
  final double dip;

  /// How far in from the edge the stitching runs; 0 for none.
  final double thread;

  double lip(double x) {
    final u = x / size.width * 2 - 1;
    return dip * (1 - u * u);
  }

  /// The edge, or a line running [inset] inside it. It starts at the left
  /// shoulder, so the lip is drawn first.
  Path outline([double inset = 0]) {
    final w = size.width, h = size.height;
    final rt = math.max(1.0, top - inset), rf = math.max(1.0, foot - inset);
    final a = inset + rt, b = w - a;
    final ya = lip(a) + inset;
    final slope = 4 * dip / w * (1 - 2 * a / w);
    return Path()
      ..moveTo(a, ya)
      ..quadraticBezierTo(w / 2, ya + slope * (w / 2 - a), b, ya)
      ..arcToPoint(Offset(w - inset, ya + rt), radius: Radius.circular(rt))
      ..lineTo(w - inset, h - inset - rf)
      ..arcToPoint(
        Offset(w - inset - rf, h - inset),
        radius: Radius.circular(rf),
      )
      ..lineTo(inset + rf, h - inset)
      ..arcToPoint(Offset(inset, h - inset - rf), radius: Radius.circular(rf))
      ..lineTo(inset, ya + rt)
      ..arcToPoint(Offset(a, ya), radius: Radius.circular(rt))
      ..close();
  }

  @override
  bool operator ==(Object other) =>
      other is Cut &&
      other.size == size &&
      other.top == top &&
      other.foot == foot &&
      other.dip == dip &&
      other.thread == thread;

  @override
  int get hashCode => Object.hash(size, top, foot, dip, thread);
}

/// Pictures that never change once made. Drawing leather is dear, drawing a
/// picture of it is not.
abstract final class Baked {
  static final _kept = <Object, ui.Image>{};
  static const _most = 14;

  static ui.Image of(
    Object key,
    Size size,
    double ratio,
    void Function(Canvas canvas) draw,
  ) {
    final whole = (
      key,
      size,
      ratio,
      SpendWiseColors.stamp,
      LeatherShader.ready.value == null,
    );
    final found = _kept.remove(whole);
    if (found != null) return _kept[whole] = found;
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(ratio));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (size.width * ratio).ceil(),
      (size.height * ratio).ceil(),
    );
    picture.dispose();
    if (_kept.length >= _most) _kept.remove(_kept.keys.first)!.dispose();
    return _kept[whole] = image;
  }
}

/// Room round a baked panel for the shadow it throws.
const leatherMargin = 24.0;

/// Draws a leather panel with its top left corner at [at]. [trim] is drawn on
/// it before it is kept, so [key] has to say what [trim] would.
void paintLeather(
  Canvas canvas,
  Offset at,
  Cut cut, {
  required Color color,
  required double ratio,
  Object? key,
  bool shadow = true,
  double grain = .62,
  void Function(Canvas canvas)? trim,
}) {
  final size = Size(
    cut.size.width + leatherMargin * 2,
    cut.size.height + leatherMargin * 2,
  );
  final image = Baked.of((cut, color, key, shadow, grain), size, ratio, (c) {
    c.translate(leatherMargin, leatherMargin);
    final light = SpendWiseColors.ground.isLight;
    final edge = cut.outline();
    if (shadow) {
      // The lip stands off whatever is in the pocket.
      c.drawPath(
        cut.outline(5).shift(const Offset(1, -8)),
        Paint()
          ..color = Colors.black.withValues(alpha: .5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      final box = Offset.zero & cut.size;
      final under = RRect.fromRectAndRadius(
        Rect.fromLTRB(9, box.bottom - 60, box.right - 9, box.bottom + 5),
        Radius.circular(cut.foot),
      );
      c.drawRRect(
        under,
        Paint()
          ..color = Colors.black.withValues(alpha: light ? .34 : .55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }
    final program = LeatherShader.ready.value;
    if (program == null) {
      c.drawPath(
        edge,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, cut.size.height),
            [Color.lerp(color, Colors.white, .05)!, color.darker(.22)],
          ),
      );
    } else {
      final shader = program.fragmentShader();
      final values = [
        cut.size.width, cut.size.height, //
        cut.top, cut.foot, cut.dip, cut.thread,
        grain, 3.1,
        light ? 1.0 : 0.0,
        color.r, color.g, color.b,
      ];
      for (final (i, value) in values.indexed) {
        shader.setFloat(i, value);
      }
      c.drawRect((Offset.zero & cut.size).inflate(1), Paint()..shader = shader);
      shader.dispose();
    }
    // The turned edge catches the light along the lip and loses it below.
    c.drawPath(
      cut.outline(.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(cut.size.width * .25, cut.size.height),
          [
            Colors.white.withValues(alpha: light ? .30 : .26),
            Colors.white.withValues(alpha: .05),
          ],
        ),
    );
    trim?.call(c);
  });
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    (at - const Offset(leatherMargin, leatherMargin)) &
        Size(image.width / ratio, image.height / ratio),
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// Sews along [path]: a hole at each end, and thread that stands proud.
/// [from] leaves out that much of the start.
void sew(Canvas canvas, Path path, Color thread, {double from = 0}) {
  const long = 4.6, gap = 3.0;
  final hole = Paint()..color = Colors.black.withValues(alpha: .5);
  for (final metric in path.computeMetrics()) {
    final count = ((metric.length - from) / (long + gap)).floor();
    if (count <= 0) continue;
    final pitch = (metric.length - from) / count;
    for (var i = 0; i < count; i++) {
      final start = from + pitch * i + gap / 2;
      final a = metric.getTangentForOffset(start);
      final b = metric.getTangentForOffset(start + long);
      if (a == null || b == null) continue;
      canvas
        ..drawCircle(a.position, .95, hole)
        ..drawCircle(b.position, .95, hole);
      stitch(canvas, a.position, b.position, thread);
    }
  }
}

void stitch(Canvas canvas, Offset a, Offset b, Color thread, [double w = 1.3]) {
  canvas
    ..drawLine(
      a + const Offset(.4, .9),
      b + const Offset(.4, .9),
      Paint()
        ..color = Colors.black.withValues(alpha: .45 * thread.a)
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round,
    )
    ..drawLine(
      a,
      b,
      Paint()
        ..color = thread
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round,
    );
}

extension Shaded on Color {
  Color darker(double by) => Color.lerp(this, Colors.black, by)!;
}

/// A value on a spring.
class Sprung {
  Sprung(this.at) : to = at;

  double at;
  double to;
  double speed = 0;

  /// [rate] is how quick it is; [damping] 1 stops dead, less carries past.
  void step(double dt, double rate, [double damping = 1]) {
    // Small enough steps that a dropped frame cannot make it ring.
    final parts = (dt * rate / .2).ceil().clamp(1, 12);
    final h = dt / parts;
    for (var i = 0; i < parts; i++) {
      speed += (rate * rate * (to - at) - 2 * damping * rate * speed) * h;
      at += speed * h;
    }
  }

  bool rests([double near = .001]) =>
      (to - at).abs() < near && speed.abs() < near * 12;

  void settle() {
    at = to;
    speed = 0;
  }
}

/// A ticker that runs only while something is moving.
class Mover extends ChangeNotifier {
  Mover(TickerProvider vsync, this.step) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Moves everything on by this many seconds; false once it is all at rest.
  final bool Function(double dt) step;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  void wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    if (!step(dt)) _ticker.stop();
    notifyListeners();
  }

  void redraw() => notifyListeners();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// A figure stamped into the leather, under what it is called.
class Stamped extends StatelessWidget {
  const Stamped(
    this.label,
    this.figure, {
    super.key,
    this.align = CrossAxisAlignment.start,
  });

  final String label;
  final Widget figure;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: align,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: SpendWiseType.eyebrow.copyWith(color: walletInkDim)),
      const SizedBox(height: 1),
      FittedBox(fit: BoxFit.scaleDown, child: figure),
    ],
  );
}
