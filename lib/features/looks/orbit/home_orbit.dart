import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../dashboard/dashboard_screen.dart';
import '../../dashboard/home_savings.dart';
import '../../dashboard/month_trail.dart';
import '../month_view.dart';
import 'ring_painter.dart';

/// The month as a heavy ring turning in space: a glazed slab per day, as tall
/// as what was still yours that evening, today nearest.
class HomeOrbit extends StatelessWidget {
  const HomeOrbit({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :trail, :style, :held, :hasShare) = view;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: side.copyWith(top: 22),
          // One line whatever the day is called, so naming it moves nothing.
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: hasShare
                ? MonthHeadline(
                    kept: view.kept,
                    savedMinor: view.saved,
                    setsSavingAside: style.setsSavingAside,
                    on: held == null ? null : dayName(held.day),
                    large: true,
                  )
                : _gone(held),
          ),
        ),
        const SizedBox(height: 6),
        if (trail.isNotEmpty)
          Semantics(
            container: true,
            label: hasShare
                ? 'Of ${formatMinor(figures.received)} received, '
                      '${formatMinor(figures.kept)} is still yours and '
                      '${formatMinor(figures.spent)} was spent.'
                : '${formatMinor(figures.spent)} has gone out and nothing has '
                      'come in.',
            child: MonthRing(
              trail: trail,
              days: view.days,
              height: view.height * 1.4,
              setsSavingAside: style.setsSavingAside,
              showsSaving: style == HomeSavingsStyle.divided,
              onDay: view.onDay,
            ),
          ),
        const SizedBox(height: 14),
        Padding(
          padding: side,
          child: hasShare
              ? MonthLegend(
                  received: view.received,
                  kept: view.kept,
                  spent: view.spent,
                  savedMinor: view.saved,
                  setsSavingAside: style.setsSavingAside,
                  namesTheSaving: style.namesTheSaving,
                  brisk: held != null,
                )
              : Text(
                  'Nothing has come in yet, so there is no share to show. '
                  'It appears once money arrives.',
                  style: SpendWiseType.body,
                ),
        ),
      ],
    );
  }

  Widget _gone(DayClose? held) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(held == null ? 'Gone so far' : 'Gone by ${dayName(held.day)}'),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedMinor(
          view.spent,
          cents: false,
          duration: held == null
              ? const Duration(milliseconds: 800)
              : Motion.quick,
          style: SpendWiseType.hero.copyWith(color: SpendWiseColors.spend),
        ),
      ),
    ],
  );
}

/// The ring itself. Turning it back brings earlier evenings to the front;
/// flicked, it runs on and clicks into a day; let go, it swings home to today.
class MonthRing extends StatefulWidget {
  const MonthRing({
    super.key,
    required this.trail,
    required this.days,
    required this.height,
    required this.onDay,
    this.setsSavingAside = false,
    this.showsSaving = false,
  });

  final List<DayClose> trail;
  final int days;
  final double height;
  final ValueChanged<int?> onDay;
  final bool setsSavingAside;
  final bool showsSaving;

  @override
  State<MonthRing> createState() => _MonthRingState();
}

class _MonthRingState extends State<MonthRing> with TickerProviderStateMixin {
  late final _turn = AnimationController.unbounded(
    vsync: this,
    value: _last.toDouble(),
  )..addListener(_turned);
  late final _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  late final _morph = AnimationController(
    vsync: this,
    duration: Motion.hero * .6,
    value: 1,
  );
  final _mesh = RingMesh();

  late List<Slab> _from = _slabs(widget);
  late List<Slab> _to = _from;

  /// The day being spoken about, or null for the period as it stands.
  int? _day;

  /// Turning to a day that has been spoken for already, so the ones it passes
  /// on the way are not.
  bool _sent = false;
  late int _clicked = _last;
  double _finger = 0;
  Timer? _dwell;
  bool _started = false;

  int get _last => widget.trail.length - 1;

  static List<Slab> _slabs(MonthRing ring) {
    final values = [
      for (final day in ring.trail)
        () {
          final saved = day.saved.clamp(0, math.max(0, day.kept)).toInt();
          return (
            body: ring.setsSavingAside ? day.kept - saved : day.kept,
            saved: ring.showsSaving ? saved : 0,
          );
        }(),
    ];
    final most = values.fold<int>(1, (m, v) => math.max(m, v.body.abs()));
    return [for (final v in values) Slab(v.body / most, v.saved / most)];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Motion.reduced(context) ? _enter.value = 1 : _enter.forward();
  }

  @override
  void didUpdateWidget(MonthRing old) {
    super.didUpdateWidget(old);
    final next = _slabs(widget);
    if (_same(next, _to)) return;
    _from = _blend();
    _to = next;
    if (old.trail.length != widget.trail.length) {
      _dwell?.cancel();
      if (_day != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onDay(null);
        });
      }
      _day = null;
      _clicked = _last;
      _turn.value = _last.toDouble();
    }
    Motion.reduced(context) ? _morph.value = 1 : _morph.forward(from: 0);
  }

  static bool _same(List<Slab> a, List<Slab> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<Slab> _blend() {
    if (_morph.value == 1) return _to;
    final t = Motion.curve.transform(_morph.value);
    return [
      for (var i = 0; i < _to.length; i++)
        Slab.lerp(i < _from.length ? _from[i] : Slab.none, _to[i], t),
    ];
  }

  @override
  void dispose() {
    _dwell?.cancel();
    _turn.dispose();
    _enter.dispose();
    _morph.dispose();
    super.dispose();
  }

  /// Where the ring is drawn. It hangs back a little at each day and hurries
  /// between them, as a bezel does over its clicks, and is exact on a day.
  double _front() {
    final at = _turn.value - .05 * math.sin(2 * math.pi * _turn.value);
    final left = 1 - const Cubic(.3, .9, .35, 1).transform(_enter.value);
    return at - left * math.min(11, widget.days * .36);
  }

  void _turned() {
    final day = _turn.value.round().clamp(0, _last);
    if (_day == null) {
      // On its way home only the arrival is felt.
      if (day != _clicked && day == _last) HapticFeedback.selectionClick();
      _clicked = day;
      return;
    }
    if (day != _clicked) {
      _clicked = day;
      HapticFeedback.selectionClick();
    }
    // Too fast to read is too fast to be worth rebuilding the screen for.
    if (!_sent &&
        day != _day &&
        (!_turn.isAnimating || _turn.velocity.abs() < 16)) {
      _speak(day);
    }
  }

  void _speak(int day) {
    _day = day;
    widget.onDay(day);
  }

  /// A ring still running stops under a finger, whatever the finger does next.
  void _catch() {
    if (_day != null && !_sent) _turn.stop();
  }

  void _grab() {
    _dwell?.cancel();
    _turn.stop();
    _sent = false;
    _finger = _turn.value;
    _speak(_finger.round().clamp(0, _last));
  }

  void _drag(double dx, double travel) {
    _finger -= dx / travel;
    // Past either end there is no day to show, so it only gives a little.
    final over = _finger < 0 ? _finger : math.max(0.0, _finger - _last);
    final held = _finger - over;
    _turn.value = held + over.sign * .9 * (1 - math.exp(-over.abs() / 2.4));
  }

  void _letGo(double speed) {
    if (speed.abs() < 5 || Motion.reduced(context)) return _home(speed);
    final coast = _Coast(_turn.value, speed, _last);
    _turn.animateWith(coast);
    _dwell = Timer(coast.length + _reading, _home);
  }

  /// How long a day the ring ran to is left at the front to be read.
  static const _reading = Duration(milliseconds: 1500);

  void _home([double? speed]) {
    _dwell?.cancel();
    if (_day == null) return;
    _day = null;
    widget.onDay(null);
    _swing(_last, speed);
  }

  void _swing(int day, [double? speed]) {
    if (Motion.reduced(context)) {
      _turn.value = day.toDouble();
      return;
    }
    _turn.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 46, damping: 10.8),
        _turn.value,
        day.toDouble(),
        speed ?? _turn.velocity,
        tolerance: _fine,
        snapToEnd: true,
      ),
    );
  }

  static const _fine = Tolerance(distance: .002, velocity: .02);

  void _hold(int day) {
    _dwell?.cancel();
    _sent = true;
    _speak(day);
    _swing(day);
  }

  void _step(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    next >= _last ? _home() : _hold(next);
  }

  void _tap(Offset at, RingView view) {
    final day = view.dayAt(at, _front(), _to);
    if (day == null || day == _day || (day == _last && _day == null)) {
      return _home();
    }
    _hold(day);
  }

  String _describe(int i) =>
      '${dayName(widget.trail[i].day)}, '
      '${formatMinor(widget.trail[i].kept, cents: false)} still yours';

  @override
  Widget build(BuildContext context) {
    final shown = _day ?? _last;
    return Semantics(
      slider: true,
      value: _describe(shown),
      increasedValue: _describe(math.min(_last, shown + 1)),
      decreasedValue: _describe(math.max(0, shown - 1)),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: LayoutBuilder(
        builder: (context, space) {
          final size = Size(
            space.maxWidth,
            math.min(widget.height, RingView.heightFor(space.maxWidth)),
          );
          final view = RingView(size, widget.days);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragDown: (_) => _catch(),
            onHorizontalDragStart: (_) => _grab(),
            onHorizontalDragUpdate: (d) => _drag(d.delta.dx, view.travel),
            onHorizontalDragEnd: (d) =>
                _letGo(-d.velocity.pixelsPerSecond.dx / view.travel),
            onTapUp: (d) => _tap(d.localPosition, view),
            child: RepaintBoundary(
              child: CustomPaint(
                size: size,
                painter: RingPainter(
                  mesh: _mesh,
                  view: view,
                  slabs: _blend,
                  position: _front,
                  entrance: () => _enter.value,
                  repaint: Listenable.merge([_turn, _enter, _morph]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A flicked ring: it runs down against friction, and once slow enough falls
/// into the next click.
class _Coast extends Simulation {
  factory _Coast(double from, double speed, int last) {
    final run = FrictionSimulation(_drag, from, speed);
    final slow = speed.sign * math.min(speed.abs(), _catch);
    var until = math.log(slow.abs() / speed.abs()) / math.log(_drag);
    // The ends of the period stop it, whatever speed it still has.
    final end = speed < 0 ? 0.0 : last.toDouble();
    if ((run.x(until) - end) * speed.sign > 0) until = run.timeAtX(end);
    if (!until.isFinite) until = 0;
    final at = run.x(until), v = run.dx(until);
    final day = (at + v * .14).round().clamp(0, last);
    return _Coast._(
      run,
      until,
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 130, damping: 15),
        at,
        day.toDouble(),
        v.clamp(-9.0, 9.0),
        tolerance: _MonthRingState._fine,
        snapToEnd: true,
      ),
    );
  }

  _Coast._(this._run, this._until, this._click);

  static const _drag = .03;
  static const _catch = 4.0;

  final FrictionSimulation _run;
  final double _until;
  final SpringSimulation _click;

  Duration get length => Duration(milliseconds: (_until * 1000).round() + 500);

  @override
  double x(double time) =>
      time < _until ? _run.x(time) : _click.x(time - _until);
  @override
  double dx(double time) =>
      time < _until ? _run.dx(time) : _click.dx(time - _until);
  @override
  bool isDone(double time) => time > _until && _click.isDone(time - _until);
}
