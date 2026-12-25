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
import 'banknotes.dart';
import 'wallet_kit.dart';

/// The month's cash in a wallet. A full wallet is everything that came in, the
/// notes still in it are what is left, and the lining they have bared is what
/// has gone. The stitches along the lip are the days.
class HomeWallet extends StatelessWidget {
  const HomeWallet({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :style, :held, :hasShare) = view;
    final on = held == null ? null : dayName(held.day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SpendWiseTheme.gutter,
            22,
            SpendWiseTheme.gutter,
            0,
          ),
          child: hasShare
              ? MonthHeadline(
                  kept: view.kept,
                  savedMinor: view.saved,
                  setsSavingAside: style.setsSavingAside,
                  on: on,
                  large: true,
                )
              : _Gone(minor: view.spent, on: on),
        ),
        Semantics(
          container: true,
          label: hasShare
              ? 'Of ${formatMinor(figures.received)} received, '
                    '${formatMinor(figures.kept)} is still yours and '
                    '${formatMinor(figures.spent)} was spent.'
              : '${formatMinor(figures.spent)} has gone out and nothing has '
                    'come in.',
          child: MonthWallet(view: view),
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

/// The wallet, and the finger on it.
class MonthWallet extends StatefulWidget {
  const MonthWallet({super.key, required this.view});

  final MonthView view;

  @override
  State<MonthWallet> createState() => MonthWalletState();
}

typedef _Evening = ({double left, double saved, double gone});

class MonthWalletState extends State<MonthWallet>
    with SingleTickerProviderStateMixin {
  late final _mover = Mover(this, _step);
  final _cash = Cash();

  /// How far the bare lining is money that went, rather than money that has
  /// not arrived.
  final _gone = Sprung(0);
  late List<_Evening> _days = _read(widget.view);
  double _saved = 0;

  /// Seconds left of standing full, before what has gone goes.
  double? _full;
  bool _started = false;
  int? _day;
  double _finger = 0;

  int get _last => math.max(0, _days.length - 1);

  /// What the tests read, since a picture has no text: how high the notes
  /// stand, below zero when there is a receipt instead.
  @visibleForTesting
  double get level => _cash.owed.at > .002 ? -_cash.owed.at : _cash.shown;

  static List<_Evening> _read(MonthView view) {
    // One scale for the whole period, or a note would change its worth from
    // one evening to the next.
    final most = view.trail.fold<int>(
      math.max(1, view.figures.received),
      (most, day) => math.max(most, day.kept.abs()),
    );
    var spent = 0;
    return [
      for (final day in view.trail)
        () {
          spent += day.spent;
          final saved = day.saved.clamp(0, math.max(0, day.kept));
          final body = view.style.setsSavingAside ? day.kept - saved : day.kept;
          final bare = most - math.max(0, body);
          return (
            left: body / most,
            saved: view.style == HomeSavingsStyle.divided ? saved / most : 0.0,
            gone: bare <= 0 ? 0.0 : (spent / bare).clamp(0.0, 1.0),
          );
        }(),
    ];
  }

  @override
  void initState() {
    super.initState();
    LeatherShader.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _aim(_last.toDouble());
    if (Motion.reduced(context)) return _settle();
    // The first time, the month is told: it all comes in, then some goes.
    if (homeReturnRevision.value == 0 && _cash.target > 0) {
      _cash.target = 1;
      _gone.to = 0;
      _full = .3;
    }
    _mover.wake();
  }

  @override
  void didUpdateWidget(MonthWallet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _read(widget.view);
    if (_same(next, _days)) return;
    _days = next;
    if (_day != null && _day! > _last) _release();
    if (_full == null) _aim(_day == null ? _last.toDouble() : _finger);
    _move();
  }

  static bool _same(List<_Evening> a, List<_Evening> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _mover.dispose();
    super.dispose();
  }

  /// Points the cash at a moment between two evenings.
  void _aim(double at) {
    if (_days.isEmpty) return;
    final a = _days[at.floor()], b = _days[at.ceil()];
    // An evening is a moment, so most of the way across belongs to one.
    final t = Curves.easeInOutCubic.transform(at - at.floor());
    final left = a.left + (b.left - a.left) * t;
    _cash
      ..target = left.clamp(0.0, 1.0)
      ..owed.to = (-left).clamp(0.0, 1.0);
    _gone.to = a.gone + (b.gone - a.gone) * t;
    _saved = a.saved + (b.saved - a.saved) * t;
  }

  void _move() => Motion.reduced(context) ? _settle() : _mover.wake();

  void _settle() {
    _full = null;
    _cash.settle();
    _gone.settle();
    _mover.redraw();
  }

  bool _step(double dt) {
    if (_full case final wait? when _cash.shown == 1) {
      _full = wait - dt;
      if (_full! <= 0) {
        _full = null;
        _aim(_day == null ? _last.toDouble() : _finger);
      }
    }
    final pace = _day != null
        ? 5.0
        : _full != null
        ? 2.6
        : 1.5;
    final moving = _cash.step(dt, pace);
    _gone.step(dt, 9);
    return moving || _full != null || !_gone.rests(.003);
  }

  void _touch(double day) {
    final to = day.clamp(0.0, _last.toDouble());
    _full = null;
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
    _aim(_last.toDouble());
    _move();
    widget.view.onDay(null);
  }

  void _stepBy(int by) {
    final next = (_day ?? _last) + by;
    if (next < 0) return;
    next >= _last ? _release() : _touch(next.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    String? describe(int i) => i < 0 || i >= view.trail.length
        ? null
        : '${dayName(view.trail[i].day)}, '
              '${formatMinor(view.trail[i].kept, cents: false)} still yours';
    final shown = _day ?? _last;
    final words = MediaQuery.textScalerOf(context).scale(44);
    return LayoutBuilder(
      builder: (context, space) {
        final form = _Form(
          space.maxWidth,
          room: (view.height * .74).clamp(126.0, 190.0),
          front: 74 + words,
          days: view.days,
        );
        return SizedBox(
          height: form.height,
          child: Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  slider: view.trail.isNotEmpty,
                  value: describe(shown),
                  increasedValue: describe(math.min(_last, shown + 1)),
                  decreasedValue: describe(math.max(0, shown - 1)),
                  onIncrease: () => _stepBy(1),
                  onDecrease: () => _stepBy(-1),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onHorizontalDragStart: (d) =>
                        _touch(form.dayAt(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) =>
                        _touch(form.dayAt(d.localPosition.dx)),
                    onHorizontalDragEnd: (_) => _release(),
                    // A tap holds a day so it can be read; tapping it again
                    // lets go.
                    onTapUp: (d) {
                      final before = _day;
                      _touch(form.dayAt(d.localPosition.dx));
                      if (before != null && before == _day) _release();
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _WalletPainter(
                          this,
                          form,
                          _day,
                          MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: form.front.left + 24,
                right: form.width - form.front.right + 24,
                bottom: form.height - form.front.bottom + 24,
                child: IgnorePointer(child: _stamps(view)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stamps(MonthView view) {
    if (!view.hasShare) {
      return Text(
        'Nothing has come in yet.',
        style: SpendWiseType.eyebrow.copyWith(color: walletInkDim),
      );
    }
    Widget figure(int minor, Color color) => AnimatedMinor(
      minor,
      cents: false,
      duration: view.held != null
          ? Motion.quick
          : const Duration(milliseconds: 800),
      style: SpendWiseType.amount.copyWith(color: color),
    );
    final aside = view.style.namesTheSaving
        ? math.min(math.max(0, view.saved), math.max(0, view.kept))
        : 0;
    return Row(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Stamped('In', figure(view.received, walletInk))),
        if (aside > 0)
          Expanded(
            child: Stamped(
              'Saved',
              figure(aside, SpendWiseColors.palette.mine),
              align: CrossAxisAlignment.center,
            ),
          ),
        Expanded(
          child: Stamped(
            'Gone',
            figure(view.spent, walletGone),
            align: CrossAxisAlignment.end,
          ),
        ),
      ],
    );
  }
}

/// Where everything is, for a given width.
@immutable
class _Form {
  _Form(
    this.width, {
    required this.room,
    required double front,
    required this.days,
  }) : front = Rect.fromLTWH(
         SpendWiseTheme.gutter,
         _above + _binding + room - _dip,
         width - SpendWiseTheme.gutter * 2,
         front,
       );

  static const _above = 30.0;
  static const _binding = 8.0;
  static const _dip = 12.0;

  final double width;

  /// How high the notes of a full wallet stand above the lip.
  final double room;
  final int days;
  final Rect front;

  double get height => front.bottom + 8;
  Rect get back => Rect.fromLTRB(
    front.left + 3,
    _above,
    front.right - 3,
    front.top + _dip + 30,
  );
  Rect get inside => Rect.fromLTRB(
    back.left + 9,
    _above + _binding,
    back.right - 9,
    front.top + _dip,
  );
  Cut get cut => Cut(front.size, dip: _dip);

  double get _from => front.left + 27;
  double get _pitch => (front.width - 54) / math.max(1, days - 1);
  double dayAt(double x) => (x - _from) / _pitch;
  Offset day(double i) {
    final x = days == 1 ? front.center.dx : _from + _pitch * i;
    return Offset(x, front.top + cut.lip(x - front.left) + cut.thread);
  }

  @override
  bool operator ==(Object other) =>
      other is _Form &&
      other.width == width &&
      other.room == room &&
      other.days == days &&
      other.front == front;

  @override
  int get hashCode => Object.hash(width, room, days, front);
}

class _WalletPainter extends CustomPainter with GroundAware {
  _WalletPainter(this.state, this.form, this.day, this.ratio)
    : super(repaint: Listenable.merge([state._mover, LeatherShader.ready]));

  final MonthWalletState state;
  final _Form form;
  final int? day;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final leather = walletLeather;
    final back = form.back, inside = form.inside;
    paintLeather(
      canvas,
      back.topLeft,
      Cut(back.size, top: 15, foot: 4, thread: 0),
      color: leather.darker(.12),
      ratio: ratio,
      shadow: false,
    );
    _lining(canvas, inside, leather);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, -80, size.width, form.front.bottom - 14));
    state._cash.paint(
      canvas,
      inside: inside,
      ratio: ratio,
      saved: state._saved,
    );
    canvas.restore();

    final give = Offset(0, state._cash.give.at.clamp(-3.0, 5.0));
    final thread = Color.lerp(leather, walletInk, .34)!;
    paintLeather(
      canvas,
      form.front.topLeft + give,
      form.cut,
      color: leather,
      ratio: ratio,
      key: 'month',
      trim: (c) => sew(
        c,
        form.cut.outline(form.cut.thread),
        thread,
        from: form.front.width - 2 * form.cut.top,
      ),
    );
    _stitchDays(canvas, give);
  }

  void _lining(Canvas canvas, Rect inside, Color leather) {
    final cloth = Baked.of('lining', inside.size, ratio, (c) {
      final box = RRect.fromRectAndCorners(
        Offset.zero & inside.size,
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
      );
      c
        ..clipRRect(box)
        ..drawRRect(
          box,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(0, inside.height),
              const [Color(0xFFFFFFFF), Color(0xFFB4B4B4)],
            ),
        );
      // A twill, just enough to be cloth.
      final weave = Paint()
        ..color = Colors.black.withValues(alpha: .07)
        ..strokeWidth = .8;
      for (var x = -inside.height; x < inside.width; x += 3) {
        c.drawLine(
          Offset(x, inside.height),
          Offset(x + inside.height, 0),
          weave,
        );
      }
      c.drawRRect(
        box.inflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..color = Colors.black.withValues(alpha: .6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    });
    final tone = Color.lerp(
      leather.darker(.2),
      walletGone.darker(.06),
      math.pow(state._gone.at.clamp(0.0, 1.0), .6).toDouble(),
    )!;
    canvas.drawImageRect(
      cloth,
      Rect.fromLTWH(0, 0, cloth.width.toDouble(), cloth.height.toDouble()),
      inside,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(tone, BlendMode.modulate),
    );
  }

  /// A day that has been is sewn; one still to come is only its hole.
  void _stitchDays(Canvas canvas, Offset give) {
    final sewn = state._days.length;
    // A long window would sew a solid line.
    final every = (form.days / 46).ceil();
    final long = math.min(5.0, form._pitch * every * .56);
    final hole = Paint()..color = Colors.black.withValues(alpha: .55);
    final held = day;
    for (var i = 0; i < form.days; i += every) {
      final at = form.day(i.toDouble()) + give;
      if (i >= sewn) {
        canvas.drawCircle(at, 1.1, hole);
        continue;
      }
      stitch(
        canvas,
        at - Offset(long / 2, 0),
        at + Offset(long / 2, 0),
        walletInk.withValues(alpha: held == null ? .8 : .38),
        1.7,
      );
    }
    if (sewn == 0) return;
    if (held != null) {
      final at = form.day(held.toDouble()) + give;
      final half = Offset(math.max(3.5, long / 2 + 1), 0);
      stitch(canvas, at - half, at + half, walletInk, 4);
    }
  }

  @override
  bool shouldRepaint(_WalletPainter old) =>
      groundMoved(old) ||
      old.state != state ||
      old.form != form ||
      old.day != day ||
      old.ratio != ratio;
}
