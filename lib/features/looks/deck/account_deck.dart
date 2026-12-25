import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_plates.dart' show accountTone;
import '../../accounts/account_screen.dart' show accountDetail;
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'card_tint.dart';

const _spring = SpringDescription(mass: 1, stiffness: 210, damping: 21);

/// Cards fanned down the page, each tucked under the one above it.
///
/// What shows of a card is a strip to be read, plus its share of [whole]: all
/// the money there is adds up to one bank card's worth of surface.
class AccountDeck extends StatefulWidget {
  const AccountDeck({
    super.key,
    required this.viewModel,
    required this.accounts,
    required this.whole,
  });

  final SpendWiseViewModel viewModel;

  /// Largest first, so the largest lies on top.
  final List<AccountViewData> accounts;
  final int whole;

  @override
  State<AccountDeck> createState() => _AccountDeckState();
}

class _AccountDeckState extends State<AccountDeck>
    with SingleTickerProviderStateMixin {
  /// 0 squared up as one pack, 1 fanned out.
  late final _fan = AnimationController.unbounded(vsync: this);
  bool _dealt = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _fan.value = 1;
    } else if (!_dealt) {
      _fan.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 90, damping: 15.5),
          0,
          1,
          0,
          tolerance: const Tolerance(distance: .0005, velocity: .005),
        ),
      );
    }
    _dealt = true;
  }

  @override
  void dispose() {
    _fan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      const gutter = SpendWiseTheme.gutter;
      final width = space.maxWidth - gutter * 2;
      final text = MediaQuery.textScalerOf(context).scale(16) / 16;
      final strip = _CardFace.stripFor(text);
      final surface = math.max(90.0, width / 1.586 - strip);
      final shows = [
        for (final account in widget.accounts)
          strip +
              (widget.whole == 0
                  ? 0
                  : surface *
                        math.max(0, account.balance.minorUnits) /
                        widget.whole),
      ];
      final tops = <double>[];
      var foot = 0.0;
      for (final show in shows) {
        tops.add(foot);
        foot += show;
      }
      return AnimatedContainer(
        duration: Motion.of(context, Motion.slow),
        curve: Motion.curve,
        height: foot,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The top of the deck is painted last.
            for (var i = widget.accounts.length - 1; i >= 0; i--)
              AnimatedPositioned(
                key: ValueKey(widget.accounts[i].id),
                duration: Motion.of(context, Motion.slow),
                curve: Motion.curve,
                left: gutter,
                right: gutter,
                top: tops[i] - (i == 0 ? 0 : _Card.tuck),
                height: shows[i] + (i == 0 ? 0 : _Card.tuck),
                child: AnimatedBuilder(
                  animation: _fan,
                  builder: (context, card) => Transform.translate(
                    offset: Offset(
                      0,
                      i == 0
                          ? 0
                          : (_fan.value - 1) *
                                (tops[i] - _Card.tuck - math.min(i, 6) * 4),
                    ),
                    child: card,
                  ),
                  child: _Card(
                    viewModel: widget.viewModel,
                    account: widget.accounts[i],
                    shows: shows[i],
                    strip: strip,
                    stacked: text > 1.35,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// One card. It is hinged where it disappears under the one above: touched,
/// its near edge comes up towards the finger and its shadow falls further.
class _Card extends StatefulWidget {
  const _Card({
    required this.viewModel,
    required this.account,
    required this.shows,
    required this.strip,
    required this.stacked,
  });

  /// How far a card reaches under the one above it.
  static const tuck = 26.0;

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final double shows;
  final double strip;
  final bool stacked;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> with TickerProviderStateMixin {
  late final _lift = AnimationController.unbounded(vsync: this);

  /// Where the card has been pushed to, -1 to 1.
  late final _lean = AnimationController.unbounded(vsync: this);
  double _pushed = 0;
  Color? _tint;

  SourceViewData? get _app => accountApp(widget.viewModel, widget.account);

  @override
  void initState() {
    super.initState();
    _readTint();
  }

  @override
  void didUpdateWidget(_Card old) {
    super.didUpdateWidget(old);
    _readTint();
  }

  /// Savings wear the savings tone whichever bank keeps them.
  void _readTint() {
    final app = widget.account.isIncluded ? _app : null;
    _tint = app == null ? null : knownTint(app);
    if (app == null || _tint != null) return;
    readTint(app).then((tint) {
      if (mounted && tint != null) setState(() => _tint = tint);
    });
  }

  @override
  void dispose() {
    _lift.dispose();
    _lean.dispose();
    super.dispose();
  }

  void _to(AnimationController part, double value) {
    if (Motion.reduced(context)) {
      part.value = 0;
      return;
    }
    part.animateWith(
      SpringSimulation(
        _spring,
        part.value,
        value,
        part.velocity,
        tolerance: const Tolerance(distance: .002, velocity: .02),
      ),
    );
  }

  void _raise(double at) {
    _to(_lift, 1);
    _to(_lean, at);
  }

  void _rest() {
    _to(_lift, 0);
    _to(_lean, 0);
  }

  double _across(Offset at) => (at.dx / context.size!.width * 2 - 1) * .5;

  Future<void> _open() async {
    _to(_lift, 1);
    await openAccount(context, widget.viewModel, widget.account);
    if (mounted) _rest();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final tone = accountTone(account);
    final base = account.isIncluded ? SpendWiseColors.keep : tone;
    final detail = accountDetail(account);
    return Semantics(
      button: true,
      label: [
        account.name,
        if (detail != account.name) detail,
        formatBalance(account.balance.minorUnits),
      ].join(', '),
      onTap: _open,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _raise(_across(d.localPosition)),
          onTapUp: (_) => _open(),
          onTapCancel: _rest,
          onHorizontalDragStart: (d) {
            HapticFeedback.selectionClick();
            _pushed = _across(d.localPosition);
            _raise(_pushed);
          },
          onHorizontalDragUpdate: (d) {
            _pushed += d.delta.dx / 150;
            // It gives less the further it is pushed.
            if (!Motion.reduced(context)) {
              _lean.value = _pushed / (1 + _pushed.abs() * .6);
            }
          },
          onHorizontalDragEnd: (_) => _rest(),
          child: AnimatedBuilder(
            animation: Listenable.merge([_lift, _lean]),
            builder: (context, face) {
              final lift = _lift.value, lean = _lean.value;
              return Transform(
                alignment: Alignment.topCenter,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, -.0011)
                  ..translateByDouble(lean * 7, lift * 5, 0, 1)
                  ..rotateX(lift * .27)
                  ..rotateY(lean * .16),
                child: face,
              );
            },
            child: CustomPaint(
              painter: _CardPainter(cardColor(_tint ?? base), _lift, _lean),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: widget.shows,
                  child: _CardFace(
                    viewModel: widget.viewModel,
                    account: account,
                    strip: widget.strip,
                    tall: widget.shows > widget.strip + 58,
                    stacked: widget.stacked,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What is printed on a card: along its foot, so it is never covered.
class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.viewModel,
    required this.account,
    required this.strip,
    required this.tall,
    required this.stacked,
  });

  static double stripFor(double text) =>
      math.max(68, 27 + (text > 1.35 ? 45 : 41) * text);

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final double strip;

  /// Enough of the card shows for its icon to have the top corner.
  final bool tall;

  /// Large text: the balance goes under the name instead of beside it.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final minor = account.balance.minorUnits;
    final detail = accountDetail(account);
    final mark = AccountMark(
      viewModel: viewModel,
      account: account,
      size: tall ? 44 : (stacked ? 34 : 38),
    );
    final name = Text(
      account.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: SpendWiseType.rowStrong,
    );
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: stacked ? Alignment.centerLeft : Alignment.centerRight,
      child: Text(
        formatBalance(minor),
        style: SpendWiseType.amount.copyWith(
          fontSize: tall && !stacked ? 24 : 19,
          color: minor < 0 ? SpendWiseColors.spend : null,
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, stacked ? 12 : 18, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (tall) ...[mark, const Spacer()],
          SizedBox(
            height: strip - 27,
            child: Row(
              children: [
                if (!tall) ...[mark, SizedBox(width: stacked ? 10 : 13)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      name,
                      if (stacked)
                        figure
                      // "Cash, Cash" is one fact.
                      else if (detail != account.name)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SpendWiseType.meta.copyWith(
                            color: SpendWiseColors.fg.withValues(alpha: .66),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!stacked) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .42,
                    ),
                    child: figure,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardPainter extends CustomPainter with GroundAware {
  _CardPainter(this.color, this.lift, this.lean)
    : super(repaint: Listenable.merge([lift, lean]));

  final Color color;
  final Animation<double> lift;
  final Animation<double> lean;

  static const _corner = Radius.circular(22);

  @override
  void paint(Canvas canvas, Size size) {
    final light = SpendWiseColors.ground.isLight;
    final up = lift.value.clamp(0.0, 1.2);
    final card = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(card, _corner);

    // A tight shadow where it touches and a soft one that grows as it rises.
    canvas
      ..drawRRect(
        shape.shift(Offset(lean.value * -6, 7 + 16 * up)).deflate(4 * up),
        Paint()
          ..color = Colors.black.withValues(
            alpha: light ? .16 + .04 * up : .5 + .1 * up,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 7 + 9 * up),
      )
      ..drawRRect(
        shape.shift(const Offset(0, 3)),
        Paint()..color = Color.lerp(color, Colors.black, light ? .3 : .5)!,
      )
      ..drawRRect(
        shape,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(size.width * .35, size.height),
            [
              Color.lerp(color, Colors.black, light ? .05 : .16)!,
              Color.lerp(color, Colors.white, light ? .16 : .05)!,
            ],
          ),
      )
      ..drawRRect(
        shape.deflate(.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
            Colors.white.withValues(alpha: light ? .5 : .08),
            Colors.white.withValues(alpha: light ? .85 : .2),
          ]),
      );
    if (up == 0) return;
    // The light it catches as it tips.
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * (.5 - lean.value * .8), size.height),
          size.width * .7,
          [
            Colors.white.withValues(alpha: (light ? .5 : .13) * up),
            Colors.white.withValues(alpha: 0),
          ],
        ),
    );
  }

  @override
  bool shouldRepaint(_CardPainter old) =>
      groundMoved(old) || old.color != color;
}
