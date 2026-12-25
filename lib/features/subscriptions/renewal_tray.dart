import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../domain/subscriptions/subscription.dart';

/// The weeks ahead as a glazed tray with a well for every day, and in a day's
/// well a coin for each subscription that takes its money then.
///
/// One that is only a guess lies in its likely day as a ghost, with no metal to
/// it, and drops in as a coin once it is said to be one.
///
/// It is a calendar first: Monday to Sunday, today in the top row. The next
/// one due stands a little proud of its well. Drag across the days and coins
/// rise to the finger, the way they would off a sprung tray.
class RenewalTray extends StatefulWidget {
  const RenewalTray({
    super.key,
    required this.today,
    required this.renewals,
    required this.face,
    required this.held,
    required this.onHold,
    required this.describe,
  });

  final DateTime today;

  /// What renews, by days from today.
  final Map<int, List<Subscription>> renewals;
  final Widget Function(Subscription item, double size) face;

  /// The day being read, as days from today.
  final int? held;
  final ValueChanged<int?> onHold;
  final String Function(int? day) describe;

  static const weeks = 5;

  /// Days it has wells for, counting today.
  static int daysFrom(DateTime today) => weeks * 7 - (today.weekday - 1);

  @override
  State<RenewalTray> createState() => RenewalTrayState();
}

class RenewalTrayState extends State<RenewalTray>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _moved = _Bell();
  final _stacks = <int, _Stack>{};
  final _ring = _Ring();
  Duration _last = Duration.zero;
  bool _started = false;

  /// Where the finger is, while one is dragging.
  Offset? _finger;
  late _Grid _grid;

  int get _next => [
    for (final MapEntry(:key, :value) in widget.renewals.entries)
      if (value.any((item) => item.sure)) key,
  ].fold(1 << 20, math.min);

  @visibleForTesting
  bool get moving => _ticker.isActive;

  /// The middle of a day's well, on the screen.
  @visibleForTesting
  Offset centreOf(int day) => (context.findRenderObject()! as RenderBox)
      .localToGlobal(_grid.centre(day));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _fill();
  }

  @override
  void didUpdateWidget(RenewalTray oldWidget) {
    super.didUpdateWidget(oldWidget);
    _fill();
    if (oldWidget.held != widget.held) _wake();
  }

  /// Gives every new day's coins somewhere to fall from.
  void _fill() {
    final days = widget.renewals.keys.toList()..sort();
    _stacks.removeWhere((day, _) => !widget.renewals.containsKey(day));
    var wait = .12;
    for (final day in days) {
      final keys = widget.renewals[day]!
          .map((item) => '${item.key} ${item.sure}')
          .join('\n');
      if (_stacks[day]?.keys == keys) continue;
      _stacks[day] = _Stack(keys, wait);
      wait += math.min(.05, .5 / days.length);
    }
    _wake();
  }

  void _wake() {
    if (Motion.reduced(context)) {
      _ring.settle(widget.held);
      for (final MapEntry(key: day, value: stack) in _stacks.entries) {
        stack.settle(_target(day));
      }
      _moved.ring();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// How far out of its well a day's stack wants to be.
  double _target(int day) {
    final held = widget.held;
    if (held == null) return day == _next ? .32 : 0;
    if (_finger case final finger?) {
      final away =
          (_grid.centre(day) - finger).distanceSquared /
          (_grid.cell * _grid.cell);
      return math.max(day == held ? .8 : 0, math.exp(-away * 1.5));
    }
    return day == held ? 1 : 0;
  }

  void _tick(Duration now) {
    // A dropped frame slows the coins; it never throws them.
    var left = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    var moving = true;
    while (left > 0 && moving) {
      final dt = math.min(left, 1 / 240);
      left -= dt;
      moving = _ring.step(dt, widget.held, _grid);
      for (final MapEntry(key: day, value: stack) in _stacks.entries) {
        moving = stack.step(dt, _target(day)) || moving;
      }
    }
    if (!moving) _ticker.stop();
    _moved.ring();
  }

  void _touch(Offset at) {
    _finger = at;
    final day = _grid.dayAt(at);
    if (day != widget.held) {
      HapticFeedback.selectionClick();
      widget.onHold(day);
    }
    _wake();
  }

  void _release() {
    if (_finger == null) return;
    _finger = null;
    widget.onHold(null);
    _wake();
  }

  /// A screen reader goes from one renewal to the next, not day by day.
  int? _step(int by) {
    final stops = [null, ...widget.renewals.keys.toList()..sort()];
    final at = stops.indexOf(widget.held);
    return stops[(at + by).clamp(0, stops.length - 1)];
  }

  @override
  void dispose() {
    _ticker.dispose();
    _moved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final grid = _grid = _Grid(space.maxWidth, widget.today.weekday - 1);
      final coins = [
        for (final day in widget.renewals.keys)
          ..._coinsOf(day, widget.renewals[day]!),
      ];
      return Semantics(
        slider: true,
        label: 'Days ahead',
        value: widget.describe(widget.held),
        increasedValue: widget.describe(_step(1)),
        decreasedValue: widget.describe(_step(-1)),
        onIncrease: () => widget.onHold(_step(1)),
        onDecrease: () => widget.onHold(_step(-1)),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) => _touch(d.localPosition),
          onHorizontalDragUpdate: (d) => _touch(d.localPosition),
          onHorizontalDragEnd: (_) => _release(),
          onHorizontalDragCancel: _release,
          // A tap holds a day so it can be read; tapping it again lets go.
          onTapUp: (d) {
            final day = grid.dayAt(d.localPosition);
            HapticFeedback.selectionClick();
            widget.onHold(day == widget.held ? null : day);
          },
          child: SizedBox(
            height: grid.height,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _TrayPainter(grid),
                      child: _Dates(
                        grid: grid,
                        today: widget.today,
                        taken: widget.renewals.keys.toSet(),
                      ),
                    ),
                  ),
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _CastPainter(grid, coins, _ring, _moved),
                      child: Flow(
                        clipBehavior: Clip.none,
                        delegate: _CoinFlow(grid, coins, _moved),
                        children: [
                          for (final coin in coins)
                            _Token(
                              ghost: coin.isGhost,
                              child: coin.item == null
                                  ? _More(coin.more)
                                  : widget.face(
                                      coin.item!,
                                      grid.coin * 2 * coin.size - 3,
                                    ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Iterable<_Coin> _coinsOf(int day, List<Subscription> items) sync* {
    final stack = _stacks[day]!;
    final shown = items.length > 3 ? 2 : items.length;
    final places = _places[math.min(items.length, 3) - 1];
    for (final (i, item) in items.take(shown).indexed) {
      yield _Coin(
        day,
        stack,
        places.$1,
        places.$2[i],
        places.$2.length,
        item: item,
      );
    }
    if (items.length > shown) {
      yield _Coin(
        day,
        stack,
        places.$1,
        places.$2.last,
        places.$2.length,
        more: items.length - shown,
      );
    }
  }
}

/// One, two or three coins in a well: their size against a lone one, and
/// where they lie, in that one's radii. All of it stays inside the well.
const _places = [
  (1.0, [Offset.zero]),
  (.7, [Offset(-.28, -.12), Offset(.28, .12)]),
  (.6, [Offset(0, -.38), Offset(-.36, .24), Offset(.36, .24)]),
];

class _Coin {
  const _Coin(
    this.day,
    this.stack,
    this.size,
    this.place,
    this.among, {
    this.item,
    this.more = 0,
  });

  final int day;
  final _Stack stack;
  final double size;
  final Offset place;

  /// How many coins share the well.
  final int among;
  final Subscription? item;

  bool get isGhost => item != null && !item!.sure;

  /// How many this one stands for, when there is no room for them all.
  final int more;

  double get scale => 1 + .17 * stack.lift;

  /// Where it lies in the well. Raised, the coins of one day part into a row
  /// so that each can be read, kept clear of the tray's sides.
  Offset foot(_Grid grid) {
    final centre = grid.centre(day);
    final step = (among == 2 ? 1.36 : 1.14) * grid.coin;
    final apart = place.dx.sign * step * (among == 2 ? .5 : 1);
    final reach = (among - 1) / 2 * step + size * 1.2 * grid.coin;
    final row = Offset(
      centre.dx.clamp(reach + 4, grid.width - reach - 4) + apart,
      centre.dy,
    );
    return Offset.lerp(
      centre + place * grid.coin,
      row,
      among == 1 ? 0 : stack.lift.clamp(0, 1),
    )!;
  }

  Offset head(_Grid grid) => foot(grid) - Offset(0, 4 * stack.lift);
}

/// The coins of one day, which rise and fall as one.
class _Stack {
  _Stack(this.keys, this.wait);

  final String keys;

  /// Seconds before it is let go.
  double wait;
  double lift = 1.7;
  double _speed = 0;
  double shown = 0;

  void settle(double target) {
    wait = _speed = 0;
    lift = target;
    shown = 1;
  }

  bool step(double dt, double target) {
    if (wait > 0) {
      wait -= dt;
      return true;
    }
    shown = math.min(1, shown + dt * 9);
    _speed += ((target - lift) * 620 - _speed * 27) * dt;
    lift += _speed * dt;
    // The floor of the well, which gives a little back.
    if (lift < 0) {
      lift = 0;
      _speed *= -.3;
    }
    if (shown == 1 && _speed.abs() < .02 && (target - lift).abs() < .002) {
      settle(target);
      return false;
    }
    return true;
  }
}

/// The mark on the day being read. It slides from one well to the next.
class _Ring {
  Offset? at;
  Offset _speed = Offset.zero;
  double shown = 0;

  void settle(int? held) {
    shown = held == null ? 0 : 1;
    at = null;
  }

  bool step(double dt, int? held, _Grid grid) {
    final to = held == null ? 0.0 : 1.0;
    if (held != null) {
      final target = grid.centre(held);
      final now = shown == 0 ? target : at ?? target;
      _speed += ((target - now) * 1500 - _speed * 64) * dt;
      at = now + _speed * dt;
      if (_speed.distance < 1 && (target - at!).distance < .1) {
        at = target;
        _speed = Offset.zero;
      }
    } else {
      _speed = Offset.zero;
    }
    final step = dt * 8;
    shown += (to - shown).clamp(-step, step);
    return shown != to || _speed != Offset.zero;
  }
}

class _Bell extends ChangeNotifier {
  void ring() => notifyListeners();
}

/// Where each day lies.
@immutable
class _Grid {
  const _Grid(this.width, this.lead);

  final double width;

  /// Days of the first week already gone.
  final int lead;

  static const _side = 9.0, _head = 36.0, _foot = 6.0, lip = 4.0;

  double get cell => (width - _side * 2) / 7;
  double get _row => cell + 11;
  double get well => cell * .43;
  double get coin => well - 1.5;
  double get height => _head + _row * RenewalTray.weeks + _foot + lip;
  int get days => RenewalTray.weeks * 7 - lead;

  Offset centre(int day) {
    final at = day + lead;
    return Offset(
      _side + cell * (at % 7 + .5),
      _head + _row * (at ~/ 7) + cell / 2,
    );
  }

  int dayAt(Offset at) {
    final column = ((at.dx - _side) / cell).floor().clamp(0, 6);
    final week = ((at.dy - _head) / _row).floor().clamp(
      0,
      RenewalTray.weeks - 1,
    );
    return (week * 7 + column - lead).clamp(0, days - 1);
  }

  @override
  bool operator ==(Object other) =>
      other is _Grid && other.width == width && other.lead == lead;

  @override
  int get hashCode => Object.hash(width, lead);
}

/// The days' own numbers. One under a coin moves out below it.
class _Dates extends StatelessWidget {
  const _Dates({required this.grid, required this.today, required this.taken});

  final _Grid grid;
  final DateTime today;
  final Set<int> taken;

  @override
  Widget build(BuildContext context) {
    final small = SpendWiseType.metaTight.copyWith(height: 1.05);
    Widget at(Offset centre, Widget child, {double tall = 20}) =>
        Positioned.fromRect(
          rect: Rect.fromCenter(center: centre, width: grid.cell, height: tall),
          child: Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        );
    return Stack(
      children: [
        for (final (i, letter) in 'MTWTFSS'.characters.indexed)
          at(
            Offset(grid.centre(i - grid.lead).dx, 21),
            Text(letter, style: small),
          ),
        for (var day = -grid.lead; day < grid.days; day++)
          () {
            final date = DateTime(today.year, today.month, today.day + day);
            // The month is named where it turns.
            final turns = date.day == 1;
            if (taken.contains(day)) {
              return at(
                grid.centre(day) + Offset(0, grid.well + 8.5),
                Text(
                  day == 0
                      ? 'Today'
                      : DateFormat(turns ? 'd MMM' : 'd').format(date),
                  style: small.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: SpendWiseColors.fg,
                  ),
                ),
                tall: 14,
              );
            }
            return at(
              grid.centre(day),
              Text(
                turns ? DateFormat('MMM\nd').format(date) : '${date.day}',
                textAlign: TextAlign.center,
                style: small.copyWith(
                  fontSize: turns ? 11 : 13,
                  fontWeight: day == 0 ? FontWeight.w700 : FontWeight.w500,
                  color: day == 0
                      ? SpendWiseColors.bg
                      : SpendWiseColors.dim.withValues(alpha: day < 0 ? .5 : 1),
                ),
              ),
              tall: 26,
            );
          }(),
      ],
    );
  }
}

/// The tray itself, which never moves: a slab with a lip, and its wells, lit
/// from above.
class _TrayPainter extends CustomPainter with GroundAware {
  _TrayPainter(this.grid);

  final _Grid grid;

  @override
  void paint(Canvas canvas, Size size) {
    final light = SpendWiseColors.ground.isLight;
    final fg = SpendWiseColors.fg, raised = SpendWiseColors.surfaceRaised;
    const black = Colors.black, white = Colors.white;
    final slab = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - _Grid.lip),
      const Radius.circular(22),
    );
    final top = light ? white : Color.lerp(raised, fg, .085)!;
    final low = Color.lerp(light ? white : raised, fg, .03)!;
    canvas
      ..drawRRect(
        slab.shift(const Offset(0, 9)).deflate(5),
        Paint()
          ..color = black.withValues(alpha: light ? .10 : .42)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..drawRRect(
        slab.shift(const Offset(0, _Grid.lip)),
        Paint()
          ..color = light
              ? Color.lerp(white, fg, .19)!
              : Color.lerp(raised, black, .3)!,
      )
      ..drawRRect(
        slab,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [top, low],
          ).createShader(slab.outerRect),
      )
      ..drawRRect(
        slab.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              white.withValues(alpha: light ? 1 : .17),
              white.withValues(alpha: light ? .5 : .03),
            ],
          ).createShader(slab.outerRect),
      );

    final r = grid.well;
    final box = Rect.fromCircle(center: Offset.zero, radius: r);
    final hollow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: light
            ? [Color.lerp(white, fg, .15)!, Color.lerp(white, fg, .05)!]
            : [
                Color.lerp(raised, black, .62)!,
                Color.lerp(raised, black, .16)!,
              ],
      ).createShader(box);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          black.withValues(alpha: light ? .10 : .34),
          white.withValues(alpha: 0),
          white.withValues(alpha: light ? 1 : .16),
        ],
        stops: const [0, .5, 1],
      ).createShader(box);
    for (var day = 0; day < grid.days; day++) {
      final centre = grid.centre(day);
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..drawCircle(Offset.zero, r, hollow)
        ..drawCircle(Offset.zero, r, rim);
      if (day == 0) {
        canvas.drawCircle(Offset.zero, r * .72, Paint()..color = fg);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TrayPainter old) => groundMoved(old) || old.grid != grid;
}

/// What moves under the coins: their shadows, and the mark on the day held.
class _CastPainter extends CustomPainter with GroundAware {
  _CastPainter(this.grid, this.coins, this.ring, Listenable moved)
    : super(repaint: moved);

  final _Grid grid;
  final List<_Coin> coins;
  final _Ring ring;

  static final _soft = const RadialGradient(
    colors: [Colors.black, Colors.black, Colors.transparent],
    stops: [0, .55, 1],
  ).createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
  final _paint = Paint()..shader = _soft;

  @override
  void paint(Canvas canvas, Size size) {
    final deep = SpendWiseColors.ground.isLight ? .3 : .62;
    for (final coin in coins) {
      if (coin.isGhost) continue;
      final lift = coin.stack.lift;
      final centre = coin.foot(grid) + Offset(0, 2 + 9 * lift);
      final reach = grid.coin * coin.size * (1.16 + .2 * lift);
      _paint.color = Colors.black.withValues(
        alpha: (deep * (1 - .3 * lift) * coin.stack.shown).clamp(0, 1),
      );
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..scale(reach)
        ..drawCircle(Offset.zero, 1, _paint)
        ..restore();
    }
    if (ring.at case final at? when ring.shown > 0) {
      canvas.drawCircle(
        at,
        grid.well + 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = SpendWiseColors.fg.withValues(alpha: ring.shown),
      );
    }
  }

  @override
  bool shouldRepaint(_CastPainter old) =>
      groundMoved(old) || old.grid != grid || old.coins != coins;
}

class _CoinFlow extends FlowDelegate {
  _CoinFlow(this.grid, this.coins, Listenable moved) : super(repaint: moved);

  final _Grid grid;
  final List<_Coin> coins;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(grid.coin * 2 * coins[i].size));

  @override
  void paintChildren(FlowPaintingContext context) {
    for (var i = 0; i < coins.length; i++) {
      final coin = coins[i];
      if (coin.stack.shown == 0) continue;
      final half = grid.coin * coin.size * coin.scale;
      final corner = coin.head(grid) - Offset(half, half);
      context.paintChild(
        i,
        opacity: coin.stack.shown,
        transform: Matrix4.diagonal3Values(coin.scale, coin.scale, 1)
          ..setTranslationRaw(corner.dx, corner.dy, 0),
      );
    }
  }

  @override
  bool shouldRelayout(_CoinFlow old) => old.grid != grid || old.coins != coins;

  @override
  bool shouldRepaint(_CoinFlow old) => old.grid != grid || old.coins != coins;
}

/// A company's icon struck on a coin: a metal rim round it, and an edge.
class _Token extends StatelessWidget {
  const _Token({required this.child, required this.ghost});

  final Widget child;
  final bool ghost;

  @override
  Widget build(BuildContext context) => ghost
      ? Center(child: Opacity(opacity: .45, child: child))
      : CustomPaint(
          painter: _TokenPainter(),
          child: Center(child: child),
        );
}

class _TokenPainter extends CustomPainter with GroundAware {
  @override
  void paint(Canvas canvas, Size size) {
    final light = SpendWiseColors.ground.isLight;
    final dark = light ? SpendWiseColors.fg : SpendWiseColors.bg;
    final box = Offset.zero & size;
    final r = size.width / 2;
    canvas
      ..drawCircle(
        box.center + const Offset(0, 2),
        r,
        Paint()..color = Color.lerp(Colors.white, dark, light ? .42 : .72)!,
      )
      ..drawCircle(
        box.center,
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(Colors.white, dark, light ? 0 : .12)!,
              Color.lerp(Colors.white, dark, light ? .24 : .55)!,
            ],
          ).createShader(box),
      );
  }

  @override
  bool shouldRepaint(_TokenPainter old) => groundMoved(old);
}

class _More extends StatelessWidget {
  const _More(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(1.5),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: SpendWiseColors.surfaceRaised,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          '+$count',
          textScaler: TextScaler.noScaling,
          style: SpendWiseType.metaTight.copyWith(
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w600,
            color: SpendWiseColors.fg,
          ),
        ),
      ),
    ),
  );
}
