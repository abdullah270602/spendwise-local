import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import 'month_trail.dart';

/// The month as a turned form: one glazed disc per day, left to right, as wide
/// as what was still yours that evening.
///
/// It swells where money arrived and narrows as it goes, so the silhouette is
/// the month. Below nothing left, the disc turns to the colour of money gone.
/// The rod runs on to the last day, which is how much of the period is still
/// to be made.
///
/// Drag along it and the discs part under the finger, the way records do.
class MonthForm extends StatefulWidget {
  const MonthForm({
    super.key,
    required this.trail,
    required this.days,
    required this.height,
    this.setsSavingAside = false,
    this.showsSaving = false,
    this.duration = Motion.hero,
    this.onDay,
    this.describe,
  });

  final List<DayClose> trail;

  /// Days the whole period has, including those still to come.
  final int days;
  final double height;

  /// Saving comes out of the disc entirely, as it does out of the figure.
  final bool setsSavingAside;

  /// Saved money is drawn as the rim of each disc: still yours, put away.
  final bool showsSaving;

  /// How long the form takes to unfold.
  final Duration duration;

  /// Told which day is under the finger, and null when it lifts. Leaving it
  /// out makes the form a picture, which is what the settings previews want.
  final ValueChanged<int?>? onDay;

  /// Speaks one day, for a screen reader stepping through them.
  final String Function(int index)? describe;

  @override
  State<MonthForm> createState() => _MonthFormState();
}

class _MonthFormState extends State<MonthForm> with TickerProviderStateMixin {
  late final _unfold = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final _part = AnimationController(vsync: this, duration: Motion.base);
  late final _morph = AnimationController(
    vsync: this,
    duration: Motion.hero * .6,
    value: 1,
  );

  double _focus = 0;
  int? _day;
  bool _dragging = false;
  bool _started = false;
  late List<_Turn> _from = _turns(widget);
  late List<_Turn> _to = _from;

  static List<_Turn> _turns(MonthForm form) {
    final values = [
      for (final day in form.trail)
        () {
          final saved = day.saved.clamp(0, math.max(0, day.kept)).toInt();
          final body = form.setsSavingAside ? day.kept - saved : day.kept;
          return (body: body, saved: saved);
        }(),
    ];
    final widest = values.fold<int>(1, (m, v) => math.max(m, v.body.abs()));
    return [
      for (final v in values)
        _Turn(v.body / widest, form.showsSaving ? v.saved / widest : 0.0),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _unfold.value = 1;
    } else {
      _unfold.forward();
    }
  }

  @override
  void didUpdateWidget(MonthForm old) {
    super.didUpdateWidget(old);
    final next = _turns(widget);
    if (_same(next, _to)) return;
    // From wherever the form is now, not from where it was last at rest.
    _from = _blend();
    _to = next;
    if (_day != null && _day! >= next.length) _release();
    if (Motion.reduced(context)) {
      _morph.value = 1;
    } else {
      _morph.forward(from: 0);
    }
  }

  static bool _same(List<_Turn> a, List<_Turn> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].body != b[i].body || a[i].saved != b[i].saved) return false;
    }
    return true;
  }

  List<_Turn> _blend() {
    final t = Motion.curve.transform(_morph.value);
    return [
      for (var i = 0; i < _to.length; i++)
        _Turn.lerp(i < _from.length ? _from[i] : const _Turn(0, 0), _to[i], t),
    ];
  }

  @override
  void dispose() {
    _unfold.dispose();
    _part.dispose();
    _morph.dispose();
    super.dispose();
  }

  void _touch(double dx, double width) {
    final last = widget.trail.length - 1;
    final at = _Layout(
      width,
      widget.days,
    ).indexAt(dx).clamp(0.0, last.toDouble());
    final day = at.round();
    setState(() => _focus = at);
    if (day == _day) return;
    _day = day;
    HapticFeedback.selectionClick();
    widget.onDay?.call(day);
  }

  void _open() => Motion.reduced(context) ? _part.value = 1 : _part.forward();

  void _release() {
    _dragging = false;
    _day = null;
    if (Motion.reduced(context)) {
      _part.value = 0;
    } else {
      _part.reverse();
    }
    widget.onDay?.call(null);
  }

  /// A step for a screen reader: past the last day is back to today.
  void _step(int by) {
    final last = widget.trail.length - 1;
    final next = (_day ?? last) + by;
    if (next < 0) return;
    if (next >= last) return _release();
    setState(() => _focus = next.toDouble());
    _day = next;
    _open();
    widget.onDay?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final form = RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_unfold, _part, _morph]),
        builder: (context, _) => CustomPaint(
          size: Size(double.infinity, widget.height),
          painter: _FormPainter(
            turns: _blend(),
            days: widget.days,
            unfold: _unfold.value,
            focus: _focus,
            part: Curves.easeOutCubic.transform(_part.value),
          ),
        ),
      ),
    );
    if (widget.onDay == null || widget.trail.isEmpty) return form;

    final last = widget.trail.length - 1;
    final shown = _day ?? last;
    final describe = widget.describe;
    return Semantics(
      slider: true,
      value: describe?.call(shown),
      increasedValue: describe?.call(math.min(last, shown + 1)),
      decreasedValue: describe?.call(math.max(0, shown - 1)),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: LayoutBuilder(
        builder: (context, space) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) {
            _dragging = true;
            _open();
            _touch(d.localPosition.dx, space.maxWidth);
          },
          onHorizontalDragUpdate: (d) =>
              _touch(d.localPosition.dx, space.maxWidth),
          onHorizontalDragEnd: (_) => _release(),
          // Also called on every plain tap, which is not a drag to end: that
          // would let the day go just before the tap asks whether it is held.
          onHorizontalDragCancel: () {
            if (_dragging) _release();
          },
          // A tap holds a day so it can be read; tapping it again lets go.
          onTapUp: (d) {
            final before = _day;
            _open();
            _touch(d.localPosition.dx, space.maxWidth);
            if (before != null && before == _day) _release();
          },
          child: form,
        ),
      ),
    );
  }
}

/// One disc, as fractions of the widest: what is left, and the part of it that
/// was put away.
class _Turn {
  const _Turn(this.body, this.saved);

  final double body;
  final double saved;

  static _Turn lerp(_Turn a, _Turn b, double t) =>
      _Turn(a.body + (b.body - a.body) * t, a.saved + (b.saved - a.saved) * t);
}

/// Where each day stands along the rod.
class _Layout {
  _Layout(this.width, int days)
    : pitch = (width - 2 * margin) / math.max(1, days - 1);

  static const margin = 52.0;
  final double width;
  final double pitch;

  double x(num index) => margin + pitch * index;
  double indexAt(double dx) => (dx - margin) / pitch;
}

class _FormPainter extends CustomPainter with GroundAware {
  _FormPainter({
    required this.turns,
    required this.days,
    required this.unfold,
    required this.focus,
    required this.part,
  });

  final List<_Turn> turns;
  final int days;
  final double unfold;
  final double focus;
  final double part;

  static const _tilt = .2;

  /// The least a disc keeps between itself and the side of the screen.
  static const _edge = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final layout = _Layout(size.width, days);
    final middle = size.height / 2;
    final reach = size.height / 2 - 4;
    final count = turns.length;

    // The rod draws itself first; the discs then arrive along it.
    final rod = Motion.curve.transform((unfold / .5).clamp(0.0, 1.0));
    final end = layout.x(math.max(1, days - 1));
    canvas.drawLine(
      Offset(layout.x(0), middle),
      Offset(layout.x(0) + (end - layout.x(0)) * rod, middle),
      Paint()
        ..color = SpendWiseColors.edge
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    if (days > count) {
      canvas.drawCircle(
        Offset(layout.x(0) + (end - layout.x(0)) * rod, middle),
        3,
        Paint()..color = SpendWiseColors.edge,
      );
    }

    // A band of light runs the length of the form once it has formed.
    final sweep = ((unfold - .45) / .55).clamp(0.0, 1.0) * 1.3 - .15;

    for (var i = 0; i < count; i++) {
      final along = count == 1 ? 1.0 : i / (count - 1);
      final arrive = Motion.curve.transform(
        ((unfold - along * .45) / .55).clamp(0.0, 1.0),
      );
      if (arrive == 0) continue;

      final away = i - focus;
      final near = math.exp(-away * away / .5) * part;
      final parted = part * 16 * _tanh(away / 1.4);
      final turn = turns[i];
      final short = turn.body < 0;
      final radius =
          math.max(5.0, turn.body.abs() * reach) * arrive * (1 + near * .04);

      // Older days settle back into the ground; today is at full glaze. When
      // a day is picked it takes that over from today.
      final age = .24 + .5 * along * along + (i == count - 1 ? .26 : 0);
      final presence = (age * (1 - part * .45) + near).clamp(0.0, 1.0);
      final glaze = short ? SpendWiseColors.spend : SpendWiseColors.keep;
      final gap = sweep - along;
      final light = unfold >= 1 ? 0.0 : math.exp(-gap * gap * 90);
      final tilt = _tilt * (.2 + .8 * arrive) + near * .3;
      // Parting and turning both widen the form, so the ends lean inward
      // rather than leave the screen.
      final half = radius * tilt + 3 + _edge;
      final center = Offset(
        (layout.x(i) + parted - (1 - arrive) * 14).clamp(
          half,
          math.max(half, size.width - half),
        ),
        middle,
      );

      final saved = short ? 0.0 : turn.saved.clamp(0.0, turn.body);
      if (saved > .004) {
        // The radius is the money, so the rim is as wide as what was saved.
        paintDisc(
          canvas,
          center: center,
          radius: radius,
          tilt: tilt,
          thickness: 3,
          color: Color.lerp(
            SpendWiseColors.bg,
            SpendWiseColors.mine,
            presence,
          )!,
          light: light,
        );
        final core = radius * (1 - saved / turn.body);
        if (core > 1) {
          paintDisc(
            canvas,
            center: center,
            radius: core,
            tilt: tilt,
            thickness: 0,
            color: Color.lerp(SpendWiseColors.bg, glaze, presence)!,
            light: light,
          );
        }
        continue;
      }
      paintDisc(
        canvas,
        center: center,
        radius: radius,
        tilt: tilt,
        thickness: 3,
        color: Color.lerp(SpendWiseColors.bg, glaze, presence)!,
        light: light,
      );
    }
  }

  static double _tanh(double x) {
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  /// What the tests read, since a picture has no text.
  @override
  String toString() =>
      'MonthForm(${turns.map((t) => t.body.toStringAsFixed(3)).join(' ')}; '
      'days: $days, unfold: ${unfold.toStringAsFixed(3)}, '
      'part: ${part.toStringAsFixed(3)})';

  @override
  bool shouldRepaint(_FormPainter old) =>
      groundMoved(old) ||
      old.unfold != unfold ||
      old.part != part ||
      old.focus != focus ||
      old.days != days ||
      !_MonthFormState._same(old.turns, turns);
}
