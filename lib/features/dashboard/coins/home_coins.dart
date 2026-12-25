import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../main.dart' show homeReturnRevision;
import '../../../widgets/shape_kit.dart';
import '../../dashboard/dashboard_screen.dart';
import '../month_view.dart';
import 'coin_kit.dart';
import 'month_coins.dart';

/// The month as two stacks of the same coins: what is left, and what has
/// gone. Everything that came in is twenty coins, and spending turns one over
/// onto the other stack.
class HomeCoins extends StatelessWidget {
  const HomeCoins({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :style, :held, :hasShare) = view;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final on = held == null ? null : dayName(held.day);
    final aside = style.setsSavingAside
        ? view.saved.clamp(0, math.max(0, view.kept)).toInt()
        : 0;
    final left = view.kept - aside;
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
                  on: on,
                  large: true,
                )
              : _Figure(
                  label: on == null ? 'Gone so far' : 'Gone by $on',
                  minor: view.spent,
                  color: SpendWiseColors.spend,
                  style: SpendWiseType.hero,
                  brisk: on != null,
                ),
        ),
        if (hasShare)
          Padding(
            padding: side.copyWith(top: 4),
            child: _CameIn(
              view.received,
              suffix: ' came in',
              brisk: on != null,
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
          child: CoinTable(view: view),
        ),
        Padding(
          padding: side,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, minor, color) in [
                (
                  left < 0 ? 'Overspent' : 'Left',
                  left,
                  left < 0 ? SpendWiseColors.spend : SpendWiseColors.keep,
                ),
                if (style.namesTheSaving)
                  ('Saved', aside, SpendWiseColors.mine),
                ('Gone', view.spent, SpendWiseColors.spend),
              ])
                Expanded(
                  child: hasShare || label == 'Gone'
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: _Figure(
                            label: label,
                            minor: minor,
                            color: color,
                            style: SpendWiseType.amount,
                            brisk: on != null,
                            centred: true,
                          ),
                        )
                      : const SizedBox(),
                ),
            ],
          ),
        ),
        if (!hasShare)
          Padding(
            padding: side.copyWith(top: 16),
            child: Text(
              'Nothing has come in yet, so there is no share to show. '
              'It appears once money arrives.',
              style: SpendWiseType.body,
            ),
          ),
      ],
    );
  }
}

/// A figure inside a quiet line of words.
class _CameIn extends StatelessWidget {
  const _CameIn(this.minor, {required this.suffix, required this.brisk});

  final int minor;
  final String suffix;
  final bool brisk;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    tween: IntTween(end: minor),
    duration: Motion.of(
      context,
      brisk ? Motion.quick : const Duration(milliseconds: 800),
    ),
    curve: Curves.easeOutQuint,
    builder: (context, value, _) => Text(
      '${formatMinor(value, cents: false)}$suffix',
      style: SpendWiseType.eyebrow,
    ),
  );
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.minor,
    required this.color,
    required this.style,
    required this.brisk,
    this.centred = false,
  });

  final String label;
  final int minor;
  final Color color;
  final TextStyle style;
  final bool brisk;
  final bool centred;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: centred
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      SizedBox(height: centred ? 2 : 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: brisk ? Motion.quick : const Duration(milliseconds: 800),
          style: style.copyWith(color: color),
        ),
      ),
    ],
  );
}

/// The stacks, and the finger that moves through the days.
class CoinTable extends StatefulWidget {
  const CoinTable({super.key, required this.view});

  final MonthView view;

  @override
  State<CoinTable> createState() => CoinTableState();
}

class CoinTableState extends State<CoinTable>
    with SingleTickerProviderStateMixin {
  late final _clock = CoinClock(this, _step);
  late MonthCoins _whole = MonthCoins(widget.view);

  /// The one being drawn: how the month stands while it is first told, and
  /// every day of it from then on.
  late MonthCoins _month = _whole;

  /// How many moves have been let go of, and how many should be.
  double _cursor = 0, _goal = 0;
  double _stagger = .03;

  bool _started = false;

  /// The first telling: coins fall in, rest, and then the spending begins.
  bool _entering = false;
  bool _paused = false;

  int? _day;
  double _finger = 0, _idle = 0;

  double _lamp = 0, _lampGoal = 0, _lampSpeed = 0;
  double _marked = 0, _hole = 0;

  int get _last => math.max(0, _whole.evenings.length - 1);

  Evening get _evening => _whole.evenings.isEmpty
      ? (came: 0, left: 0, saved: 0, gone: 0, marked: 0, hole: 0)
      : _whole.evenings[_day ?? _last];

  /// What the tests read, since a picture has no text.
  @visibleForTesting
  ({int left, int saved, int gone, double hole}) get standing {
    var left = 0, saved = 0, gone = 0;
    for (final move in _month.moves) {
      if (move.at < 1 || (move.after?.at ?? 0) > 0) continue;
      switch (move.to) {
        case Place.left:
          left++;
        case Place.saved:
          saved++;
        case Place.gone:
          gone++;
        case Place.air:
      }
    }
    return (left: left, saved: saved, gone: gone, hole: _hole);
  }

  @override
  void initState() {
    super.initState();
    CoinShaders.load();
    CoinShaders.ready.addListener(_begin);
    CoinShaders.failed.addListener(_begin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _begin();
  }

  void _begin() {
    if (_started || !mounted) return;
    if (Motion.reduced(context) || CoinShaders.failed.value) {
      _started = true;
      _aim();
      _settle();
    } else if (CoinShaders.ready.value != null) {
      _started = true;
      _entering = true;
      _month = MonthCoins.told(_whole);
      _aim();
      _clock.wake();
    }
  }

  @override
  void didUpdateWidget(CoinTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.view.trail, widget.view.trail)) return;
    _join();
    final next = MonthCoins(widget.view);
    // Every move the two have in common stays made; only what is new moves.
    var same = 0;
    while (same < next.moves.length &&
        same < _month.moves.length &&
        next.moves[same].sameAs(_month.moves[same])) {
      next.moves[same].at = _month.moves[same].at;
      next.moves[same].speed = _month.moves[same].speed;
      same++;
    }
    final changed = same != next.moves.length || same != _month.moves.length;
    _month = _whole = next;
    if (_day != null && _day! > _last) _day = null;
    if (!_started || !changed) return;
    _cursor = math.min(_cursor, same.toDouble());
    _aim();
    _go();
  }

  @override
  void dispose() {
    CoinShaders.ready.removeListener(_begin);
    CoinShaders.failed.removeListener(_begin);
    _clock.dispose();
    super.dispose();
  }

  /// The telling is over, or a finger did not wait for it.
  void _join() {
    if (!_entering) return;
    _entering = false;
    _month = _whole..takeOver(_month);
    _cursor = _goal = _month.moves.length.toDouble();
  }

  void _go() => Motion.reduced(context) ? _settle() : _clock.wake();

  /// Points the coins at the held day, or at now.
  void _aim({bool between = false}) {
    if (_month.ends.isEmpty) return;
    final ends = _month.ends;
    if (_entering) {
      _goal = ends.last.toDouble();
    } else if (between) {
      final a = _finger.floor(), b = _finger.ceil();
      final part = ((_finger - a - .2) / .6).clamp(0.0, 1.0);
      _goal = ends[a] + (ends[b] - ends[a]) * part;
    } else {
      _goal = ends[_day ?? _last].toDouble();
    }
    final far = (_goal - _cursor).abs();
    _stagger = math.min(_day == null ? .07 : .045, .6 / math.max(1, far));
  }

  void _settle() {
    _join();
    _aim();
    _cursor = _goal;
    for (final (i, move) in _month.moves.indexed) {
      move
        ..at = i < _goal ? 1 : 0
        ..speed = 0
        ..rested = 9;
    }
    _marked = _evening.marked.toDouble();
    _hole = _evening.hole;
    if (Motion.reduced(context)) _lampGoal = 0;
    _lamp = _lampGoal;
    _lampSpeed = 0;
    _clock.redraw();
  }

  bool _step(double dt) {
    var moving = false;
    // A finger that stops between two evenings belongs to the nearer one.
    if (_day != null && _idle < .12) {
      _idle += dt;
      moving = true;
      if (_idle >= .12) _aim();
    }

    final moves = _month.moves;
    final brisk = homeReturnRevision.value > 0 ? .7 : 1.0;
    if (_cursor != _goal) {
      moving = true;
      var wait = _stagger, until = _goal;
      if (_entering) {
        final next = _cursor.floor().clamp(0, moves.length - 1);
        until = next + 1.0;
        if (moves[next].from == Place.air) {
          wait = brisk * math.min(.034, .7 / moves.length);
        } else {
          wait = brisk * math.min(.1, .7 / math.max(1, _goal - _firstSpend));
          // Nothing is spent until all that came in has come to rest.
          _paused |=
              next == 0 ||
              moves[next - 1].at == 1 && moves[next - 1].rested > .2;
          if (!_paused) wait = double.infinity;
        }
      }
      _cursor = _cursor < _goal
          ? math.min(until, _cursor + dt / wait)
          : math.max(_goal, _cursor - dt / wait);
    }

    for (var i = 0; i < moves.length; i++) {
      final move = moves[i];
      if (move.rested < .5) {
        move.rested += dt;
        moving = true;
      }
      final aim = _goal >= i + 1
          ? (_cursor > i ? 1.0 : move.at)
          : _goal <= i
          ? (_cursor < i + 1 ? 0.0 : move.at)
          : _goal - i;
      if (move.at == aim) {
        move.speed = 0;
        continue;
      }
      moving = true;
      if (aim > move.at && (move.before?.at ?? 1) < 1) continue;
      if (aim < move.at && (move.after?.at ?? 0) > 0) continue;
      final falls = move.from == Place.air || move.to == Place.air;
      final top =
          1 /
          (falls
              ? .25
              : _day != null
              ? .3
              : _entering
              ? .58 * brisk
              : .46);
      final want = aim == 1
          ? top
          : aim == 0
          ? -top
          : ((aim - move.at) * 18).clamp(-top, top);
      move.speed = falls
          ? want
          : move.speed + (want - move.speed) * (1 - math.exp(-dt * 22));
      final before = move.at;
      move.at = (before + move.speed * dt).clamp(0.0, 1.0);
      if (aim > 0 && aim < 1 && (aim - move.at).abs() < .002) move.at = aim;
      if ((move.at == 1 || move.at == 0) && move.at != before) {
        move
          ..rested = 0
          ..speed = 0;
      }
    }

    double chase(double from, double to, double rate) {
      if (from == to) return to;
      moving = true;
      final next = from + (to - from) * (1 - math.exp(-dt * rate));
      return (next - to).abs() < .004 ? to : next;
    }

    _marked = chase(_marked, _evening.marked.toDouble(), 10);
    _hole = chase(_hole, _evening.hole, 9);
    // Under the finger the lamp is the finger; let go, it swings back.
    if (_day != null) {
      _lamp = chase(_lamp, _lampGoal, 40);
    } else if ((_lamp - _lampGoal).abs() > .002 || _lampSpeed.abs() > .01) {
      moving = true;
      _lampSpeed += (52 * (_lampGoal - _lamp) - 10 * _lampSpeed) * dt;
      _lamp += _lampSpeed * dt;
    }
    if (!moving) _settle();
    return moving;
  }

  int get _firstSpend =>
      math.max(0, _month.moves.indexWhere((move) => move.from != Place.air));

  void _touch(double x, double width) {
    _join();
    final along = (x - _reach) / (width - 2 * _reach);
    _finger = (along * math.max(1, widget.view.days - 1)).clamp(
      0.0,
      _last.toDouble(),
    );
    _lampGoal = (along.clamp(0.0, 1.0) - .5) * 1.7;
    _idle = 0;
    final day = _finger.round();
    if (day != _day) {
      _day = day;
      HapticFeedback.selectionClick();
      widget.view.onDay(day);
    }
    _aim(between: true);
    _go();
  }

  static const _reach = 40.0;

  void _release() {
    if (_day == null) return;
    _day = null;
    _lampGoal = 0;
    _lampSpeed = 0;
    _aim();
    _go();
    widget.view.onDay(null);
  }

  void _stepBy(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    if (next >= _last) return _release();
    _join();
    _day = next;
    _idle = 1;
    _aim();
    _go();
    widget.view.onDay(next);
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final height = (view.height * 1.24).clamp(236.0, 320.0);
    final picture = RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _TablePainter(
          this,
          1 / MediaQuery.devicePixelRatioOf(context),
        ),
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
        builder: (context, space) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) =>
              _touch(d.localPosition.dx, space.maxWidth),
          onHorizontalDragUpdate: (d) =>
              _touch(d.localPosition.dx, space.maxWidth),
          onHorizontalDragEnd: (_) => _release(),
          // A tap holds a day so it can be read; tapping it again lets go.
          onTapUp: (d) {
            final before = _day;
            _touch(d.localPosition.dx, space.maxWidth);
            if (before != null && before == _day) _release();
          },
          child: picture,
        ),
      ),
    );
  }
}

class _TablePainter extends CustomPainter with GroundAware {
  _TablePainter(this.state, this.pixel)
    : super(repaint: Listenable.merge([state._clock, CoinShaders.ready]));

  final CoinTableState state;
  final double pixel;

  static final _coin = Coin();
  static final _over = Coin();

  /// Smoothed 0..1 between [a] and [b].
  static double _ease(double t, [double a = 0, double b = 1]) {
    final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static Color _tone(Place place) => switch (place) {
    Place.gone => SpendWiseColors.spend,
    Place.saved => SpendWiseColors.mine,
    _ => SpendWiseColors.keep,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final three = state.widget.view.style.namesTheSaving;
    final places = [Place.left, if (three) Place.saved, Place.gone];
    const gutter = SpendWiseTheme.gutter;
    final wide = (size.width - 2 * gutter) / places.length;
    final radius = math.min(wide * .425, 76.0);
    const elevation = .42;
    final sin = math.sin(elevation), cos = math.cos(elevation);
    final floor = size.height - radius * sin - 20;
    final room = floor - radius * sin - 26;
    final stage = CoinStage(
      radius: radius,
      thickness: math.min(room / MonthCoins.count / cos, radius * .2),
      elevation: elevation,
      pixel: pixel,
      lamp: state._lamp,
    );
    final thick = stage.thickness;
    Offset foot(Place place) =>
        Offset(gutter + wide * (places.indexOf(place) + .5), floor);

    final stood = {for (final place in places) place: 0.0};
    final top = <Place, CoinMove>{};
    final flying = <CoinMove>[];
    final resting = <CoinMove>[];
    for (final move in state._month.moves) {
      if (move.at == 0 || (move.after?.at ?? 0) > 0) continue;
      if (stood.containsKey(move.to)) {
        stood[move.to] = stood[move.to]! + move.at;
      }
      if (stood.containsKey(move.from)) {
        stood[move.from] = stood[move.from]! + 1 - move.at;
      }
      if (move.at < 1) {
        flying.add(move);
      } else if (move.to != Place.air) {
        resting.add(move);
        if (move.toSlot >= (top[move.to]?.toSlot ?? 0)) top[move.to] = move;
      }
    }

    for (final place in places) {
      paintPlace(
        canvas,
        stage,
        foot(place),
        height: stood[place]! * thick,
        presence: math.min(1, stood[place]!),
        hole: place == Place.left ? state._hole * thick : 0,
      );
    }

    // A flight over the top of a stack throws its shadow there.
    final hover = <Place, Coin>{};
    for (final move in flying) {
      _fly(move, _over, stage, foot, places);
      for (final place in places) {
        final under = top[place];
        if (under == null) continue;
        final dx = _over.x - foot(place).dx;
        final gap = _over.height - (under.toSlot + 1) * thick;
        if (dx.abs() > radius * 2 || gap < -thick) continue;
        final known = hover[place];
        if (known != null && known.aboveGap < gap) continue;
        hover[place] = Coin()
          ..aboveX = dx
          ..aboveNear = _over.near
          ..aboveGap = math.max(0, gap)
          ..aboveSolid = _over.alpha * _over.ay.abs();
      }
    }

    resting.sort((a, b) => a.toSlot.compareTo(b.toSlot));
    for (final place in places) {
      for (final move in resting) {
        if (move.to != place) continue;
        final covered = move != top[place];
        final (dx, dz) = _rest(place, move.toSlot, radius);
        _coin
          ..lie()
          ..x = dx
          ..near = dz
          ..height = move.toSlot * thick
          ..spin = _turn(place, move.toSlot)
          ..device = covered ? 0 : 1
          ..covered = covered
          ..dim = 1 - .30 * math.exp(-move.toSlot * .8);
        if (covered) {
          final (ax, az) = _rest(place, move.toSlot + 1, radius);
          _coin
            ..aboveX = ax - dx
            ..aboveNear = az - dz
            ..aboveSolid = 1;
        } else if (hover[place] case final over?) {
          _coin
            ..aboveX = over.aboveX - dx
            ..aboveNear = over.aboveNear - dz
            ..aboveGap = over.aboveGap
            ..aboveSolid = over.aboveSolid;
        }
        _ring(move, _coin, radius);
        var tone = _tone(place);
        if (place == Place.left && state._marked > 0) {
          tone = Color.lerp(
            tone,
            SpendWiseColors.mine,
            (state._marked - move.toSlot).clamp(0.0, 1.0),
          )!;
        }
        _coin.top = _coin.under = _coin.side = tone;
        paintCoin(canvas, stage, foot(place), _coin);
      }
    }

    // Nearest the end of its flight is highest over there, and lowest here.
    flying.sort(
      (a, b) => a.at > .5 && b.at > .5
          ? a.toSlot.compareTo(b.toSlot)
          : a.at.compareTo(b.at),
    );
    for (final move in flying) {
      _fly(move, _coin, stage, foot, places);
      paintCoin(canvas, stage, Offset(0, floor), _coin);
    }
  }

  /// Coins are set down by hand, so none sits exactly over the last.
  static (double, double) _rest(Place place, int slot, double radius) {
    final (x, z) = untidy(place.index * 31 + slot);
    return (x * radius * .028, z * radius * .03);
  }

  static double _turn(Place place, int slot) =>
      untidy(place.index * 17 + slot + 5).$1 * .22;

  /// The little ringing after a coin touches down.
  static void _ring(CoinMove move, Coin coin, double radius) {
    if (move.rested >= .5) return;
    final fade = math.exp(-move.rested * 11) * (1 - move.rested * 2);
    final lean = .085 * fade * math.cos(move.rested * 46);
    final (dx, dz) = untidy(move.coin);
    coin
      ..lean(lean * (dx < 0 ? -1 : 1), lean * dz)
      ..height += radius * lean.abs() * .8;
  }

  /// Where a coin is, part of the way through its move.
  static void _fly(
    CoinMove move,
    Coin coin,
    CoinStage stage,
    Offset Function(Place) foot,
    List<Place> places,
  ) {
    final t = move.at, radius = stage.radius, thick = stage.thickness;
    coin.lie();
    if (move.from == Place.air || move.to == Place.air) {
      final lands = move.from == Place.air;
      final place = lands ? move.to : move.from;
      final slot = lands ? move.toSlot : move.fromSlot;
      final near = lands ? t : 1 - t;
      final (dx, dz) = _rest(place, slot, radius);
      final (rx, rz) = untidy(move.coin + 7);
      coin
        ..lean(rx * .16 * (1 - near), rz * .16 * (1 - near))
        ..x = foot(place).dx + dx
        ..near = dz
        ..height =
            slot * thick +
            (14 + (MonthCoins.count - slot) * thick).clamp(14, 72) *
                (1 - near * near)
        ..spin = _turn(place, slot) + (1 - near) * .9
        ..device = 1
        ..alpha = _ease(near, 0, .55)
        ..top = _tone(place)
        ..under = _tone(place)
        ..side = _tone(place);
      return;
    }
    final (ax, az) = _rest(move.from, move.fromSlot, radius);
    final (bx, bz) = _rest(move.to, move.toSlot, radius);
    final from = foot(move.from).dx + ax, to = foot(move.to).dx + bx;
    final along = _ease(t);
    final over = (to - from).sign * math.pi * _ease(t, .14, .88);
    final turned = _turn(move.from, move.fromSlot);
    final h0 = move.fromSlot * thick, h1 = move.toSlot * thick;
    coin
      ..x = from + (to - from) * along
      ..near = az + (bz - az) * along + radius * .3 * math.sin(math.pi * t)
      ..height = h0 + (h1 - h0) * along + radius * 3.4 * t * (1 - t)
      ..ax = math.sin(over)
      ..ay = math.cos(over)
      ..az = 0
      ..spin = turned + (_turn(move.to, move.toSlot) - turned) * along
      ..device = 1
      ..top = _tone(move.from)
      ..under = _tone(move.to)
      ..side = Color.lerp(_tone(move.from), _tone(move.to), _ease(t, .2, .8))!;
  }

  @override
  bool shouldRepaint(_TablePainter old) =>
      groundMoved(old) || old.state != state || old.pixel != pixel;
}
