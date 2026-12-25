import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../main.dart' show homeReturnRevision;
import '../../../widgets/entry_mark.dart';
import '../../../widgets/shape_kit.dart';
import '../../dashboard/dashboard_screen.dart';
import '../month_view.dart';
import 'flow_money.dart';
import 'flow_ribbon.dart';

/// The month as one band of lacquer. What came in enters at the top; what
/// went peels off it, each as wide as its amount, to the mark of where it
/// went; the rest runs down to the figure that says how much that is.
class HomeFlow extends StatelessWidget {
  const HomeFlow({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :style, :held, :hasShare) = view;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final on = held == null ? null : dayName(held.day);
    final answer = Padding(
      padding: side,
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
              style: SpendWiseType.hero.copyWith(color: SpendWiseColors.spend),
              brisk: held != null,
            ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        // The band runs down to the answer, unless large text would push that
        // off the first screen.
        if (_large(context)) ...[answer, const SizedBox(height: 20)],
        LayoutBuilder(
          builder: (context, space) => _Ends(
            view: view,
            // Over the marks' own names, so "Gone" heads what went.
            second: FlowPlan(
              width: space.maxWidth,
              widest: const [],
              row: 0,
              apart: 0,
            ).labelLeft,
          ),
        ),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          label: hasShare
              ? 'Of ${formatMinor(figures.received)} received, '
                    '${formatMinor(figures.kept)} is still yours and '
                    '${formatMinor(figures.spent)} was spent.'
              : '${formatMinor(figures.spent)} has gone out and nothing has '
                    'come in.',
          child: MonthRibbon(view: view),
        ),
        if (!_large(context)) answer,
      ],
    );
  }
}

bool _large(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

/// What came in, over the band; what has gone, over the branches.
class _Ends extends StatelessWidget {
  const _Ends({required this.view, required this.second});

  final MonthView view;
  final double second;

  @override
  Widget build(BuildContext context) {
    final brisk = view.held != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: SpendWiseTheme.gutter),
        SizedBox(
          width: second - SpendWiseTheme.gutter - 12,
          child: view.received > 0 || view.hasShare
              ? _Figure(
                  label: 'Came in',
                  minor: view.received,
                  style: SpendWiseType.amount,
                  brisk: brisk,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Eyebrow('Came in'),
                    const SizedBox(height: 2),
                    Text(
                      'Nothing yet',
                      style: SpendWiseType.lead.copyWith(
                        color: SpendWiseColors.dim,
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(width: 12),
        // With nothing in, the answer itself is what has gone.
        if (view.hasShare)
          Expanded(
            child: _Figure(
              label: 'Gone',
              minor: view.spent,
              style: SpendWiseType.amount.copyWith(
                color: SpendWiseColors.spend,
              ),
              brisk: brisk,
            ),
          ),
        const SizedBox(width: SpendWiseTheme.gutter),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.minor,
    required this.style,
    required this.brisk,
  });

  final String label;
  final int minor;
  final TextStyle style;
  final bool brisk;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: brisk ? Motion.quick : const Duration(milliseconds: 800),
          style: style,
        ),
      ),
    ],
  );
}

/// The band, where it goes, and the finger on it.
class MonthRibbon extends StatefulWidget {
  const MonthRibbon({super.key, required this.view});

  final MonthView view;

  @override
  State<MonthRibbon> createState() => MonthRibbonState();
}

/// One destination on the move.
class _Branch {
  final size = Weighted(0);
  final reach = Weighted(0);
  final presence = Weighted(1);
}

class MonthRibbonState extends State<MonthRibbon>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  final _redraw = ValueNotifier(0);
  Duration _last = Duration.zero;

  late FlowMoney _money;
  late FlowPlan _plan;
  final _received = Weighted(0);
  final _saved = Weighted(0);
  final _kept = Weighted(1);
  final _branches = <String, _Branch>{};
  ui.FragmentShader? _shader;

  /// Seconds since the band began to pour, or null when it has arrived.
  double? _pour;
  bool _started = false;
  int? _day;
  String? _focus;

  /// Destinations the band has reached, whose names may be shown.
  Set<String> _reached = {};

  int get _today => math.max(0, _money.received.length - 1);

  /// What the tests read, since a picture has no text: how wide what came in
  /// and each branch stand, as shares of the whole.
  @visibleForTesting
  double get received => _received.value;
  @visibleForTesting
  Map<String, double> get branches => {
    for (final MapEntry(:key, :value) in _branches.entries)
      key: value.size.value,
  };

  @override
  void initState() {
    super.initState();
    FlowShader.load();
    FlowShader.ready.addListener(_begin);
    FlowShader.failed.addListener(_begin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
    _begin();
  }

  @override
  void didUpdateWidget(MonthRibbon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
    if (_day case final day? when day > _today) return _release();
    _aim(_day?.toDouble() ?? _today.toDouble());
    if (_started) _wake();
  }

  void _read() {
    _money = FlowMoney(widget.view, named: _large(context) ? 3 : 4);
    _branches.removeWhere((name, _) => _money.to.every((d) => d.name != name));
    for (final place in _money.to) {
      _branches.putIfAbsent(place.name, _Branch.new);
    }
    if (!_branches.containsKey(_focus)) _focus = null;
  }

  void _begin() {
    if (_started || !mounted) return;
    if (Motion.reduced(context) || FlowShader.failed.value) {
      _aim(_today.toDouble());
      _settle();
      setState(() => _started = true);
    } else if (FlowShader.ready.value != null) {
      _started = true;
      _aim(_today.toDouble());
      // The band pours at its full width: it is its length that arrives.
      for (final spring in _springs) {
        spring.settle();
      }
      _pour = 0;
      _wake();
    }
  }

  Iterable<Weighted> get _springs => [
    _received,
    _saved,
    _kept,
    for (final branch in _branches.values) ...[
      branch.size,
      branch.reach,
      branch.presence,
    ],
  ];

  /// Points everything at a moment between two evenings.
  void _aim(double day) {
    if (_money.received.isEmpty) return;
    final at = day.clamp(0.0, _today.toDouble());
    final a = at.floor(), b = at.ceil();
    // An evening is a moment, so most of the way across belongs to one.
    final t = Curves.easeInOutCubic.transform(at - a);
    double between(List<int> by) => (by[a] + (by[b] - by[a]) * t) / _money.most;
    _received.target = between(_money.received);
    _saved.target = between(_money.saved);
    _kept.target = _focus == null ? 1 : _quiet;
    for (final place in _money.to) {
      final branch = _branches[place.name]!;
      branch.size.target = between(place.by);
      branch.reach.target = branch.size.target > 1e-5 ? 1 : 0;
      branch.presence.target = _focus == null || _focus == place.name
          ? 1
          : _quiet;
    }
  }

  static const _quiet = .3;

  void _wake() {
    if (Motion.reduced(context)) return _settle();
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _settle() {
    _pour = null;
    for (final spring in _springs) {
      spring.settle();
    }
    _redraw.value++;
  }

  double get _pace => homeReturnRevision.value == 0 ? 1 : 1.7;

  /// Seconds the band takes to arrive, and the light to run down it.
  static const _arrive = 1.25, _shine = 2.3;

  double get _head {
    final t = _pour;
    if (t == null) return double.infinity;
    final k = (t / _arrive).clamp(0.0, 1.0);
    return Curves.easeInOutSine.transform(k) * (_plan.foot + 170);
  }

  void _tick(Duration now) {
    // A dropped frame slows it; it never throws it.
    final dt = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    if (_pour case final t?) {
      _pour = t + dt * _pace;
      if (_pour! >= _shine) _pour = null;
    }
    final rate = _day != null ? 32.0 : 11.0;
    for (var left = dt; left > 0; left -= 1 / 240) {
      for (final spring in _springs) {
        spring.step(math.min(left, 1 / 240), rate);
      }
    }
    if (_pour == null && _springs.every((spring) => spring.still)) {
      _ticker.stop();
      _settle();
    }
    _look();
    _redraw.value++;
  }

  /// Which names the band has reached by now.
  void _look() {
    final reached = _names();
    if (setEquals(reached, _reached)) return;
    setState(() => _reached = reached);
  }

  Set<String> _names() => {
    for (final band in _bands())
      if (band.index case final i?
          when band.seen > band.length * .82 &&
              _branches[_money.to[i].name]!.size.target > 1e-5)
        _money.to[i].name,
  };

  List<Band> _bands() => _plan.bands(
    received: _received.value,
    saved: _saved.value,
    keptPresence: _kept.value,
    head: _head,
    shares: [
      for (final place in _money.to)
        if (_branches[place.name]! case final branch)
          (
            size: math.max(0, branch.size.value),
            reach: branch.reach.value.clamp(0, 1),
            presence: branch.presence.value,
            tone: place.glaze,
          ),
    ],
  );

  @override
  void dispose() {
    FlowShader.ready.removeListener(_begin);
    FlowShader.failed.removeListener(_begin);
    _ticker.dispose();
    _redraw.dispose();
    _shader?.dispose();
    super.dispose();
  }

  void _hold(double day) {
    final at = day.clamp(0.0, _today.toDouble());
    _aim(at);
    final now = at.round();
    if (now != _day) {
      _day = now;
      HapticFeedback.selectionClick();
      widget.view.onDay(now);
    }
    _wake();
  }

  void _release() {
    if (_day == null) return;
    _day = null;
    _aim(_today.toDouble());
    _wake();
    widget.view.onDay(null);
  }

  void _stepBy(int by) {
    final next = (_day ?? _today) + by;
    if (next < 0) return;
    next >= _today ? _release() : _hold(next.toDouble());
  }

  /// Brings one branch forward, or lets them all back.
  void _pick(Offset at) {
    String? found;
    if (at.dx > FlowPlan.left + _plan.trunk) {
      for (final (i, y) in _plan.slots.indexed) {
        final name = _money.to[i].name;
        if ((at.dy - y).abs() < _row(context) / 2 && _reached.contains(name)) {
          found = name;
        }
      }
    }
    if (found == null && _focus == null) return;
    HapticFeedback.selectionClick();
    setState(() => _focus = found == _focus ? null : found);
    _aim((_day ?? _today).toDouble());
    _wake();
  }

  static TextStyle get _name => SpendWiseType.eyebrow.copyWith(height: 1.25);
  static final _amount = SpendWiseType.amount.copyWith(fontSize: 17);

  /// Room for a name on two lines and the figure under it.
  static double _row(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return math.max(
      56,
      text.scale(_name.fontSize!) * _name.height! * 2 +
          text.scale(_amount.fontSize!) * _amount.height! +
          4,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      _plan = FlowPlan(
        width: space.maxWidth,
        widest: [for (final place in _money.to) place.by.last / _money.most],
        row: _row(context),
        apart: _money.spending,
        drawn: _money.overdrawn,
      );
      // At rest there is no next frame to notice what has been reached.
      if (_started && !_ticker.isActive) _reached = _names();
      final view = widget.view;
      String? describe(int i) => i < 0 || i > _today || view.trail.isEmpty
          ? null
          : '${dayName(view.trail[i].day)}, '
                '${formatMinor(view.trail[i].kept, cents: false)} still yours';
      final shown = _day ?? _today;
      double day(Offset at) =>
          (at.dx - SpendWiseTheme.gutter) /
          (space.maxWidth - 2 * SpendWiseTheme.gutter) *
          _today;
      return SizedBox(
        height: _plan.foot + 24,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                slider: true,
                value: describe(shown),
                increasedValue: describe(math.min(_today, shown + 1)),
                decreasedValue: describe(math.max(0, shown - 1)),
                onIncrease: () => _stepBy(1),
                onDecrease: () => _stepBy(-1),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onHorizontalDragStart: (d) => _hold(day(d.localPosition)),
                  onHorizontalDragUpdate: (d) => _hold(day(d.localPosition)),
                  onHorizontalDragEnd: (_) => _release(),
                  onHorizontalDragCancel: _release,
                  onTapUp: (d) => _pick(d.localPosition),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _RibbonPainter(
                        this,
                        MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            for (final (i, place) in _money.to.indexed) _label(i, place),
          ],
        ),
      );
    },
  );

  Widget _label(int i, Destination place) {
    final row = _row(context);
    final day = math.min(widget.view.day ?? _today, _today);
    final shown = _reached.contains(place.name);
    final focused = _focus == place.name;
    final whole = _money.received[day];
    final by = place.by[day];
    final share = whole > 0
        ? '${_percent(by / whole)} of what\ncame in'
        : '${_percent(by / math.max(1, widget.view.spent))} of what\nwent';
    return Positioned(
      key: ValueKey(place.name),
      left: _plan.markLeft,
      right: SpendWiseTheme.gutter,
      top: _plan.slots[i] - row / 2,
      height: row,
      child: IgnorePointer(
        child: ExcludeSemantics(
          excluding: !shown,
          child: AnimatedOpacity(
            opacity: !shown
                ? 0
                : _focus == null || focused
                ? 1
                : .4,
            duration: Motion.of(context, shown ? Motion.base : Motion.quick),
            child: Row(
              children: [
                AnimatedScale(
                  scale: shown ? 1 : .6,
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.curve,
                  child: place.kind == FlowKind.saving
                      ? SizedBox.square(
                          dimension: FlowPlan.mark,
                          child: Icon(
                            Icons.savings_rounded,
                            size: FlowPlan.mark * .76,
                            color: place.tone,
                          ),
                        )
                      : CategoryMark(
                          place.mark,
                          tone: place.tone,
                          size: FlowPlan.mark,
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedSwitcher(
                          duration: Motion.of(context, Motion.quick),
                          layoutBuilder: (child, old) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...old, ?child],
                          ),
                          child: Text(
                            focused ? share : place.name,
                            key: ValueKey(focused),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _name,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedMinor(
                            by,
                            cents: false,
                            duration: widget.view.held != null
                                ? Motion.quick
                                : Motion.slow,
                            style: _amount,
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
  }

  static String _percent(double share) =>
      share > 0 && share < .01 ? 'Under 1%' : '${(share * 100).round()}%';
}

class _RibbonPainter extends CustomPainter with GroundAware {
  _RibbonPainter(this.state, this.ratio)
    : plan = state._plan,
      super(repaint: Listenable.merge([state._redraw, FlowShader.ready]));

  final MonthRibbonState state;
  final double ratio;

  /// A new one is made whenever the month or the page is.
  final FlowPlan plan;

  @override
  void paint(Canvas canvas, Size size) {
    final t = state._pour;
    // The light follows the pour down, goes the length once, and is gone.
    final along = t == null
        ? 1.0
        : ((t - .25) / (MonthRibbonState._shine - .25)).clamp(0.0, 1.0);
    paintBands(
      canvas,
      size,
      shader: state._shader ??= FlowShader.ready.value?.fragmentShader(),
      bands: state._bands(),
      glow: -80 + along * (state._plan.foot + 260),
      glowing: math.sin(along * math.pi).clamp(0.0, 1.0),
      pixel: 1 / ratio,
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter old) =>
      groundMoved(old) || old.plan != plan || old.ratio != ratio;
}
