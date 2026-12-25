import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../main.dart' show homeReturnRevision;
import '../../dashboard/month_trail.dart';

/// The days as plates standing one behind another in true perspective.
///
/// Dragging left draws the far end towards you. A plate you have passed goes
/// down into the floor, and comes back up when you let go.
class Corridor extends StatefulWidget {
  const Corridor({
    super.key,
    required this.trail,
    required this.height,
    required this.onDay,
    required this.describe,
    this.setsSavingAside = false,
    this.showsSaving = false,
  });

  final List<DayClose> trail;
  final double height;
  final bool setsSavingAside;

  /// The saved part is the top of the plate, in the savings tone.
  final bool showsSaving;
  final ValueChanged<int?> onDay;
  final String Function(int index) describe;

  @override
  State<Corridor> createState() => _CorridorState();
}

/// One day, as fractions of the tallest.
typedef _Tall = ({double body, double saved});

class _CorridorState extends State<Corridor> with TickerProviderStateMixin {
  late final _deal = AnimationController(
    vsync: this,
    // Dealt in full once; coming back to it is brisker.
    duration: Duration(
      milliseconds: homeReturnRevision.value == 0 ? 1500 : 900,
    ),
  );
  late final _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: 1,
  );

  /// Where the camera stands, in days. Resting, it is at the last.
  late final _camera = AnimationController.unbounded(
    vsync: this,
    value: _last.toDouble(),
  );

  late List<_Tall> _to = _measure();
  late List<_Tall> _from = _to;
  int? _day;

  /// The drag before it is given its detents.
  double _finger = 0;

  int get _last => math.max(0, widget.trail.length - 1);

  List<_Tall> _measure() {
    final days = [
      for (final day in widget.trail)
        () {
          final saved = day.saved.clamp(0, math.max(0, day.kept)).toInt();
          return (
            body: widget.setsSavingAside ? day.kept - saved : day.kept,
            saved: widget.showsSaving ? saved : 0,
          );
        }(),
    ];
    final most = days.fold<int>(1, (m, d) => math.max(m, d.body.abs()));
    return [for (final d in days) (body: d.body / most, saved: d.saved / most)];
  }

  List<_Tall> _now() {
    if (_morph.value == 1) return _to;
    final t = Motion.curve.transform(_morph.value);
    return [
      for (var i = 0; i < _to.length; i++)
        () {
          final a = i < _from.length ? _from[i] : (body: 0.0, saved: 0.0);
          return (
            body: ui.lerpDouble(a.body, _to[i].body, t)!,
            saved: ui.lerpDouble(a.saved, _to[i].saved, t)!,
          );
        }(),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _deal.value = 1;
    } else if (_deal.isDismissed) {
      _deal.forward();
    }
  }

  @override
  void didUpdateWidget(Corridor old) {
    super.didUpdateWidget(old);
    if (old.trail.length != widget.trail.length) {
      _day = null;
      _camera.value = _last.toDouble();
    }
    final next = _measure();
    if (_same(next, _to)) return;
    _from = _now();
    _to = next;
    Motion.reduced(context) ? _morph.value = 1 : _morph.forward(from: 0);
  }

  static bool _same(List<_Tall> a, List<_Tall> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _deal.dispose();
    _morph.dispose();
    _camera.dispose();
    super.dispose();
  }

  void _hold(int day) {
    if (day == _day) return;
    _day = day;
    HapticFeedback.selectionClick();
    widget.onDay(day);
  }

  void _fly(double to, {double velocity = 0}) {
    if (Motion.reduced(context)) {
      _camera.value = to;
      return;
    }
    _camera.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 95, damping: 14.5),
        _camera.value,
        to,
        velocity,
        tolerance: const Tolerance(distance: .002, velocity: .01),
      ),
    );
  }

  void _dragBy(double dx) {
    // The whole month within one pull of a thumb, however many days it has.
    final perDay = math.min(30, 230 / math.max(1, _last));
    _finger = (_finger + dx / perDay).clamp(0.0, _last.toDouble());
    final day = _finger.round();
    // It dwells on each day and is quick between them, so a plate is never
    // left half way into the floor under a still finger.
    final off = (_finger - day) * 2;
    _camera.value = day + off * off * off / 2;
    _hold(day);
  }

  void _release([double velocity = 0]) {
    if (_day != null) {
      _day = null;
      widget.onDay(null);
    }
    _fly(_last.toDouble(), velocity: velocity);
  }

  void _tap(Offset at, Size size) {
    final hit = _Scene(size, _to.length).plateAt(at, _to, _camera.value);
    if (hit == null || hit == _day) return _release();
    _hold(hit);
    _fly(hit.toDouble());
  }

  /// A step for a screen reader: past the last day is back to today.
  void _step(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    if (next >= _last) return _release();
    _hold(next);
    _fly(next.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final shown = _day ?? _last;
    return Semantics(
      slider: true,
      value: widget.describe(shown),
      increasedValue: widget.describe(math.min(_last, shown + 1)),
      decreasedValue: widget.describe(math.max(0, shown - 1)),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: LayoutBuilder(
        builder: (context, space) {
          final size = Size(space.maxWidth, widget.height);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragStart: (_) {
              _finger = _camera.value.clamp(0.0, _last.toDouble());
              _dragBy(0);
            },
            onHorizontalDragUpdate: (d) => _dragBy(d.delta.dx),
            onHorizontalDragEnd: (d) =>
                _release((d.primaryVelocity ?? 0).clamp(-600, 600) / 60),
            onTapUp: (d) => _tap(d.localPosition, size),
            child: RepaintBoundary(
              child: CustomPaint(
                size: size,
                painter: _CorridorPainter(
                  deal: _deal,
                  camera: _camera,
                  morph: _morph,
                  tall: _now,
                  to: _to,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Where everything stands, and how it lands on the screen.
///
/// Plates face the eye, so each projects to a true rectangle: it only moves
/// towards the vanishing point and shrinks. The first plate's left edge and
/// the last one's right edge sit on the page's own gutters.
class _Scene {
  _Scene(this.size, this.count) {
    pitch = count < 2 ? .09 : math.min(.09, deepest / (count - 1));
    left = SpendWiseTheme.gutter;
    // Broad while there are few of them, so the first of the month is not a
    // sliver in an empty room.
    final few = 1 - math.min(1, (count - 1) / 14);
    right = left + size.width * (.42 + .2 * few);
    floor = size.height - 26;
    tallest = floor - size.height * .2;
    const far = 1 / (1 + deepest);
    eye = Offset(
      (size.width - SpendWiseTheme.gutter - right * far) / (1 - far),
      -size.height * .06,
    );
  }

  /// How far off the first day stands once there are days enough.
  static const deepest = 1.55;

  final Size size;
  final int count;
  late final double pitch, left, right, floor, tallest;
  late final Offset eye;

  static double scale(double z) => 1 / (1 + z);

  Offset at(double x, double y, double z) =>
      eye + (Offset(x, y) - eye) * scale(z);

  double heightOf(double body) => math.max(4, body.abs() * tallest);

  RRect face(double height, double z) {
    final s = scale(z);
    final a = at(left, floor - height, z);
    final b = at(right, floor, z);
    final r = Radius.circular(math.min(9, height / 2) * s);
    return RRect.fromLTRBAndCorners(
      a.dx,
      a.dy,
      b.dx,
      b.dy,
      topLeft: r,
      topRight: r,
    );
  }

  int? plateAt(Offset point, List<_Tall> tall, double camera) {
    for (var i = math.min(count - 1, camera.round()); i >= 0; i--) {
      final face = this.face(heightOf(tall[i].body), (camera - i) * pitch);
      if (face.outerRect.inflate(3).contains(point)) return i;
    }
    return null;
  }
}

class _CorridorPainter extends CustomPainter with GroundAware {
  _CorridorPainter({
    required this.deal,
    required this.camera,
    required this.morph,
    required this.tall,
    required this.to,
  }) : super(repaint: Listenable.merge([deal, camera, morph]));

  final Animation<double> deal;
  final Animation<double> camera;
  final Animation<double> morph;
  final List<_Tall> Function() tall;
  final List<_Tall> to;

  /// Of the pitch, how much is plate and not air.
  static const _thick = .5;

  @override
  void paint(Canvas canvas, Size size) {
    final days = tall();
    if (days.isEmpty) return;
    final scene = _Scene(size, days.length);
    final last = days.length - 1;
    final light = SpendWiseColors.ground.isLight;
    final bg = SpendWiseColors.bg;
    final stand = camera.value;
    final passed = math.min(stand, last.toDouble());

    final z = List.filled(days.length, 0.0);
    final up = List.filled(days.length, 0.0);
    for (var i = 0; i <= last; i++) {
      final behind = last == 0 ? 0.0 : (last - i) / last;
      final t = ((deal.value - behind * .42) / .58).clamp(0.0, 1.0);
      final away = stand - i;
      // A plate going down does it on the spot rather than under your chin.
      z[i] = away * scene.pitch * (away < 0 ? .35 : 1) + _off(t);
      final sunk = ((i - passed - .5) / .3).clamp(0.0, 1.0);
      up[i] = scene.heightOf(days[i].body) * (1 - sunk * sunk * (3 - 2 * sunk));
    }

    _shadows(canvas, scene, z, up, light);

    RRect? behind;
    for (var i = 0; i <= last; i++) {
      final near = z[i];
      if (up[i] < .5) continue;
      final depth = math.max(0.0, near);
      // Air: the plate you are at in full glaze, the next already less.
      final fog = depth / scene.pitch < 1
          ? ui.lerpDouble(1, .74, depth / scene.pitch)!
          : .1 + .64 * math.exp(-(depth - scene.pitch) * 1.35);
      // It comes out of the air at the far end, not from beyond the screen.
      final arriving = (1 - (near - _Scene.deepest) / .35).clamp(0.0, 1.0);
      final presence = fog * arriving;
      if (presence < .02) continue;
      final short = days[i].body < 0;
      final glaze = Color.lerp(
        bg,
        short ? SpendWiseColors.spend : SpendWiseColors.keep,
        presence,
      )!;

      final face = scene.face(up[i], near);
      final back = scene.face(up[i], near + scene.pitch * _thick);

      // What this plate keeps from the light on the one behind it.
      if (behind != null) {
        for (final spread in const [3.0, 6.0, 10.0]) {
          final cast = back.outerRect
              .translate(spread * .8, -spread * .4)
              .intersect(behind.outerRect);
          if (cast.isEmpty) continue;
          canvas.drawRRect(
            RRect.fromRectAndRadius(cast, back.trRadius),
            Paint()..color = Colors.black.withValues(alpha: light ? .06 : .13),
          );
        }
      }

      final saved = short ? 0.0 : days[i].saved / math.max(.001, days[i].body);
      if (saved > .004) {
        // The top of the plate is what was put away.
        final crown = Color.lerp(bg, SpendWiseColors.mine, presence)!;
        final part = math.min(1.0, saved);
        _edge(canvas, face, back, crown, light);
        _edge(canvas, face, back, glaze, light, from: part);
        _front(canvas, face, crown, light, presence);
        _front(canvas, face, glaze, light, presence, from: part);
      } else {
        _edge(canvas, face, back, glaze, light);
        _front(canvas, face, glaze, light, presence);
      }
      behind = face;
    }
  }

  /// How far a plate still has to come, [t] of the way through its deal. It
  /// stops hard, leans on the ones in front, and eases back.
  static double _off(double t) => t >= 1
      ? 0
      : 5 * math.pow(1 - t, 4) + .05 * math.sin(t * math.pi) * t * t * (1 - t);

  /// The thickness of a plate. Given [from], only the side of it, and only
  /// below that much of its height.
  void _edge(
    Canvas canvas,
    RRect face,
    RRect back,
    Color glaze,
    bool light, {
    double from = 0,
  }) {
    final shift = back.right - face.right;
    final steps = shift.abs().ceil().clamp(1, 8);
    final box = back.outerRect.expandToInclude(face.outerRect);
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        box.topRight - const Offset(8, 0),
        box.topRight + const Offset(1, 9),
        [
          Color.lerp(glaze, Colors.white, light ? .5 : .34)!,
          Color.lerp(glaze, Colors.black, light ? .3 : .46)!,
        ],
      );
    // The rounded shoulder is built up in layers, the flat side in one piece.
    for (var k = 0; from == 0 && k < steps; k++) {
      final layer = RRect.lerp(back, face, k / steps)!;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          layer.left,
          layer.top,
          layer.right,
          // A plate too low to have a side is all shoulder.
          math.min(
            layer.bottom,
            math.max(back.bottom, layer.top + layer.trRadiusY * 2),
          ),
          topLeft: layer.tlRadius,
          topRight: layer.trRadius,
        ),
        paint,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(face.right - 1, face.bottom)
        ..lineTo(face.right, face.bottom)
        ..lineTo(back.right, back.bottom)
        ..lineTo(
          back.right,
          back.top + math.max(back.trRadiusY, back.height * from),
        )
        ..lineTo(
          face.right - 1,
          face.top + math.max(face.trRadiusY, face.height * from),
        )
        ..close(),
      paint,
    );
  }

  void _front(
    Canvas canvas,
    RRect face,
    Color glaze,
    bool light,
    double presence, {
    double from = 0,
  }) {
    final part = from == 0
        ? face
        : RRect.fromLTRBR(
            face.left,
            face.top + face.height * from,
            face.right,
            face.bottom,
            Radius.zero,
          );
    canvas.drawRRect(
      part,
      Paint()
        ..shader = ui.Gradient.linear(
          face.outerRect.topLeft,
          face.outerRect.bottomRight,
          [
            Color.lerp(glaze, Colors.white, .2 * presence)!,
            glaze,
            Color.lerp(glaze, Colors.black, light ? .12 : .2)!,
          ],
          const [0, .45, 1],
        ),
    );
    if (from > 0) return;
    canvas.drawRRect(
      face.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Color.lerp(
          glaze,
          Colors.white,
          .45,
        )!.withValues(alpha: .7 * presence),
    );
  }

  /// Light comes over the left shoulder, so each plate lies along the floor as
  /// long as it is tall, and the month is there twice.
  void _shadows(
    Canvas canvas,
    _Scene scene,
    List<double> z,
    List<double> up,
    bool light,
  ) {
    final deep = scene.pitch * _thick;
    final points = Float32List(z.length * 12);
    final tones = Int32List(z.length * 6);
    var n = 0;
    void corner(Offset at, double strength) {
      points[n * 2] = at.dx;
      points[n * 2 + 1] = at.dy;
      tones[n++] = Colors.black.withValues(alpha: strength).toARGB32();
    }

    for (var i = 0; i < z.length; i++) {
      if (up[i] < .5 || z[i] > _Scene.deepest + .3) continue;
      final a = scene.at(scene.right, scene.floor, z[i]);
      final b = scene.at(scene.right, scene.floor, z[i] + deep);
      final s = _Scene.scale(z[i]);
      final long = math.min(up[i] * .5 * s, scene.size.width - 12 - a.dx);
      if (long <= 0) continue;
      final lean = Offset(long, long * .1);
      final strength = (light ? .3 : .62) * (.35 + .65 * s * s);
      corner(a, strength);
      corner(b, strength);
      corner(b + lean, 0);
      corner(a, strength);
      corner(b + lean, 0);
      corner(a + lean, 0);
    }
    if (n == 0) return;
    final shape = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(points, 0, n * 2),
      colors: Int32List.sublistView(tones, 0, n),
    );
    canvas.drawVertices(shape, BlendMode.dst, Paint());
    shape.dispose();
  }

  /// What the tests read, since a picture has no text.
  @override
  String toString() =>
      'Corridor(${to.map((t) => t.body.toStringAsFixed(3)).join(' ')}; '
      'camera: ${camera.value.toStringAsFixed(3)}, '
      'deal: ${deal.value.toStringAsFixed(3)})';

  @override
  bool shouldRepaint(_CorridorPainter old) =>
      groundMoved(old) || !identical(old.to, to);
}
