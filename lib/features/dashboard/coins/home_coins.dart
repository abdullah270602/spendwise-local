import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/steady_drag.dart';
import '../../../app/money_words.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/currency_kit.dart';
import '../../../widgets/money_figure.dart';
import '../../../widgets/shape_kit.dart';
import '../month_trail.dart';
import '../month_view.dart';
import 'coin_kit.dart';
import 'home_stood.dart';
import 'month_coins.dart';

/// The month in coins. Everything that came in is twenty of them: some are
/// left, some have gone, and what was lent or put away stands a little behind.
class HomeCoins extends StatefulWidget {
  const HomeCoins({
    super.key,
    required this.view,
    this.gutter = SpendWiseTheme.gutter,
    this.figure = SpendWiseType.hero,
    this.name,
    this.within,
    this.touch = true,
  });

  final MonthView view;
  final double gutter;

  /// How large the answer is set.
  final TextStyle figure;

  /// What stretch of time this is, where the screen does not say.
  final String? name;

  /// The same, joined to the words before it: " in December". The figure is
  /// then only what is left, because something under it says what there is to
  /// spend.
  final String? within;

  /// Whether a finger can go back through the days. A preview only shows.
  final bool touch;

  @override
  State<HomeCoins> createState() => HomeCoinsState();
}

class HomeCoinsState extends State<HomeCoins> {
  int? _day;

  /// What the figures said when this was last looked at. They say it until the
  /// coins begin to move, and then count from it together with them.
  MonthSum? _was;
  bool _opened = false;

  /// The evening under the finger, or null for now.
  @visibleForTesting
  int? get day => _day;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context) || CoinShaders.failed.value) {
      _was = null;
    } else if (!_opened) {
      final was = HomeStood.of(widget.view)?.sum;
      if (was != null && widget.view.sharedBy(was) == widget.view.hasShare) {
        _was = was;
      }
    }
    _opened = true;
  }

  @override
  void didUpdateWidget(HomeCoins oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.view, was = oldWidget.view;
    if (now.figures.currency != was.figures.currency ||
        now.stretch != was.stretch ||
        now.hasShare != was.hasShare) {
      _was = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    if (_day != null && _day! >= view.trail.length) _day = null;
    final at = _was ?? view.on(_day);
    final left = view.leftOf(at);
    final held = _day != null;
    final on = held ? dayName(view.trail[_day!].day) : widget.name;
    // The label moves with the arithmetic, or one of them is lying.
    final label = !view.hasShare
        ? 'Gone'
        : left < 0
        ? 'Overspent'
        : widget.within != null
        ? 'Left'
        : view.savingOf(at) > 0
        ? 'Available'
        : 'Still yours';
    final side = EdgeInsets.symmetric(horizontal: widget.gutter);
    final aside = view.asideName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: side,
          child: Turning(
            turn: view.figures.currency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Figure(
                  label: on == null
                      ? '$label${widget.within ?? ''}'
                      : '$label, $on',
                  view: view,
                  named: view.named,
                  minor: view.hasShare ? left : at.spent,
                  style: widget.figure.copyWith(
                    color: view.hasShare && left >= 0
                        ? SpendWiseColors.fg
                        : SpendWiseColors.spend,
                  ),
                  brisk: held,
                ),
                const SizedBox(height: 4),
                view.hasShare
                    ? _CameIn(view, at, brisk: held)
                    : Text(
                        'Nothing has come in yet',
                        style: SpendWiseType.eyebrow,
                      ),
              ],
            ),
          ),
        ),
        CoinTable(
          view: view,
          gutter: widget.gutter,
          onDay: widget.touch
              ? (day) => setState(() {
                  _day = day;
                  _was = null;
                })
              : null,
          onMove: () {
            if (_was != null) setState(() => _was = null);
          },
          captions: Padding(
            padding: side,
            child: Turning(
              turn: view.figures.currency,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _caption(
                    view.hasShare && left <= 0 ? 'Nothing left' : 'Left',
                  ),
                  if (aside != null)
                    view.style.namesTheSaving &&
                            view.savingOf(view.on(null)) > 0
                        ? _caption(
                            'Saved',
                            minor: view.savingOf(at),
                            color: SpendWiseColors.mine,
                            brisk: held,
                            more: [
                              if (view.loanOf(at) case final lent when lent > 0)
                                'and ${view.words(lent)} lent',
                              if (view.exchangedOf(at) case final sold
                                  when sold > 0)
                                'and ${view.words(sold)} exchanged',
                            ],
                          )
                        : _caption(aside),
                  view.hasShare && math.max(view.figures.spent, at.spent) > 0
                      ? _caption(
                          'Gone',
                          minor: at.spent,
                          color: SpendWiseColors.spend,
                          brisk: held,
                        )
                      : _caption(view.hasShare ? 'Nothing gone' : 'Gone'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The name of the coins above it, and how much they are worth where nothing
  /// else has said so.
  Widget _caption(
    String label, {
    int? minor,
    Color? color,
    bool brisk = false,
    List<String> more = const [],
  }) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: minor == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: SpendWiseType.eyebrow,
                ),
                // Another currency may have an amount here, and turning to it
                // must not move what is touched to do so.
                if (widget.within != null) ...[
                  const SizedBox(height: 1),
                  const ExcludeSemantics(
                    child: Text('', style: SpendWiseType.amount),
                  ),
                ],
              ],
            )
          : Column(
              children: [
                _Figure(
                  label: label,
                  view: widget.view,
                  named: widget.view.marked,
                  minor: minor,
                  style: SpendWiseType.amount.copyWith(color: color),
                  brisk: brisk,
                  centred: true,
                ),
                for (final line in more)
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    style: SpendWiseType.eyebrow,
                  ),
              ],
            ),
    ),
  );
}

/// How long a figure takes: at once under a finger, in its own time otherwise.
Duration _travel(bool brisk) =>
    brisk ? Motion.quick : const Duration(milliseconds: 800);

/// A figure inside a quiet line of words.
class _CameIn extends StatelessWidget {
  const _CameIn(this.view, this.at, {required this.brisk});

  final MonthView view;
  final MonthSum at;
  final bool brisk;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    tween: IntTween(end: at.received),
    duration: Motion.of(context, _travel(brisk)),
    curve: Curves.easeOutQuint,
    builder: (context, value, _) {
      final arrived = view.arrivedOf(at);
      final said = [
        if (at.received > 0 || arrived == 0) '${view.words(value)} came in',
        if (arrived > 0) '${view.words(arrived)} exchanged',
      ].join(', ');
      return Text(
        said,
        style: SpendWiseType.eyebrow,
        semanticsLabel: view.marked ? spoken(said) : null,
      );
    },
  );
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.view,
    required this.named,
    required this.minor,
    required this.style,
    required this.brisk,
    this.centred = false,
  });

  final String label;
  final MonthView view;

  /// Whether it says which currency it is.
  final bool named;
  final int minor;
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
      SizedBox(height: centred ? 1 : 4),
      if (named)
        MoneyFigure(
          // What it is called says which side of nothing it is on.
          view.money(minor.abs()),
          cents: false,
          travel: _travel(brisk),
          style: style,
        )
      else
        FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedMinor(
            minor,
            cents: false,
            duration: _travel(brisk),
            style: style,
          ),
        ),
    ],
  );
}

/// The coins, what they are called, the days beneath, and the finger that
/// moves through them.
class CoinTable extends StatefulWidget {
  const CoinTable({
    super.key,
    required this.view,
    required this.captions,
    required this.gutter,
    this.onDay,
    this.onMove,
  });

  final MonthView view;
  final Widget captions;
  final double gutter;

  /// Told which day is under the finger, and null when it lifts. Without it
  /// the coins are a picture.
  final ValueChanged<int?>? onDay;

  /// Told when the coins stop waiting to be looked at and begin.
  final VoidCallback? onMove;

  @override
  State<CoinTable> createState() => CoinTableState();
}

class CoinTableState extends State<CoinTable>
    with SingleTickerProviderStateMixin {
  late final AppLifecycleListener _app;

  late final _clock = CoinClock(this, _step);
  late MonthCoins _whole = MonthCoins(widget.view);

  /// The one being drawn: every day of the month, or, while it is [_telling],
  /// only the way from how it stood to how it stands. The two are exchanged
  /// at rest, when they look the same, so nothing ever jumps.
  late MonthCoins _month = _whole;
  bool _telling = false;

  /// A finger, or newer figures, are waiting for the telling to be over.
  bool _hurried = false;
  MonthCoins? _pending;

  /// They are of another currency, which was asked for and is waited on.
  bool _turned = false;
  int _toldDay = 0;
  Evening _stands = nothing;

  /// How many moves have been let go of, and how many should be.
  double _cursor = 0, _goal = 0;
  double _stagger = .03;

  /// Everything takes this much of its time.
  double _pace = 1;

  /// Seconds before the first coin moves, for the screen to have arrived.
  double _hold = 0;

  /// Nothing is spent until all that came in has come to rest.
  bool _resting = false;

  bool _started = false;

  int? _day;
  double _finger = 0, _idle = 0;

  /// Where the bead on the days is, and how firmly it is held.
  double _spot = 0, _grip = 0;

  double _lamp = 0, _lampGoal = 0, _lampSpeed = 0;

  /// How far the stacks lean after the finger, and how fast.
  double _sway = 0, _swaySpeed = 0;

  double _marked = 0, _hole = 0;

  /// Whether there is a third place, and how many coins the camera takes in.
  double _third = 0, _tall = _least;

  double _sinceTap = 1;

  static const _least = 10.0;

  int get _last => math.max(0, _whole.evenings.length - 1);

  Evening get _evening =>
      _whole.evenings.isEmpty ? nothing : _whole.evenings[_day ?? _last];

  /// What the tests read, since a picture has no text.
  @visibleForTesting
  ({int left, int aside, int gone, double hole}) get standing {
    var left = 0, aside = 0, gone = 0;
    for (final move in _month.moves) {
      if (move.at < 1 || (move.after?.at ?? 0) > 0) continue;
      switch (move.to) {
        case Place.left:
          left++;
        case Place.aside:
          aside++;
        case Place.gone:
          gone++;
        case Place.air:
      }
    }
    return (left: left, aside: aside, gone: gone, hole: _hole);
  }

  /// How many coins are on their way, and how large the camera has them.
  @visibleForTesting
  ({int flying, double tall, double spot}) get motion => (
    flying: _month.moves.where((move) => move.at > 0 && move.at < 1).length,
    tall: _tall,
    spot: _spot,
  );

  @override
  void initState() {
    super.initState();
    CoinShaders.load();
    CoinShaders.ready.addListener(_begin);
    CoinShaders.failed.addListener(_begin);
    // Android may close the app from here without another word.
    _app = AppLifecycleListener(
      onHide: () {
        _remember();
        if (widget.view.memory case final whose?) HomeStood.keep(whose);
      },
    );
    _spot = _last.toDouble();
    _third = widget.view.asideName == null ? 0 : 1;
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
      _settle();
    } else if (CoinShaders.ready.value != null) {
      _started = true;
      final whose = widget.view.memory;
      final seen = HomeStood.of(widget.view)?.coins;
      _tell(seen ?? nothing);
      if (seen != null) {
        // Nothing need have changed: the light crosses the coins, and that is
        // all. The whole app opening takes longer to look at than a page.
        _pace = .7;
        _hold = HomeStood.shownBefore(whose) ? .22 : .5;
        _lamp = 1.1;
      }
      HomeStood.showing(whose);
      _tall = _reach();
      _clock.wake();
    }
  }

  @override
  void didUpdateWidget(CoinTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.view, widget.view)) return;
    final next = MonthCoins(widget.view);
    // Home is rebuilt for many reasons that are not about money.
    if (listEquals(next.evenings, (_pending ?? _whole).evenings)) {
      // Two currencies can stand alike, but not on the same days.
      return _clock.redraw();
    }
    _pending = next;
    _turned |= oldWidget.view.figures.currency != widget.view.figures.currency;
    if (!_started) {
      _whole = _month = _pending!;
      _pending = null;
      _spot = _last.toDouble();
      return;
    }
    _hurried = _telling;
    _go();
  }

  @override
  void dispose() {
    CoinShaders.ready.removeListener(_begin);
    CoinShaders.failed.removeListener(_begin);
    _app.dispose();
    _remember();
    _clock.dispose();
    super.dispose();
  }

  void _go() => Motion.reduced(context) || CoinShaders.failed.value
      ? _settle()
      : _clock.wake();

  /// Whether every coin is where it is going, so that all of it was seen.
  bool get _still =>
      _started &&
      _hold <= 0 &&
      _cursor == _goal &&
      _month.moves.indexed.every((it) => it.$2.at == (it.$1 < _goal ? 1 : 0));

  /// Keeps how this stands as what was last seen. Something that was only half
  /// told is not kept, and is told again.
  void _remember() {
    final view = widget.view, whose = view.memory;
    if (whose == null || _pending != null || _whole.evenings.isEmpty) return;
    if ((_telling || _day == null) && !_still) return;
    HomeStood(
      view.stretch,
      view.on(null),
      _whole.evenings.last,
    ).keepFor(whose, view.figures.currency);
  }

  /// Moves only the coins that stand differently now than they did.
  void _tell(Evening from) {
    final to = _evening;
    _toldDay = _day ?? _last;
    if ((from.left, from.aside, from.gone) == (to.left, to.aside, to.gone)) {
      return _stand();
    }
    _month = MonthCoins.told(from, to);
    for (final move in _month.moves.take(_month.ends.first)) {
      move.at = 1;
    }
    _cursor = _month.ends.first.toDouble();
    _telling = true;
    _resting = _hurried = false;
    _aim();
  }

  /// Every coin where [_toldDay] leaves it.
  void _stand() {
    _telling = _hurried = false;
    _pace = 1;
    _month = _whole;
    _cursor = _goal = _month.ends.isEmpty
        ? 0
        : _month.ends[math.min(_toldDay, _last)].toDouble();
    for (final (i, move) in _month.moves.indexed) {
      move
        ..at = i < _goal ? 1 : 0
        ..speed = 0
        ..rested = 9;
    }
    _stands = _whole.evenings.isEmpty
        ? nothing
        : _whole.evenings[math.min(_toldDay, _last)];
  }

  /// Points the coins at the held day, or at now.
  void _aim({bool between = false}) {
    if (_month.ends.isEmpty) return;
    final ends = _month.ends;
    if (_telling) {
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

  /// All of it over at once.
  void _settle() {
    if (_pending case final next?) _whole = next;
    _pending = null;
    _turned = false;
    _hold = 0;
    widget.onMove?.call();
    if (_day != null && _day! > _last) _day = null;
    _toldDay = _day ?? _last;
    _stand();
    _remember();
    _marked = _evening.marked.toDouble();
    _hole = _evening.hole;
    _third = widget.view.asideName == null ? 0 : 1;
    _tall = _reach();
    _spot = _toldDay.toDouble();
    _grip = _day == null ? 0 : 1;
    _lamp = _lampGoal = _lampSpeed = _sway = _swaySpeed = 0;
    _clock.redraw();
  }

  /// Nothing is moving. Whatever was waiting for that can begin.
  bool _next() {
    _telling ? _stand() : _stands = _evening;
    if (_pending case final next?) {
      _pending = null;
      _whole = next;
      if (_day != null && _day! > _last) _day = null;
      _pace = _turned ? .3 : .7;
      _hold = _turned ? 0 : .2;
      _turned = false;
      _tell(_stands);
      return true;
    }
    final before = _goal;
    _aim();
    if (_goal != before) return true;
    _remember();
    return false;
  }

  /// The tallest thing the camera has to take in.
  double _reach() {
    final now = _evening;
    var most = math.max(
      _least,
      math.max(now.left, math.max(now.aside, now.gone)).toDouble(),
    );
    final piles = [0.0, 0.0, 0.0, 0.0];
    for (final move in _month.moves) {
      if (move.at == 0 || (move.after?.at ?? 0) > 0) continue;
      piles[move.to.index]++;
      if (move.at < 1) piles[move.from.index]++;
    }
    if (_telling && !_resting) {
      final [from, to] = _month.evenings;
      piles[Place.left.index] = math.max(
        piles[Place.left.index],
        from.left + math.max(0, to.came - from.came).toDouble(),
      );
    }
    for (final place in Place.values.skip(1)) {
      most = math.max(most, piles[place.index]);
    }
    return most;
  }

  bool _step(double dt) {
    var moving = false;
    _sinceTap += dt;
    // A finger that stops between two evenings belongs to the nearer one.
    if (_day != null && _idle < .12) {
      _idle += dt;
      moving = true;
      if (_idle >= .12) _aim();
    }

    final pace = _hurried ? .3 : _pace;
    final moves = _month.moves;
    if (_hold > 0) {
      _hold = _hurried ? 0 : _hold - dt;
      moving = true;
      if (_hold <= 0) widget.onMove?.call();
    } else if (_cursor != _goal) {
      moving = true;
      var wait = _stagger, until = _goal;
      if (_telling) {
        final next = _cursor.floor().clamp(0, moves.length - 1);
        until = next + 1.0;
        final left = _goal - _month.ends.first;
        if (moves[next].from == Place.air) {
          wait = pace * math.min(.034, .7 / left);
        } else {
          wait = pace * math.min(.1, .7 / left);
          _resting |=
              next == 0 ||
              moves[next - 1].at == 1 && moves[next - 1].rested > .2 * pace;
          if (!_resting) wait = double.infinity;
        }
      }
      _cursor = _cursor < _goal
          ? math.min(until, _cursor + dt / wait)
          : math.max(_goal, _cursor - dt / wait);
    }

    var flying = false, landed = false;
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
          (_telling
              ? (falls ? .25 : .58) * pace
              : falls
              ? .25
              : _day != null
              ? .3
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
        landed = true;
        move
          ..rested = 0
          ..speed = 0;
      } else {
        flying = true;
      }
    }
    // One tap for all that land together, when the last of them does.
    if (landed && !flying && _sinceTap > .12) {
      _sinceTap = 0;
      HapticFeedback.lightImpact();
    }

    double chase(double from, double to, double rate, [double near = .004]) {
      if (from == to) return to;
      moving = true;
      final next = from + (to - from) * (1 - math.exp(-dt * rate));
      return (next - to).abs() < near ? to : next;
    }

    _marked = chase(_marked, _evening.marked.toDouble(), 10);
    _hole = chase(_hole, _evening.hole, 9);
    _tall = chase(_tall, _reach(), 7);
    _third = chase(_third, widget.view.asideName == null ? 0 : 1, 9);
    _grip = chase(_grip, _day == null ? 0 : 1, 16);
    _spot = _day != null && _idle < .12
        ? _finger
        : chase(_spot, (_day ?? _last).toDouble(), 14);
    (double, double) spring(
      double at,
      double speed,
      double to,
      double stiff,
      double drag,
    ) {
      if ((at - to).abs() < .002 && speed.abs() < .01) return (to, 0);
      moving = true;
      final next = speed + (stiff * (to - at) - drag * speed) * dt;
      return (at + next * dt, next);
    }

    // Under the finger the lamp is the finger; let go, it swings back.
    if (_day != null) {
      _lamp = chase(_lamp, _lampGoal, 40);
    } else {
      final (at, speed) = spring(_lamp, _lampSpeed, _lampGoal, 52, 10);
      _lamp = at;
      _lampSpeed = speed;
    }
    final (lean, speed) = spring(_sway, _swaySpeed, 0, 260, 15);
    _sway = lean;
    _swaySpeed = speed;
    // Newer figures wait for the coins, and not for the light to leave them.
    if (_pending != null &&
        _day == null &&
        _still &&
        _month.moves.every((move) => move.rested >= .5)) {
      return _next();
    }
    return moving || _next();
  }

  static const _inset = 6.0;

  /// The days run from here to as far from the other side.
  double get _edge => widget.gutter + _inset;

  void _touch(double x, double width) {
    final along = (x - _edge) / (width - 2 * _edge);
    final was = _finger;
    _finger = (along * math.max(1, widget.view.days - 1)).clamp(
      0.0,
      _last.toDouble(),
    );
    // The table is pulled along and the tops of the stacks are slow to follow.
    if (_day != null) {
      final pulled = (_finger - was) / math.max(1, widget.view.days - 1);
      _swaySpeed = (_swaySpeed - pulled * 110).clamp(-7.0, 7.0);
    }
    _lampGoal = (along.clamp(0.0, 1.0) - .5) * 1.7;
    _spot = _finger;
    _idle = 0;
    _hurried = _telling;
    final day = _finger.round();
    if (day != _day) {
      _day = day;
      _sinceTap = 0;
      HapticFeedback.selectionClick();
      widget.onDay!(day);
    }
    _aim(between: true);
    _go();
  }

  void _release() {
    if (_day == null) return;
    _day = null;
    _lampGoal = _lampSpeed = 0;
    _aim();
    _go();
    widget.onDay!(null);
  }

  void _stepBy(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    if (next >= _last) return _release();
    _hurried = _telling;
    _day = next;
    _idle = 1;
    _aim();
    _go();
    widget.onDay!(next);
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final picture = RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, view.height),
        painter: _TablePainter(
          this,
          1 / MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    );
    final now = view.on(null);
    String say(int minor, {bool cents = true}) =>
        spoken(view.words(minor, cents: cents));
    final summary = view.hasShare
        ? 'Of ${[if (now.received > 0) '${say(now.received)} received', if (view.arrivedOf(now) > 0) '${say(view.arrivedOf(now))} exchanged'].join(' and ')}, '
              '${say(view.leftOf(now))} is still yours and '
              '${say(now.spent)} was spent.'
        : '${say(now.spent)} has gone out and nothing has come in.';
    if (view.trail.isEmpty || widget.onDay == null) {
      return Column(
        children: [
          Semantics(label: summary, child: picture),
          widget.captions,
        ],
      );
    }

    String? describe(int i) => i < 0 || i > _last
        ? null
        : '${dayName(view.trail[i].day)}, '
              '${say(view.leftOf(view.evenings[i]), cents: false)} '
              'still yours';
    final shown = math.min(_day ?? _last, _last);
    return LayoutBuilder(
      builder: (context, space) => SteadyTouch(
        onDrag: (x) => _touch(x, space.maxWidth),
        onRelease: _release,
        // A tap holds a day so it can be read; tapping it again lets go.
        onTap: (x) {
          final before = _day;
          _touch(x, space.maxWidth);
          if (before != null && before == _day) _release();
        },
        child: Column(
          children: [
            Semantics(
              slider: true,
              label: summary,
              value: describe(shown),
              increasedValue: describe(math.min(_last, shown + 1)),
              decreasedValue: describe(math.max(0, shown - 1)),
              onIncrease: () => _stepBy(1),
              onDecrease: () => _stepBy(-1),
              child: picture,
            ),
            widget.captions,
            // The days themselves: any drag along them is about them.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragStart: (d) =>
                  _touch(d.localPosition.dx, space.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _touch(d.localPosition.dx, space.maxWidth),
              onHorizontalDragEnd: (_) => _release(),
              child: RepaintBoundary(
                child: CustomPaint(
                  size: const Size(double.infinity, 48),
                  painter: _DaysPainter(this),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The days of the period, one dot each, and the bead that is on one of them.
class _DaysPainter extends CustomPainter with GroundAware {
  _DaysPainter(this.state) : super(repaint: state._clock);

  final CoinTableState state;

  @override
  void paint(Canvas canvas, Size size) {
    final view = state.widget.view;
    final days = math.max(view.days, view.trail.length);
    if (days < 2) return;
    final from = state._edge, step = (size.width - 2 * from) / (days - 1);
    final paint = Paint();
    final y = size.height / 2;
    final bead = Offset(from + state._spot * step, y);
    final grip = state._grip;
    final clear = 5 + 3 * grip;
    for (var i = 0; i < days; i++) {
      final at = Offset(from + i * step, y);
      final far = (at.dx - bead.dx).abs();
      if (far < clear) continue;
      final day = i < view.trail.length ? view.trail[i] : null;
      final came = day != null && day.received > 0;
      final moved = day != null && (came || day.spent > 0);
      paint.color = came
          ? SpendWiseColors.keep
          : SpendWiseColors.dim.withValues(
              alpha: day == null
                  ? .22
                  : moved
                  ? .85
                  : .38,
            );
      canvas.drawCircle(at, moved ? 2.2 : 1.4, paint);
    }
    canvas.drawCircle(
      bead,
      3.2 + 2.6 * grip,
      paint..color = SpendWiseColors.fg,
    );
  }

  @override
  bool shouldRepaint(_DaysPainter old) =>
      groundMoved(old) || old.state != state;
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

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  static Color _tone(Place place) => switch (place) {
    Place.gone => SpendWiseColors.spend,
    Place.aside => SpendWiseColors.mine,
    _ => SpendWiseColors.keep,
  };

  /// The furthest back is drawn first.
  static const _places = [Place.aside, Place.left, Place.gone];

  @override
  void paint(Canvas canvas, Size size) {
    final third = _ease(state._third);
    final gutter = state.widget.gutter;
    final wide = size.width - 2 * gutter;
    const elevation = .47;
    final sin = math.sin(elevation), cos = math.cos(elevation);
    // As large as the columns allow, and no larger than leaves the tallest
    // stack its room: the camera steps back as one grows.
    final widest = _mix(
      math.min(wide * .215, 80),
      math.min(wide * .158, 72),
      third,
    );
    final deep = _mix(.18, .22, third);
    const under = 12.0, above = 16.0;
    final needed = widest * (state._tall * deep * cos + 2 * sin);
    final radius = widest * math.min(1, (size.height - under - above) / needed);
    final floor = size.height - under - radius * 1.09 * sin;
    final stage = CoinStage(
      radius: radius,
      reeds: widest,
      thickness: radius * deep,
      elevation: elevation,
      pixel: pixel,
      lamp: state._lamp,
    );
    final thick = stage.thickness;
    final feet = {
      Place.left: Offset(gutter + wide * _mix(1 / 4, 1 / 6, third), floor),
      Place.aside: Offset(gutter + wide / 2, floor - radius * .85 * sin),
      Place.gone: Offset(gutter + wide * _mix(3 / 4, 5 / 6, third), floor),
    };
    Offset foot(Place place) => feet[place]!;
    double sway(double height) =>
        state._sway *
        radius *
        math.pow(math.max(0, height) / (radius * deep * 20), 1.6);

    final stood = {for (final place in _places) place: 0.0};
    final top = <Place, CoinMove>{};
    final flying = <CoinMove>[];
    final resting = <CoinMove>[];
    for (final move in state._month.moves) {
      if (move.at == 0 || (move.after?.at ?? 0) > 0) continue;
      if (move.to != Place.air) stood[move.to] = stood[move.to]! + move.at;
      if (move.from != Place.air) {
        stood[move.from] = stood[move.from]! + 1 - move.at;
      }
      if (move.at < 1) {
        flying.add(move);
      } else if (move.to != Place.air) {
        resting.add(move);
        if (move.toSlot >= (top[move.to]?.toSlot ?? 0)) top[move.to] = move;
      }
    }

    for (final place in _places) {
      if (place == Place.aside && third < .5) continue;
      paintPlace(
        canvas,
        stage,
        foot(place),
        // A tall stack's shadow would run off the screen.
        height: math.min(stood[place]! * thick, radius * 1.1),
        presence: math.min(1, stood[place]!),
        hole: place == Place.left ? state._hole * thick : 0,
      );
    }

    // A flight over the top of a stack throws its shadow there.
    final hover = <Place, Coin>{};
    for (final move in flying) {
      _fly(move, _over, stage, foot);
      for (final place in _places) {
        final under = top[place];
        if (under == null) continue;
        final dx = _over.x - foot(place).dx;
        final gap = _over.height - (under.toSlot + 1) * thick;
        if (dx.abs() > radius * 2 || gap < -thick) continue;
        final known = hover[place];
        if (known != null && known.aboveGap < gap) continue;
        hover[place] = Coin()
          ..aboveX = dx
          ..aboveNear = _over.near - (foot(place).dy - floor) / stage.sin
          ..aboveGap = math.max(0, gap)
          ..aboveSolid = _over.alpha * _over.ay.abs();
      }
    }

    resting.sort((a, b) => a.toSlot.compareTo(b.toSlot));
    for (final place in _places) {
      // The stack beside this one, whose colour its edge picks up.
      final beside = place == Place.gone
          ? (stood[Place.aside]! > 0 ? Place.aside : Place.left)
          : place == Place.left && stood[Place.aside]! > 0
          ? Place.aside
          : place == Place.aside
          ? Place.left
          : Place.gone;
      for (final move in resting) {
        if (move.to != place) continue;
        final covered = move != top[place];
        final slot = move.toSlot;
        final (dx, dz) = _rest(place, slot, radius);
        _coin
          ..lie()
          ..x = dx + sway(slot * thick)
          ..near = dz
          ..height = slot * thick
          ..spin = _turn(place, slot)
          ..device = covered ? 0 : 1
          ..covered = covered
          ..dim = 1 - .30 * math.exp(-slot * .8)
          ..beside = _tone(beside)
          ..besideFrom =
              (foot(beside).dx > foot(place).dx ? 1 : -1) *
              (stood[beside]! - slot + .5).clamp(0.0, 1.0);
        if (covered) {
          final (ax, az) = _rest(place, slot + 1, radius);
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
            (state._marked - slot).clamp(0.0, 1.0),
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
      _fly(move, _coin, stage, foot);
      _coin.x += sway(_coin.height);
      paintCoin(canvas, stage, Offset(0, floor), _coin);
    }
  }

  /// Coins are set down by hand, so none sits exactly over the last.
  static (double, double) _rest(Place place, int slot, double radius) {
    final (x, z) = untidy(place.index * 31 + slot);
    return (x * radius * .034, z * radius * .034);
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
  ) {
    final t = move.at, radius = stage.radius, thick = stage.thickness;
    final floor = foot(Place.left).dy;
    double back(Place place) => (foot(place).dy - floor) / stage.sin;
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
        ..near = back(place) + dz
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
    final z0 = back(move.from) + az, z1 = back(move.to) + bz;
    final along = _ease(t);
    final over = (to - from).sign * math.pi * _ease(t, .14, .88);
    final turned = _turn(move.from, move.fromSlot);
    final h0 = move.fromSlot * thick, h1 = move.toSlot * thick;
    coin
      ..x = from + (to - from) * along
      ..near = z0 + (z1 - z0) * along + radius * .3 * math.sin(math.pi * t)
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
