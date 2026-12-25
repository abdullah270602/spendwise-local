import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';

/// The glaze shader, loaded once for the life of the app.
abstract final class PoolShader {
  static final ready = ValueNotifier<ui.FragmentProgram?>(null);

  /// True on a phone that cannot run it: the plain basin is then the picture.
  static final failed = ValueNotifier(false);
  static bool _asked = false;

  static void load() {
    if (_asked) return;
    _asked = true;
    ui.FragmentProgram.fromAsset('shaders/pool_basin.frag').then<void>(
      (program) => ready.value = program,
      onError: (_) => failed.value = true,
    );
  }
}

/// The clay everything is cut from.
Color get poolClay => SpendWiseColors.ground.isLight
    ? Color.lerp(SpendWiseColors.surfaceRaised, SpendWiseColors.bg, .35)!
    : Color.lerp(SpendWiseColors.surfaceRaised, SpendWiseColors.fg, .085)!;

/// How a body of glaze moves: three standing waves, each a damped spring,
/// pushed by whatever moves the basin or changes what is in it.
///
/// Amplitudes are in the basin's own units, where its half width is about 1.
class Slosh {
  final _at = List.filled(4, 0.0);
  final _speed = List.filled(4, 0.0);

  // A wider wave is a slower one; the short ones die first.
  static const _rate = [8.5, 10.5, 15.0, 19.0];
  static const _loss = [1.9, 2.3, 3.6, 5.5];
  static const _most = .11;

  /// Ripples from one point: where, how high, how far along.
  double dropX = 0, dropZ = 0, dropHeight = 0, dropPhase = 0;

  double get across => _soft(_at[0]);
  double get along => _soft(_at[1]);
  double get ring => _soft(_at[2]);
  double get second => _soft(_at[3]) * .5;

  static double _soft(double x) => _most * x / (_most + x.abs());

  void push({double across = 0, double along = 0, double ring = 0}) {
    _speed[0] += across;
    _speed[3] += across * .5;
    _speed[1] += along;
    _speed[2] += ring;
  }

  void drop(double x, double z, double height) {
    dropX = x;
    dropZ = z;
    dropHeight = math.max(dropHeight, height);
  }

  void step(double dt) {
    for (var i = 0; i < 4; i++) {
      _speed[i] +=
          (-_rate[i] * _rate[i] * _at[i] - 2 * _loss[i] * _speed[i]) * dt;
      _at[i] += _speed[i] * dt;
    }
    dropHeight *= math.exp(-3.4 * dt);
    dropPhase += 17 * dt;
  }

  bool get calm =>
      dropHeight < .0004 &&
      _at.every((x) => x.abs() < .0008) &&
      _speed.every((v) => v.abs() < .008);

  void still() {
    _at.fillRange(0, 4, 0);
    _speed.fillRange(0, 4, 0);
    dropHeight = 0;
  }
}

/// A level with weight: a spring that can be stiff under a finger and slow
/// when let go. Below zero is money owed.
class Level {
  Level(this.value) : target = value;

  double value;
  double target;
  double speed = 0;

  void step(double dt, double rate) {
    speed += (rate * rate * (target - value) - 2 * rate * speed) * dt;
    value += speed * dt;
  }

  bool get still => (target - value).abs() < .0004 && speed.abs() < .004;

  void settle() {
    value = target;
    speed = 0;
  }
}

/// Runs [step] in small fixed steps while it returns true, then stops.
class PoolClock extends ChangeNotifier {
  PoolClock(TickerProvider vsync, this.step) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Advances by the given seconds; false once nothing is moving.
  final bool Function(double dt) step;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  void wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void redraw() => notifyListeners();

  void _tick(Duration now) {
    // A dropped frame slows the glaze; it never throws it.
    var left = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    var moving = true;
    while (left > 0 && moving) {
      final dt = math.min(left, 1 / 240);
      moving = step(dt);
      left -= dt;
    }
    if (!moving) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// The shape of one basin and how it is looked at.
class BasinForm {
  const BasinForm({
    required this.centre,
    required this.scale,
    required this.halfWidth,
    required this.halfLength,
    required this.corner,
    required this.depth,
    required this.elevation,
    this.perspective = 0,
    this.wall = slab,
    this.lip = .045,
    this.foot = 0,
  });

  /// A wall with no outside: the well is cut into something larger.
  static const slab = 1000.0;

  final Offset centre;
  final double scale;
  final double halfWidth, halfLength, corner, depth;
  final double elevation, perspective;
  final double wall, lip, foot;

  /// Where a point of the basin falls on the canvas.
  Offset project(double x, double y, double z) {
    final s = math.sin(elevation), c = math.cos(elevation);
    final near = 1 / (1 + perspective * (-y * s - z * c));
    return centre + Offset(x, -(y * c - z * s)) * scale * near;
  }
}

/// Paints one basin. [amount] and [saved] are shares of a full one; an
/// [amount] below zero is drawn in the colour of money gone.
void paintBasin(
  Canvas canvas,
  Rect area, {
  required ui.FragmentShader? shader,
  required BasinForm form,
  required double amount,
  required Color tone,
  required Color clay,
  required ui.Image tide,
  double saved = 0,
  Slosh? slosh,
  double streamX = 0,
  double streamTop = 0,
  double streamFoot = 0,
  double streamWidth = 0,
  double days = 0,
  double daysSoFar = 0,
  double mark = 0,
  double markStrength = 0,
  double pixel = 1 / 3,
}) {
  final glaze = amount < 0 ? SpendWiseColors.spend : tone;
  final level = amount.abs().clamp(0.0, 1.0);
  if (shader == null) {
    return _paintPlain(canvas, form, level, glaze, clay);
  }
  // A wave never climbs out of the basin or digs below its floor.
  final room = math.min(1.0, (math.min(level, 1.02 - level) * form.depth) / .1);
  var i = 0;
  void set(double value) => shader.setFloat(i++, value);
  void tint(Color c) {
    // The shader works in a squared space, near enough to light.
    set(c.r * c.r);
    set(c.g * c.g);
    set(c.b * c.b);
  }

  set(form.centre.dx);
  set(form.centre.dy);
  set(form.scale);
  set(pixel / form.scale);
  set(math.sin(form.elevation));
  set(math.cos(form.elevation));
  set(form.perspective);
  set(form.halfWidth);
  set(form.halfLength);
  set(form.corner);
  set(form.depth);
  set(form.wall);
  set(form.lip);
  set(form.foot);
  set(level);
  set(math.min(saved, level));
  set((slosh?.across ?? 0) * room);
  set((slosh?.along ?? 0) * room);
  set((slosh?.ring ?? 0) * room);
  set((slosh?.second ?? 0) * room);
  set(slosh?.dropX ?? 0);
  set(slosh?.dropZ ?? 0);
  set((slosh?.dropHeight ?? 0) * room);
  set(slosh?.dropPhase ?? 0);
  set(streamX);
  set(streamTop);
  set(streamFoot);
  set(streamWidth);
  set(days);
  set(daysSoFar);
  set(mark);
  set(markStrength);
  set(SpendWiseColors.ground.isLight ? 1 : 0);
  tint(clay);
  tint(glaze);
  tint(SpendWiseColors.mine);
  shader.setImageSampler(0, tide, filterQuality: FilterQuality.low);
  canvas.drawRect(area, Paint()..shader = shader);
}

/// The same basin in flat colour, for the moment before the shader is ready.
void _paintPlain(
  Canvas canvas,
  BasinForm form,
  double level,
  Color glaze,
  Color clay,
) {
  RRect ring(double y, double grow) {
    final left = form.project(-form.halfWidth - grow, y, 0);
    final right = form.project(form.halfWidth + grow, y, 0);
    final back = form.project(0, y, -form.halfLength - grow);
    final front = form.project(0, y, form.halfLength + grow);
    return RRect.fromRectAndRadius(
      Rect.fromLTRB(left.dx, back.dy, right.dx, front.dy),
      Radius.elliptical(
        (form.corner + grow) * form.scale,
        (form.corner + grow) * form.scale * math.sin(form.elevation),
      ),
    );
  }

  final paint = Paint()..isAntiAlias = true;
  if (form.wall < BasinForm.slab) {
    final rim = ring(0, form.wall), foot = ring(-form.depth, form.wall * .4);
    final body = Path()
      ..addRRect(foot)
      ..addPolygon([
        rim.outerRect.centerLeft,
        rim.outerRect.centerRight,
        foot.outerRect.centerRight,
        foot.outerRect.centerLeft,
      ], true);
    canvas
      ..drawPath(
        body,
        paint..color = Color.lerp(clay, const Color(0xFF000000), .2)!,
      )
      ..drawRRect(rim, paint..color = clay);
  }
  canvas
    ..save()
    ..clipRRect(ring(0, 0))
    ..drawPaint(paint..color = Color.lerp(clay, const Color(0xFF000000), .3)!);
  if (level > 0) {
    canvas.drawRRect(
      ring(-form.depth * (1 - level * .92), 0),
      paint..color = glaze,
    );
  }
  canvas.restore();
}

/// The inner wall with nothing written on it.
final ui.Image bareWall = tideWall(const [], const Color(0x00000000));

/// The history of a basin as its inner wall keeps it: a line at every height
/// the glaze has stood at, and the film it left below. [levels] run oldest to
/// newest, as shares of a full basin.
ui.Image tideWall(List<double> levels, Color tone) {
  const tall = 512.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  double y(double level) => tall * (1 - level.clamp(0.0, 1.0) * .92);
  if (levels.isNotEmpty) {
    final most = levels.reduce(math.max);
    canvas.drawRect(
      Rect.fromLTRB(0, y(most), 4, tall),
      Paint()..color = tone.withValues(alpha: .10),
    );
    for (var i = 0; i < levels.length; i++) {
      final recent = levels.length == 1 ? 1.0 : i / (levels.length - 1);
      final top = y(levels[i]);
      canvas
        ..drawRect(
          Rect.fromLTRB(0, top, 4, top + 26),
          Paint()
            ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, top + 26), [
              tone.withValues(alpha: .10 + .10 * recent),
              tone.withValues(alpha: 0),
            ]),
        )
        ..drawRect(
          Rect.fromLTRB(0, top, 4, top + 3.6),
          Paint()..color = tone.withValues(alpha: .22 + .5 * recent),
        );
    }
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(4, tall.toInt());
  picture.dispose();
  return image;
}
