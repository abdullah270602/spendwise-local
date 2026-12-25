import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';

/// What an account is drawn in: put away, there to spend, or owed.
Color accountTone(AccountViewData account) => account.balance.minorUnits < 0
    ? SpendWiseColors.spend
    : account.isIncluded
    ? SpendWiseColors.keep
    : SpendWiseColors.mine;

/// One account as a plate on the table.
@immutable
class Plate {
  const Plate({
    required this.id,
    required this.center,
    required this.radius,
    required this.color,
    this.owed = false,
    this.presence = 1,
    this.lift = 0,
  });

  final String id;
  final Offset center;
  final double radius;
  final Color color;

  /// Below zero: the outline of a plate that is not there.
  final bool owed;

  /// 1 at full glaze, less while another plate is lifted.
  final double presence;
  final double lift;

  Plate _held({required bool lifted}) => Plate(
    id: id,
    center: center,
    radius: radius,
    color: color,
    owed: owed,
    presence: lifted ? 1 : .34,
    lift: lifted ? 1 : 0,
  );

  static Plate _lerp(Plate? from, Plate to, double t) {
    // A new plate grows out of the point they all rest on.
    from ??= Plate(
      id: to.id,
      center: to.center + Offset(0, to.radius),
      radius: 0,
      color: to.color,
      presence: to.presence,
    );
    return Plate(
      id: to.id,
      center: Offset.lerp(from.center, to.center, t)!,
      radius: from.radius + (to.radius - from.radius) * t,
      color: Color.lerp(from.color, to.color, t)!,
      owed: to.owed,
      presence: from.presence + (to.presence - from.presence) * t,
      lift: from.lift + (to.lift - from.lift) * t,
    );
  }
}

/// Room above the stack for the largest plate to be lifted into.
const _headroom = 14.0;
const _smallest = 5.0;
const _step = 8.0;

/// Sets the accounts out in [size], largest first.
///
/// Area is the balance, on one scale for every account. All of them touch the
/// same point at the foot, so a larger plate shows as a crescent behind a
/// smaller one. Two balances too close to leave a crescent keep their true
/// size and are set down a step lower instead: the picture may be untidy, it
/// may not be wrong. An empty account has no area, so it has no plate.
List<Plate> setPlates(List<AccountViewData> accounts, Size size) {
  int worth(AccountViewData a) => a.balance.minorUnits.abs();
  final set = accounts.where((a) => worth(a) > 0).toList()
    ..sort((a, b) => worth(b).compareTo(worth(a)));
  if (set.isEmpty) return const [];

  final largest = math.min(size.height - _headroom - 2, size.width - 4) / 2;
  final radii = [
    for (final a in set)
      math.max(_smallest, largest * math.sqrt(worth(a) / worth(set.first))),
  ];
  final tops = <double>[];
  for (final r in radii) {
    final resting = 2 * (largest - r);
    tops.add(tops.isEmpty ? resting : math.max(resting, tops.last + _step));
  }
  // Steps push the stack below its foot; the whole of it is then drawn
  // smaller, so the plates stay true to one another.
  var foot = 0.0;
  for (var i = 0; i < set.length; i++) {
    foot = math.max(foot, tops[i] + 2 * radii[i]);
  }
  final fit = 2 * largest / foot;
  return [
    for (var i = 0; i < set.length; i++)
      Plate(
        id: set[i].id,
        center: Offset(size.width / 2, _headroom + (tops[i] + radii[i]) * fit),
        radius: radii[i] * fit,
        color: accountTone(set[i]),
        owed: set[i].balance.minorUnits < 0,
      ),
  ];
}

/// The plate under [point], topmost first. A plate too small for a thumb is
/// given the reach of one.
String? plateAt(List<Plate> plates, Offset point) {
  for (final plate in plates.reversed) {
    if ((point - plate.center).distance <= math.max(plate.radius, 20)) {
      return plate.id;
    }
  }
  return null;
}

/// Every account seen from directly above.
///
/// Touching a plate lifts it and the rest settle back; touching it again, or
/// the table, puts it down.
class AccountPlates extends StatefulWidget {
  const AccountPlates({
    super.key,
    required this.accounts,
    required this.height,
    required this.lifted,
    required this.onLift,
  });

  final List<AccountViewData> accounts;
  final double height;
  final String? lifted;
  final ValueChanged<String?> onLift;

  @override
  State<AccountPlates> createState() => _AccountPlatesState();
}

class _AccountPlatesState extends State<AccountPlates>
    with TickerProviderStateMixin {
  late final _arrive = AnimationController(
    vsync: this,
    duration: Motion.slow + Motion.quick * 2,
  );

  /// Carries every other change, a balance or a lift, from wherever the
  /// plates are now.
  late final _move = AnimationController(
    vsync: this,
    duration: Motion.base,
    value: 1,
  );

  double _width = 0;
  List<Plate> _from = const [];
  List<Plate> _to = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrive.isAnimating || _arrive.isCompleted) return;
    Motion.reduced(context) ? _arrive.value = 1 : _arrive.forward();
  }

  @override
  void didUpdateWidget(AccountPlates old) {
    super.didUpdateWidget(old);
    if (_width == 0) return;
    _from = _now();
    _to = _target();
    Motion.reduced(context) ? _move.value = 1 : _move.forward(from: 0);
  }

  @override
  void dispose() {
    _arrive.dispose();
    _move.dispose();
    super.dispose();
  }

  List<Plate> _target() {
    final plates = setPlates(widget.accounts, Size(_width, widget.height));
    if (!plates.any((plate) => plate.id == widget.lifted)) return plates;
    return [
      for (final plate in plates)
        plate._held(lifted: plate.id == widget.lifted),
    ];
  }

  List<Plate> _now() {
    final t = Motion.curve.transform(_move.value);
    final from = {for (final plate in _from) plate.id: plate};
    return [for (final plate in _to) Plate._lerp(from[plate.id], plate, t)];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      if (space.maxWidth != _width) {
        _width = space.maxWidth;
        _from = _to = _target();
      }
      // The rows beneath say everything this does, one at a time and in
      // order, so a screen reader is told what it is and sent on.
      return Semantics(
        image: true,
        label: 'Your accounts, each drawn to the size of its balance',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (tap) {
            final hit = plateAt(_to, tap.localPosition);
            if (hit == null && widget.lifted == null) return;
            HapticFeedback.selectionClick();
            widget.onLift(hit == widget.lifted ? null : hit);
          },
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([_arrive, _move]),
              builder: (context, _) => CustomPaint(
                size: Size(double.infinity, widget.height),
                painter: _PlatesPainter(_now(), _arrive.value),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _PlatesPainter extends CustomPainter with GroundAware {
  _PlatesPainter(this.plates, this.arrive);

  final List<Plate> plates;
  final double arrive;

  @override
  void paint(Canvas canvas, Size size) {
    if (plates.isEmpty) {
      // Accounts, and nothing in any of them: the place a plate would sit.
      final radius = (size.height - _headroom - 2) / 2;
      canvas.drawCircle(
        Offset(size.width / 2, _headroom + radius),
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = SpendWiseColors.edge,
      );
      return;
    }
    for (var i = 0; i < plates.length; i++) {
      // Set down one after another, all inside the same short gesture.
      final start = plates.length == 1 ? 0.0 : .45 * i / (plates.length - 1);
      final t = ((arrive - start) / .55).clamp(0.0, 1.0);
      if (t == 0) continue;
      final landed = Motion.curve.transform(t);
      if (t < 1) {
        canvas.saveLayer(
          null,
          Paint()..color = Colors.black.withValues(alpha: math.min(1, t * 3)),
        );
      }
      final above = 1 - landed;
      _plate(canvas, plates[i], above * 12, 1 + above * .06, rests: i > 0);
      if (t < 1) canvas.restore();
    }
  }

  void _plate(
    Canvas canvas,
    Plate plate,
    double above,
    double near, {
    required bool rests,
  }) {
    final center = plate.center - Offset(0, above + plate.lift * 10);
    final radius = plate.radius * near;
    final color = Color.lerp(SpendWiseColors.bg, plate.color, plate.presence)!;
    if (plate.owed) {
      canvas
        ..drawCircle(center, radius, Paint()..color = SpendWiseColors.bg)
        ..drawCircle(
          center,
          radius - 1,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = color,
        );
      return;
    }
    // The line where one plate rests on another.
    if (rests) {
      canvas.drawCircle(
        center + const Offset(1, 1.5),
        radius + .5,
        Paint()..color = Colors.black.withValues(alpha: .2),
      );
    }
    paintDisc(
      canvas,
      center: center,
      radius: radius,
      tilt: 1,
      thickness: 0,
      color: color,
      light: plate.lift * .4,
    );
  }

  @override
  bool shouldRepaint(_PlatesPainter old) => true;
}
