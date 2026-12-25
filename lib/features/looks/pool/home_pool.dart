import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../main.dart' show homeReturnRevision;
import '../../../widgets/shape_kit.dart';
import '../../dashboard/dashboard_screen.dart';
import '../../dashboard/home_savings.dart';
import '../month_view.dart';
import 'pool_basin.dart';

/// The month as glaze standing in a basin. A full basin is everything that
/// came in, so the bare wall above the glaze is what has gone. The wall keeps
/// a line for every evening the level stood somewhere new.
class HomePool extends StatelessWidget {
  const HomePool({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :trail, :style, :held, :hasShare) = view;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: side.copyWith(top: 22),
          child: hasShare
              ? MonthHeadline(
                  kept: view.kept,
                  savedMinor: view.saved,
                  setsSavingAside: style.setsSavingAside,
                  on: held == null ? null : dayName(held.day),
                  large: true,
                )
              : _Gone(
                  minor: view.spent,
                  on: held == null ? null : dayName(held.day),
                ),
        ),
        Semantics(
          container: true,
          label: hasShare
              ? 'Of ${formatMinor(figures.received)} received, '
                    '${formatMinor(figures.kept)} is still yours and '
                    '${formatMinor(figures.spent)} was spent.'
              : '${formatMinor(figures.spent)} has gone out and nothing has '
                    'come in.',
          child: MonthBasin(view: view),
        ),
        const SizedBox(height: 6),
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
}

class _Gone extends StatelessWidget {
  const _Gone({required this.minor, required this.on});

  final int minor;
  final String? on;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(on == null ? 'Gone so far' : 'Gone by $on'),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: on == null
              ? const Duration(milliseconds: 800)
              : Motion.quick,
          style: SpendWiseType.hero.copyWith(color: SpendWiseColors.spend),
        ),
      ),
    ],
  );
}

/// The basin, and the finger on it.
class MonthBasin extends StatefulWidget {
  const MonthBasin({super.key, required this.view});

  final MonthView view;

  @override
  State<MonthBasin> createState() => MonthBasinState();
}

class MonthBasinState extends State<MonthBasin>
    with SingleTickerProviderStateMixin {
  late final _clock = PoolClock(this, _step);
  final _slosh = Slosh();
  late final _level = Level(0);
  late final _saved = Level(0);
  late List<({double amount, double saved})> _days = _read(widget.view);
  ui.Image? _tide;
  ui.FragmentShader? _shader;
  int _tideStamp = 0;

  /// Seconds into the pour, or null when nothing is being poured.
  double? _pour;
  bool _started = false;

  int? _day;

  /// Where the finger is, in days, and how fast it was going.
  double _finger = 0;
  double _fingerSpeed = 0;
  Duration _fingerAt = Duration.zero;

  /// The mark on the rim, and how present it is.
  late final _mark = Level(_last.toDouble());

  int get _last => math.max(0, _days.length - 1);

  /// What the tests read, since a picture has no text.
  @visibleForTesting
  double get level => _level.value;

  static List<({double amount, double saved})> _read(MonthView view) {
    // One scale for the whole period, or a line on the wall would mean a
    // different amount from the one beside it.
    final most = view.trail.fold<int>(
      math.max(1, view.figures.received),
      (most, day) => math.max(most, day.kept.abs()),
    );
    return [
      for (final day in view.trail)
        () {
          final saved = day.saved.clamp(0, math.max(0, day.kept));
          final body = view.style.setsSavingAside ? day.kept - saved : day.kept;
          return (
            amount: body / most,
            saved: view.style == HomeSavingsStyle.divided ? saved / most : 0.0,
          );
        }(),
    ];
  }

  @override
  void initState() {
    super.initState();
    PoolShader.load();
    PoolShader.ready.addListener(_begin);
    PoolShader.failed.addListener(_begin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _begin();
  }

  void _begin() {
    if (_started || !mounted) return;
    if (Motion.reduced(context) || PoolShader.failed.value) {
      _started = true;
      _aim(_last.toDouble());
      _settle();
    } else if (PoolShader.ready.value != null) {
      _started = true;
      _pour = 0;
      _clock.wake();
    }
  }

  @override
  void didUpdateWidget(MonthBasin oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _read(widget.view);
    if (_same(next, _days)) return;
    _days = next;
    _tide?.dispose();
    _tide = null;
    if (_day != null && _day! > _last) _release();
    // Not poured yet: it will be poured to the new level.
    if (!_started) return;
    _aim(_day == null ? _last.toDouble() : _finger);
    _move();
  }

  static bool _same(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    PoolShader.ready.removeListener(_begin);
    PoolShader.failed.removeListener(_begin);
    _clock.dispose();
    _tide?.dispose();
    _shader?.dispose();
    super.dispose();
  }

  /// Points the level at a moment between two evenings.
  void _aim(double day) {
    if (_days.isEmpty) return;
    final at = day.clamp(0.0, _last.toDouble());
    final a = _days[at.floor()], b = _days[at.ceil()];
    // An evening is a moment, so most of the way across belongs to one.
    final t = Curves.easeInOutCubic.transform(at - at.floor());
    _level.target = a.amount + (b.amount - a.amount) * t;
    _saved.target = a.saved + (b.saved - a.saved) * t;
    _mark.target = at;
  }

  void _move() => Motion.reduced(context) ? _settle() : _clock.wake();

  void _settle() {
    _pour = null;
    _level.settle();
    _saved.settle();
    _mark.settle();
    _slosh.still();
    _clock.redraw();
  }

  // The strand falls, runs, and is let go.
  static const _fall = .37;
  double get _run => homeReturnRevision.value == 0 ? 1.0 : .5;

  bool _step(double dt) {
    final before = _level.speed;
    if (_pour case final t?) {
      _pour = t + dt;
      final k = ((t - _fall) / _run).clamp(0.0, 1.0);
      final eased = k * k * (3 - 2 * k);
      final end = _days.isEmpty ? (amount: 0.0, saved: 0.0) : _days[_last];
      _level.target = end.amount * eased;
      _saved.target = end.saved * eased;
      if (t > _fall && k < 1) {
        _slosh.drop(_streamX, 0, .016);
        _slosh.push(ring: math.sin(t * 13) * dt * 1.4, across: dt * .5);
      }
      if (k == 1 && t > _fall + _run + .5) _pour = null;
    }
    final rate = _pour != null
        ? 22.0
        : _day != null
        ? 30.0
        : 8.5;
    _level.step(dt, rate);
    _saved.step(dt, rate);
    _mark.step(dt, _day != null ? 60 : 12);
    // Whatever lifts or drops the level also rocks it.
    _slosh
      ..push(ring: (_level.speed - before) * .16)
      ..step(dt);
    if (_pour != null || !_slosh.calm) return true;
    if (!_level.still || !_saved.still || !_mark.still) return true;
    _settle();
    return false;
  }

  static const _streamX = .16;

  void _touch(double day, Duration? at) {
    if (_pour != null) _pour = null;
    final to = day.clamp(0.0, _last.toDouble());
    if (at != null && _day != null) {
      final dt = (at - _fingerAt).inMicroseconds / 1e6;
      if (dt > 0) {
        final speed = (to - _finger) / math.max(1, widget.view.days - 1) / dt;
        // The basin is carried by the finger and the glaze is left behind.
        _slosh.push(across: (_fingerSpeed - speed).clamp(-3.0, 3.0) * .55);
        _fingerSpeed = speed;
      }
    } else {
      _fingerSpeed = 0;
    }
    if (at != null) _fingerAt = at;
    _finger = to;
    _aim(to);
    final now = to.round();
    if (now != _day) {
      _day = now;
      HapticFeedback.selectionClick();
      widget.view.onDay(now);
    }
    _move();
  }

  void _release() {
    if (_day == null) return;
    _day = null;
    _slosh.push(across: _fingerSpeed.clamp(-3.0, 3.0) * .55);
    _fingerSpeed = 0;
    _aim(_last.toDouble());
    _move();
    widget.view.onDay(null);
  }

  void _stepBy(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    next >= _last ? _release() : _touch(next.toDouble(), null);
  }

  ui.Image _wall() {
    if (_tide == null || _tideStamp != SpendWiseColors.stamp) {
      _tide?.dispose();
      _tideStamp = SpendWiseColors.stamp;
      final levels = <double>[];
      for (final day in _days) {
        if (day.amount <= 0) continue;
        if (levels.isEmpty || (levels.last - day.amount).abs() > .004) {
          levels.add(day.amount);
        }
      }
      _tide = tideWall(levels, SpendWiseColors.keep);
    }
    return _tide!;
  }

  static BasinForm _form(Size size) => BasinForm(
    centre: Offset(size.width / 2, size.height * .35),
    scale: math.min(size.height / 2.36, (size.width / 2 - 20) / 1.2),
    halfWidth: 1,
    halfLength: 1,
    corner: 1,
    depth: .8,
    elevation: .68,
    perspective: .13,
    wall: .12,
    lip: .05,
    foot: .42,
  );

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final height = (view.height * 1.32).clamp(240.0, 350.0);
    final picture = RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _MonthPainter(this, MediaQuery.devicePixelRatioOf(context)),
      ),
    );
    if (view.trail.isEmpty) return picture;

    String? describe(int i) => i < 0 || i > _last
        ? null
        : '${dayName(view.trail[i].day)}, '
              '${formatMinor(view.trail[i].kept, cents: false)} still yours';
    final shown = _day ?? _last;
    return Semantics(
      slider: true,
      value: describe(shown),
      increasedValue: describe(math.min(_last, shown + 1)),
      decreasedValue: describe(math.max(0, shown - 1)),
      onIncrease: () => _stepBy(1),
      onDecrease: () => _stepBy(-1),
      child: LayoutBuilder(
        builder: (context, space) {
          final form = _form(Size(space.maxWidth, height));
          final reach = _MonthPainter.reach;
          final from = form.project(-reach, 0, 1).dx;
          final to = form.project(reach, 0, 1).dx;
          double day(Offset at) =>
              (at.dx - from) / (to - from) * math.max(1, view.days - 1);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragStart: (d) =>
                _touch(day(d.localPosition), d.sourceTimeStamp),
            onHorizontalDragUpdate: (d) =>
                _touch(day(d.localPosition), d.sourceTimeStamp),
            onHorizontalDragEnd: (_) => _release(),
            // A tap holds a day so it can be read; tapping it again lets go.
            onTapUp: (d) {
              final before = _day;
              _touch(day(d.localPosition), null);
              if (before != null && before == _day) _release();
            },
            child: picture,
          );
        },
      ),
    );
  }
}

class _MonthPainter extends CustomPainter with GroundAware {
  _MonthPainter(this.state, this.ratio)
    : super(repaint: Listenable.merge([state._clock, PoolShader.ready]));

  final MonthBasinState state;
  final double ratio;

  /// How far along the front lip the days run, to either side.
  static const reach = .86;

  @override
  void paint(Canvas canvas, Size size) {
    final form = MonthBasinState._form(size);
    var width = 0.0, top = 0.0, foot = 0.0;
    if (state._pour case final t?) {
      double fallen(double t) => 1.3 - 14 * t * t;
      final end = MonthBasinState._fall + state._run * .86;
      width = .036 * (1 - ((t - end) / .3).clamp(0.0, .55));
      foot = fallen(t);
      top = t > end ? fallen(t - end) : 1.6;
      if (top < -form.depth) width = 0;
    }
    paintBasin(
      canvas,
      Offset.zero & size,
      shader: state._shader ??= PoolShader.ready.value?.fragmentShader(),
      form: form,
      amount: state._level.value,
      saved: state._saved.value,
      tone: SpendWiseColors.keep,
      clay: poolClay,
      tide: state._wall(),
      slosh: state._slosh,
      streamX: MonthBasinState._streamX,
      streamTop: top,
      streamFoot: foot,
      streamWidth: width,
      days: state.widget.view.days.toDouble(),
      daysSoFar: state._days.length.toDouble(),
      mark: state._mark.value,
      markStrength: 1,
      pixel: 1 / ratio,
    );
  }

  @override
  bool shouldRepaint(_MonthPainter old) =>
      groundMoved(old) || old.state != state || old.ratio != ratio;
}
