import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// One day on the ring, as fractions of the tallest.
@immutable
class Slab {
  const Slab(this.body, this.saved);

  static const none = Slab(0, 0);

  /// What was still yours that evening. Below zero is drawn as tall as it is
  /// short, in the colour of money gone.
  final double body;

  /// The part of [body] that was put away: a cap of the savings colour.
  final double saved;

  static Slab lerp(Slab a, Slab b, double t) =>
      Slab(a.body + (b.body - a.body) * t, a.saved + (b.saved - a.saved) * t);

  @override
  bool operator ==(Object other) =>
      other is Slab && other.body == body && other.saved == saved;

  @override
  int get hashCode => Object.hash(body, saved);
}

/// The ring in space and the eye looking at it.
///
/// The ring has a radius of one and lies on the floor, y up, z towards the
/// viewer. Everything is sized so that the tallest slab clears the picture's
/// edges wherever the ring is turned to.
class RingView {
  RingView(this.size, this.slots) {
    final (:left, :top, :bottom) = _reach;
    _focal = math.min(
      (size.width / 2 - _edge) / left,
      (size.height - _air) / (bottom - top),
    );
    _middle = Offset(
      size.width / 2,
      (size.height - (bottom - top) * _focal) / 2 - top * _focal,
    );
  }

  /// How far the ring reaches at a focal length of one, wherever it is turned.
  static final _reach = () {
    var left = 0.0, top = 0.0, bottom = 0.0;
    for (var i = 0; i <= 90; i++) {
      final a = math.pi * i / 90;
      final sin = math.sin(a), cos = math.cos(a);
      const r = plinthOut + .02, s = 1 + depth;
      final (foot, low) = _flat(sin * r, 0, cos * r);
      final (head, high) = _flat(sin * s, plinth + tallest, cos * s);
      left = math.max(left, math.max(foot, head));
      top = math.min(top, high);
      bottom = math.max(bottom, low);
    }
    return (left: left, top: top, bottom: bottom);
  }();

  /// The height a ring as wide as [width] needs.
  static double heightFor(double width) =>
      (width / 2 - _edge) / _reach.left * (_reach.bottom - _reach.top) + _air;

  static const _air = 12.0;
  static const _edge = 14.0;
  static const _eye = 2.75;
  static const _pitch = .44;
  static final _sin = math.sin(_pitch);
  static final _cos = math.cos(_pitch);

  static const plinth = .05;
  static const plinthIn = .87;
  static const plinthOut = 1.14;
  static const tallest = .66;
  static const blank = .035;

  /// Half of a slab's thickness, front to back.
  static const depth = .045;

  /// How far the day at the front stands forward of the others.
  static const forward = .055;

  final Size size;
  final int slots;
  late final double _focal;
  late final Offset _middle;

  double get step => 2 * math.pi / slots;
  double get half => math.min(step * .41, .13);

  static (double, double) _flat(double x, double y, double z) {
    final s = 1 / (_eye - y * _sin - z * _cos);
    return (x * s, (z * _sin - y * _cos) * s);
  }

  Offset project(double x, double y, double z) {
    final (sx, sy) = _flat(x, y, z);
    return Offset(_middle.dx + sx * _focal, _middle.dy + sy * _focal);
  }

  /// How tall a slab of [body] stands above the plinth.
  static double height(double body) => math.max(blank, body.abs() * tallest);

  /// The day whose slab is under [at], nearest first.
  int? dayAt(Offset at, double front, List<Slab> days) {
    final order = [for (var i = 0; i < days.length; i++) i]
      ..sort((a, b) => (a - front).abs().compareTo((b - front).abs()));
    for (final i in order) {
      final a = (i - front) * step;
      final sin = math.sin(a), cos = math.cos(a);
      final foot = project(sin, plinth, cos);
      final head = project(sin, plinth + height(days[i].body), cos);
      final wide =
          (project(sin + cos * half, plinth, cos - sin * half).dx - foot.dx)
              .abs();
      if ((at.dx - foot.dx).abs() <= wide + 3 &&
          at.dy >= head.dy - 6 &&
          at.dy <= foot.dy + 10) {
        return i;
      }
    }
    return null;
  }

  /// How far a finger travels to turn the ring by one day.
  double get travel =>
      math.min(96, project(step, 0, 1).dx - project(0, 0, 1).dx);
}

/// Triangles waiting to be drawn, kept between frames.
class RingMesh {
  final _at = Float32List(2 * 12000);
  final _ink = Int32List(12000);
  final _tri = Uint16List(3 * 20000);
  int _points = 0, _corners = 0;

  int add(Offset at, int ink) {
    _at[_points * 2] = at.dx;
    _at[_points * 2 + 1] = at.dy;
    _ink[_points] = ink;
    return _points++;
  }

  /// Only faces turned towards the eye are kept.
  void face(int a, int b, int c, {bool always = false}) {
    final ax = _at[a * 2], ay = _at[a * 2 + 1];
    final turn =
        (_at[b * 2] - ax) * (_at[c * 2 + 1] - ay) -
        (_at[b * 2 + 1] - ay) * (_at[c * 2] - ax);
    if (turn <= 0 && !always) return;
    _tri[_corners++] = a;
    _tri[_corners++] = b;
    _tri[_corners++] = c;
  }

  void draw(Canvas canvas) {
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_at, 0, _points * 2),
      colors: Int32List.sublistView(_ink, 0, _points),
      indices: Uint16List.sublistView(_tri, 0, _corners),
    );
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
    _points = _corners = 0;
  }
}

class RingPainter extends CustomPainter with GroundAware {
  RingPainter({
    required this.mesh,
    required this.view,
    required this.slabs,
    required this.position,
    required this.entrance,
    required super.repaint,
  });

  final RingMesh mesh;
  final RingView view;
  final List<Slab> Function() slabs;

  /// The day at the front, and anything between two days.
  final double Function() position;
  final double Function() entrance;

  // Over the viewer's left shoulder.
  static final _light = _unit(-.5, .78, .52);
  static final _between = _unit(
    _light.$1,
    _light.$2 + RingView._sin,
    _light.$3 + RingView._cos,
  );

  /// Where a flat face catches the light: just before it reaches the front,
  /// so the day being read is still full of it.
  static const _glint = -.1;

  static (double, double, double) _unit(double x, double y, double z) {
    final l = math.sqrt(x * x + y * y + z * z);
    return (x / l, y / l, z / l);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final slots = view.slots;
    final days = slabs();
    final front = position();
    final arrive = entrance();
    final present = Curves.easeOut.transform((arrive / .3).clamp(0.0, 1.0));

    double rise(int i) {
      if (arrive >= 1) return 1;
      final wait = days.length == 1 ? 0.0 : i / (days.length - 1) * .52;
      final t = ((arrive - wait) / .48).clamp(0.0, 1.0);
      return const Cubic(.22, 1.12, .36, 1).transform(t);
    }

    final heights = [
      for (var i = 0; i < slots; i++)
        i < days.length
            ? RingView.blank +
                  (RingView.height(days[i].body) - RingView.blank) * rise(i)
            : RingView.blank,
    ];
    final order = [for (var i = 0; i < slots; i++) i]
      ..sort(
        (a, b) => math
            .cos((a - front) * view.step)
            .compareTo(math.cos((b - front) * view.step)),
      );

    _floor(view, present);
    _shadows(view, heights, front, present, plinth: false);
    _plinth(view, present);
    _shadows(view, heights, front, present, plinth: true);
    for (final i in order) {
      _slab(
        view,
        angle: (i - front) * view.step,
        height: heights[i],
        near: math.exp(-math.pow(i - front, 2) * 3.2),
        day: i < days.length ? days[i] : null,
        present: present,
      );
    }
    mesh.draw(canvas);
  }

  /// Nearer is clearer. The far side is most of the way into the ground.
  static double _air(double z) {
    final far = ((1.05 - z) / 2.1).clamp(0.0, 1.0);
    return .8 * math.pow(far, .72);
  }

  /// The colour of one corner. Plain arithmetic, because it is asked for a few
  /// thousand times a frame.
  int _lit(
    Color base,
    double nx,
    double ny,
    double nz, {
    required double z,
    required double glaze,
    double shade = 1,
    double sheen = 0,
    double present = 1,
  }) {
    final (lx, ly, lz) = _light;
    final (hx, hy, hz) = _between;
    final diffuse = math.max(0.0, nx * lx + ny * ly + nz * lz);
    final v = (.4 + .1 * (1 + ny) + .66 * diffuse) * shade;
    var edge = math.max(0.0, nx * hx + ny * hy + nz * hz);
    for (var i = 0; i < 5; i++) {
      edge *= edge;
    }
    final shine = (glaze * (.6 * edge + sheen) + math.max(0, v - 1) * .5).clamp(
      0.0,
      .8,
    );
    final body = math.min(1.0, v) * (1 - shine);
    final clear = (1 - _air(z)) * present;
    final ground = SpendWiseColors.bg;
    int channel(double from, double behind) =>
        (255 * ((from * body + shine) * clear + behind * (1 - clear))).round();
    return 0xFF000000 |
        channel(base.r, ground.r) << 16 |
        channel(base.g, ground.g) << 8 |
        channel(base.b, ground.b);
  }

  void _slab(
    RingView view, {
    required double angle,
    required double height,
    required double near,
    required Slab? day,
    required double present,
  }) {
    final sin = math.sin(angle), cos = math.cos(angle);
    final w = view.half, d = RingView.depth;
    final c = math.min(math.min(.022, w * .45), height * .45);
    final out = 1 + RingView.forward * near * (day == null ? 0 : 1);
    final short = day != null && day.body < 0;
    final glazed = day == null
        ? Color.lerp(
            SpendWiseColors.bg,
            SpendWiseColors.dim,
            SpendWiseColors.ground.isLight ? .3 : .42,
          )!
        : short
        ? SpendWiseColors.spend
        : SpendWiseColors.keep;
    final glaze = day == null ? 0.0 : 1.0;
    final cut = day == null || day.saved <= 0 || day.body <= 0
        ? height
        : height * (1 - (day.saved / day.body).clamp(0.0, 1.0));
    final wall = height - c;

    // A flat face glints once, as it turns through the light.
    var off = (angle - _glint) % (2 * math.pi);
    if (off > math.pi) off -= 2 * math.pi;
    final glint = math.exp(-off * off / .09);

    int? before;
    void loop(double y, double inset, double up, Color color) {
      final start = mesh._points;
      final flat = math.sqrt(1 - up * up);
      for (var corner = 0; corner < 4; corner++) {
        final cu = corner == 0 || corner == 3 ? 1 : -1;
        final cr = corner < 2 ? 1 : -1;
        for (var k = 0; k < 3; k++) {
          final a = math.pi / 2 * (corner + k / 2);
          final ru = math.cos(a), rr = math.sin(a);
          final u = cu * (w - c) + ru * (c - inset);
          final r = out + cr * (d - c) + rr * (c - inset);
          final x = u * cos + r * sin, z = r * cos - u * sin;
          final high = height <= 0 ? 0.0 : y / height;
          mesh.add(
            view.project(x, RingView.plinth + y, z),
            _lit(
              color,
              (ru * cos + rr * sin) * flat,
              up,
              (rr * cos - ru * sin) * flat,
              z: z,
              glaze: glaze,
              shade:
                  (.62 + .38 * math.min(1, y / .2)) *
                  (1 + (day == null ? 0 : .12 * near)),
              sheen: rr.abs() > .9 ? glint * .34 * high * high : 0,
              present: present,
            ),
          );
        }
      }
      if (before case final last?) {
        for (var i = 0; i < 12; i++) {
          final j = (i + 1) % 12;
          mesh
            ..face(last + i, start + j, start + i)
            ..face(last + i, last + j, start + j);
        }
      }
      before = start;
    }

    Color tone(double y) => y > cut ? SpendWiseColors.mine : glazed;
    loop(0, 0, 0, tone(0));
    final foot = math.min(.2, wall * .5);
    if (foot < cut) loop(foot, 0, 0, glazed);
    if (cut < wall) {
      loop(cut, 0, 0, glazed);
      before = null;
      loop(cut, 0, 0, SpendWiseColors.mine);
    }
    final cap = tone(height + (cut < height ? 1 : 0));
    loop(wall, 0, 0, cap);
    loop(wall + c * .7, c * .3, .7, cap);
    loop(height, c, 1, cap);
    final top = before!;
    for (var i = 1; i < 11; i++) {
      mesh.face(top, top + i, top + i + 1);
    }
  }

  void _band(
    RingView view,
    List<(double r, double y, int Function(double sin, double cos))> rows, {
    bool always = false,
  }) {
    const around = 72;
    final start = mesh._points;
    for (final (r, y, ink) in rows) {
      for (var i = 0; i < around; i++) {
        final a = 2 * math.pi * i / around;
        final sin = math.sin(a), cos = math.cos(a);
        mesh.add(view.project(sin * r, y, cos * r), ink(sin, cos));
      }
    }
    for (var row = 0; row < rows.length - 1; row++) {
      for (var i = 0; i < around; i++) {
        final j = (i + 1) % around;
        final a = start + row * around, b = a + around;
        mesh
          ..face(a + i, b + i, b + j, always: always)
          ..face(a + i, b + j, a + j, always: always);
      }
    }
  }

  void _plinth(RingView view, double present) {
    const o = RingView.plinthOut, i = RingView.plinthIn, h = RingView.plinth;
    (double, double, int Function(double, double)) row(
      double r,
      double y,
      double out,
      double up,
    ) => (
      r,
      y,
      (sin, cos) => _lit(
        SpendWiseColors.edge,
        sin * out,
        up,
        cos * out,
        z: cos * r,
        glaze: .5,
        shade: y == 0 ? .7 : 1,
        present: present,
      ),
    );
    _band(view, [
      row(o, 0, 1, 0),
      row(o, h - .014, 1, 0),
      row(o - .004, h - .004, .7, .7),
      row(o - .014, h, 0, 1),
      row(i + .014, h, 0, 1),
      row(i + .004, h - .004, -.7, .7),
      row(i, h - .014, -1, 0),
      row(i, 0, -1, 0),
    ]);
  }

  /// A pool of light for the ring to stand in, and the dark under its rim.
  void _floor(RingView view, double present) {
    final pool = SpendWiseColors.ground.isLight
        ? SpendWiseColors.surfaceRaised
        : Color.lerp(SpendWiseColors.bg, SpendWiseColors.fg, .1)!;
    int glow(double a) => pool.withValues(alpha: a * present).toARGB32();
    int dark(double a) => _black(a * present);
    _band(view, always: true, [
      (0, 0, (_, _) => glow(.9)),
      (.6, 0, (_, _) => glow(.8)),
      (1, 0, (_, _) => glow(.55)),
      (1.24, 0, (_, _) => glow(0)),
    ]);
    final deep = SpendWiseColors.ground.isLight ? .2 : .6;
    _band(view, always: true, [
      (RingView.plinthIn - .12, 0, (_, _) => dark(0)),
      (RingView.plinthIn, 0, (_, _) => dark(deep)),
      (RingView.plinthOut, 0, (_, _) => dark(deep)),
      (RingView.plinthOut + .04, 0, (_, _) => dark(deep * .4)),
      (RingView.plinthOut + .1, 0, (_, _) => dark(0)),
    ]);
  }

  static int _black(double alpha) => (alpha * 255).round() << 24;

  /// Each slab's shadow falls inwards, across the plinth and then the floor.
  void _shadows(
    RingView view,
    List<double> heights,
    double front,
    double present, {
    required bool plinth,
  }) {
    // Lower than the light on the faces: an evening shadow, long enough to see.
    const dx = .55, dz = -.95;
    final deep = (SpendWiseColors.ground.isLight ? .3 : .7) * present;
    for (var i = 0; i < heights.length; i++) {
      final a = (i - front) * view.step;
      final sin = math.sin(a), cos = math.cos(a);
      final length = heights[i];
      var reach = 1.0;
      if (plinth) {
        final outward = (sin * dx + cos * dz) * length;
        final room = outward < 0
            ? 1 - RingView.plinthIn - .012
            : RingView.plinthOut - 1 - .012;
        reach = math.min(1, room / math.max(1e-6, outward.abs()));
      }
      final start = mesh._points;
      for (var row = 0; row < 3; row++) {
        final along = reach * row / 2;
        final spread = view.half * (1.35 + along * .7);
        for (var side = -2; side <= 2; side++) {
          mesh.add(
            view.project(
              sin + cos * spread * side / 2 + dx * length * along,
              plinth ? RingView.plinth : 0,
              cos - sin * spread * side / 2 + dz * length * along,
            ),
            _black(side.abs() == 2 ? 0 : deep * (1 - along)),
          );
        }
      }
      for (var row = 0; row < 2; row++) {
        for (var k = 0; k < 4; k++) {
          final p = start + row * 5 + k;
          mesh
            ..face(p, p + 1, p + 6, always: true)
            ..face(p, p + 6, p + 5, always: true);
        }
      }
    }
  }

  /// What the tests read, since a picture has no text.
  @override
  String toString() =>
      'Ring(${slabs().map((s) => s.body.toStringAsFixed(3)).join(' ')}; '
      'slots: ${view.slots}, front: ${position().toStringAsFixed(3)}, '
      'entrance: ${entrance().toStringAsFixed(3)})';

  @override
  bool shouldRepaint(RingPainter old) =>
      groundMoved(old) ||
      old.view.slots != view.slots ||
      old.view.size != view.size ||
      old.mesh != mesh;
}
