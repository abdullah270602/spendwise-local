import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_screen.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'card_tint.dart';
import 'wallet_kit.dart';

/// Cards standing out of a pocket, each by the strip that names it. They can
/// all be taken out to full size, and put back.
class CardPocket extends StatefulWidget {
  const CardPocket({
    super.key,
    required this.viewModel,
    required this.accounts,
    this.saved,
    this.named = false,
  });

  final SpendWiseViewModel viewModel;

  /// The first stands at the back.
  final List<AccountViewData> accounts;

  /// The total put away, for the savings pouch; null for the wallet.
  final int? saved;

  /// Whether that total is stamped on the leather.
  final bool named;

  @override
  State<CardPocket> createState() => CardPocketState();
}

class _Held {
  /// Up from where the pack starts, on arrival.
  final risen = Sprung(0);

  /// Lifted by a finger.
  final lift = Sprung(0);
}

class CardPocketState extends State<CardPocket>
    with SingleTickerProviderStateMixin {
  late final _mover = Mover(this, _step);
  final _cards = <String, _Held>{};
  final _out = Sprung(0);
  final _height = ValueNotifier<double>(0);
  late _Layout _layout;
  double _age = 0;
  bool _started = false;
  bool _dragging = false;
  bool _opening = false;

  /// 0 with every card in the pocket, 1 with all of them out.
  @visibleForTesting
  double get out => _out.at;

  bool get _isOut => _out.to > .5;
  bool get _savings => widget.saved != null;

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
    if (!Motion.reduced(context)) _mover.wake();
  }

  @override
  void dispose() {
    _mover.dispose();
    _height.dispose();
    super.dispose();
  }

  bool _step(double dt) {
    _age += dt;
    var moving = false;
    for (final (i, account) in widget.accounts.indexed) {
      final card = _cards[account.id];
      if (card == null) continue;
      card.risen.to = _age > .08 + i * .028 ? 1 : 0;
      card.risen.step(dt, 13, .82);
      card.lift.step(dt, card.lift.to > card.lift.at ? 26 : 15, .8);
      moving |= card.risen.to == 0 || !card.risen.rests() || !card.lift.rests();
    }
    if (!_dragging) {
      _out.step(dt, 9.5, .86);
      if (_out.rests(.0004)) _out.settle();
      moving |= _out.at != _out.to;
    }
    _height.value = _layout.height(_out.at);
    return moving;
  }

  void _move() {
    if (!Motion.reduced(context)) return _mover.wake();
    _out.settle();
    for (final card in _cards.values) {
      card.lift.settle();
    }
    _height.value = _layout.height(_out.at);
    _mover.redraw();
  }

  void _toggle() {
    setState(() => _out.to = _isOut ? 0 : 1);
    _move();
  }

  // The pocket itself can be pulled down off the cards, and pushed back up
  // over them. A page that could scroll that way scrolls instead.
  bool _mayPull(double moved) {
    if (_out.at > .02 && _out.at < .98) return true;
    final page = Scrollable.maybeOf(context)?.position;
    if (page == null) return false;
    return moved > 0
        ? _out.at <= .02 && page.pixels <= page.minScrollExtent
        : _out.at >= .98 && page.pixels >= page.maxScrollExtent;
  }

  void _pull(DragUpdateDetails details) {
    _out
      ..at = (_out.at + details.delta.dy / _layout.travel).clamp(-.02, 1.02)
      ..speed = 0;
    _height.value = _layout.height(_out.at);
    _mover.redraw();
  }

  void _letGo(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond.dy;
    final moved = (_out.at - _out.to) * _layout.travel;
    // A short pull is enough: the way is long and the intent is plain.
    final turned =
        moved.abs() > 56 && speed * moved >= 0 ||
        speed.abs() > 350 && speed * moved > 0;
    setState(() {
      _dragging = false;
      if (turned) _out.to = moved > 0 ? 1 : 0;
      _out.speed = (speed / _layout.travel).clamp(-6.0, 6.0);
    });
    _move();
  }

  Future<void> _open(BuildContext card, AccountViewData account) async {
    if (_opening) return;
    _opening = true;
    final held = _cards[account.id]!;
    if (!Motion.reduced(context)) {
      held.lift.to = 1;
      _mover.wake();
      await Future<void>.delayed(const Duration(milliseconds: 110));
    }
    if (card.mounted) await openAccount(card, widget.viewModel, account);
    _opening = false;
    if (!mounted) return;
    held.lift.to = 0;
    _move();
  }

  void _press(AccountViewData account, bool down) {
    if (_opening || Motion.reduced(context)) return;
    _cards[account.id]!.lift.to = down ? .3 : 0;
    _mover.wake();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.accounts;
    _cards.removeWhere((id, _) => accounts.every((item) => item.id != id));
    var fresh = false;
    for (final account in accounts) {
      _cards.putIfAbsent(account.id, () {
        fresh = true;
        final card = _Held();
        if (Motion.reduced(context)) {
          card.risen
            ..to = 1
            ..settle();
        }
        return card;
      });
    }
    if (fresh && _started && !Motion.reduced(context)) _mover.wake();

    final scaler = MediaQuery.textScalerOf(context);
    final stacked = scaler.scale(16) > 21;
    return LayoutBuilder(
      builder: (context, space) {
        final layout = _layout = _Layout(
          width: space.maxWidth,
          count: accounts.length,
          strip: stacked
              ? scaler.scale(41) + 20
              : math.max(56, scaler.scale(38)),
          foot: scaler.scale(20) + 32,
          words: scaler.scale(widget.named ? 46 : 22),
        );
        _height.value = layout.height(_out.at);
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final flow = Flow(
          clipBehavior: Clip.none,
          delegate: _Pack(this, layout),
          children: [
            CustomPaint(painter: _Back(ratio, savings: _savings)),
            for (final (i, account) in accounts.indexed)
              Builder(
                key: ValueKey(account.id),
                builder: (card) => _BankCard(
                  viewModel: widget.viewModel,
                  account: account,
                  strip: layout.strip,
                  stacked: stacked,
                  step: accounts.length == 1 ? 0 : i / (accounts.length - 1),
                  alike:
                      accounts.where((a) => a.name == account.name).length > 1,
                  onTap: () => _open(card, account),
                  onPressed: (down) => _press(account, down),
                ),
              ),
            _front(ratio),
          ],
        );
        return ValueListenableBuilder(
          valueListenable: _height,
          builder: (_, height, child) => SizedBox(height: height, child: child),
          child: flow,
        );
      },
    );
  }

  Widget _front(double ratio) {
    final many = widget.accounts.length > 1 ? 'cards' : 'card';
    final style = SpendWiseType.eyebrow.copyWith(
      color: _savings ? walletInk : walletInkDim,
    );
    final control = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            _isOut ? 'Put $many back' : 'Take $many out',
            style: style,
          ),
        ),
        const SizedBox(width: 3),
        AnimatedRotation(
          turns: _isOut ? .5 : 0,
          duration: Motion.of(context, Motion.base),
          curve: Motion.curve,
          child: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 19,
            color: style.color,
          ),
        ),
      ],
    );
    return RawGestureDetector(
      gestures: {
        _Pull: GestureRecognizerFactoryWithHandlers<_Pull>(
          () => _Pull(_mayPull),
          (pull) => pull
            ..onStart = ((_) => _dragging = true)
            ..onUpdate = _pull
            ..onEnd = _letGo,
        ),
      },
      child: Semantics(
        button: true,
        expanded: _isOut,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: CustomPaint(
            painter: _Front(ratio, savings: _savings),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: !widget.named
                    ? control
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        spacing: 14,
                        children: [
                          Expanded(
                            child: Stamped(
                              'Savings',
                              Text(
                                formatBalance(widget.saved!),
                                style: SpendWiseType.amount.copyWith(
                                  color: walletInk,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: control,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Drags the pocket only when it is the pocket that should move.
class _Pull extends VerticalDragGestureRecognizer {
  _Pull(this.may);

  final bool Function(double moved) may;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      may(globalDistanceMoved);
}

/// Where the cards and the leather are, in and out.
@immutable
class _Layout {
  _Layout({
    required this.width,
    required this.count,
    required this.strip,
    required double foot,
    required double words,
  }) : card = Size(width - 28, math.max((width - 28) * .56, strip + foot)),
       leather = math.max(
         math.max((width - 28) * .56, strip + foot) - strip + 20,
         words + 62,
       );

  static const gap = 14.0;

  final double width;
  final int count;

  /// What stands clear of the card in front.
  final double strip;
  final Size card;

  /// How tall the front of the pocket is.
  final double leather;

  double get _closed => count * strip;
  double get _opened => count * (card.height + gap) + 4;
  double get travel => _opened - _closed;

  double lip(double out) => _closed + travel * out;
  double height(double out) => lip(out) + leather + 8;
  double top(int i, double out) {
    // Those at the back are drawn first, and the rest are drawn after them.
    final share = math.pow(out.clamp(0.0, 1.0), 1 + .4 * i / count).toDouble();
    final beyond = out - out.clamp(0.0, 1.0);
    return i * (strip + (card.height + gap - strip) * (share + beyond));
  }

  @override
  bool operator ==(Object other) =>
      other is _Layout &&
      other.width == width &&
      other.count == count &&
      other.strip == strip &&
      other.card == card &&
      other.leather == leather;

  @override
  int get hashCode => Object.hash(width, count, strip, card, leather);
}

class _Pack extends FlowDelegate {
  _Pack(this.state, this.layout) : super(repaint: state._mover);

  final CardPocketState state;
  final _Layout layout;

  static const _back = 12.0;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(
        i == 0
            ? Size(layout.width - 6, layout.leather)
            : i == layout.count + 1
            ? Size(layout.width, layout.leather)
            : layout.card,
      );

  @override
  void paintChildren(FlowPaintingContext context) {
    final out = state._out.at;
    final lip = layout.lip(out);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(3, lip - _back, 0),
    );
    // Drawn quickly, the cards lean back from the pull.
    final lean = (state._out.speed * .055).clamp(-.22, .22);
    for (final (i, account) in state.widget.accounts.indexed) {
      final card = state._cards[account.id]!;
      final pack = lip - layout.strip;
      final at = layout.top(i, out);
      final y = pack + (at - pack) * card.risen.at - card.lift.at * 24;
      final behind = (layout.count - 1 - i) * (1 - out.clamp(0.0, 1.0));
      final double scale = 1 - math.min(.05, behind * .009);
      final transform = Matrix4.translationValues(layout.width / 2, y, 0);
      if (lean != 0) {
        transform
          ..multiply(Matrix4.identity()..setEntry(3, 2, .0009))
          ..rotateX(-lean);
      }
      transform
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-layout.card.width / 2, 0, 0, 1);
      context.paintChild(i + 1, transform: transform);
    }
    context.paintChild(
      layout.count + 1,
      transform: Matrix4.translationValues(0, lip, 0),
    );
  }

  @override
  bool shouldRelayout(_Pack old) => old.layout != layout;

  @override
  bool shouldRepaint(_Pack old) => old.layout != layout || old.state != state;
}

class _BankCard extends StatefulWidget {
  const _BankCard({
    required this.viewModel,
    required this.account,
    required this.strip,
    required this.stacked,
    required this.step,
    required this.alike,
    required this.onTap,
    required this.onPressed,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final double strip;

  /// Name over balance, when the type is too large for one line.
  final bool stacked;

  /// How far forward it stands, 0..1.
  final double step;

  /// Another card has the same name, so this one gives its digits too.
  final bool alike;
  final VoidCallback onTap;
  final ValueChanged<bool> onPressed;

  @override
  State<_BankCard> createState() => _BankCardState();
}

class _BankCardState extends State<_BankCard> {
  Color? _tint;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_BankCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
  }

  void _read() {
    final app = accountApp(widget.viewModel, widget.account);
    _tint = app == null ? null : knownTint(app);
    if (app == null || _tint != null) return;
    readTint(app).then((tint) {
      if (mounted && tint != null) setState(() => _tint = tint);
    });
  }

  @override
  Widget build(BuildContext context) {
    final _BankCard(:account, :strip, :stacked) = widget;
    final minor = account.balance.minorUnits;
    final color = cardColor(
      _tint ??
          (account.isIncluded
              ? Color.lerp(SpendWiseColors.palette.keep, walletLeather, .45)!
              : Color.lerp(SpendWiseColors.palette.mine, walletLeather, .6)!),
      step: widget.step,
    );
    final name = Text.rich(
      TextSpan(
        text: account.name,
        children: [
          if (widget.alike && account.suffix.isNotEmpty)
            TextSpan(
              text: '  ··${account.suffix}',
              style: TextStyle(color: walletInkDim),
            ),
        ],
      ),
      maxLines: stacked ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: SpendWiseType.rowStrong.copyWith(color: walletInk, height: 1.2),
    );
    final balance = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: stacked ? Alignment.centerLeft : Alignment.centerRight,
      child: Text(
        formatBalance(minor),
        style: SpendWiseType.amount.copyWith(
          fontSize: 17.5,
          color: minor < 0
              ? Color.lerp(walletGone, Colors.white, .35)
              : walletInk,
        ),
      ),
    );
    final small = SpendWiseType.metaTight.copyWith(
      color: walletInk.withValues(alpha: .74),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: widget.onPressed,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.base),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: const Alignment(-.8, -1),
                end: const Alignment(.7, 1),
                colors: [
                  Color.lerp(color, Colors.white, .13)!,
                  color,
                  color.darker(.2),
                ],
                stops: const [0, .42, 1],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x73000000),
                  blurRadius: 9,
                  offset: Offset(0, -1),
                ),
              ],
            ),
            foregroundDecoration: const _Rim(),
            child: Column(
              children: [
                SizedBox(
                  height: strip,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 16, 0),
                    child: Row(
                      children: [
                        AccountMark(
                          viewModel: widget.viewModel,
                          account: account,
                          size: stacked ? 38 : 30,
                        ),
                        const SizedBox(width: 11),
                        if (stacked)
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FittedBox(fit: BoxFit.scaleDown, child: name),
                                balance,
                              ],
                            ),
                          )
                        else ...[
                          Expanded(child: name),
                          const SizedBox(width: 12),
                          balance,
                        ],
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      accountDetail(account),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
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
}

/// The light along a card's edge: bright above, gone below.
class _Rim extends Decoration {
  const _Rim();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RimPainter();
}

class _RimPainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final box = (offset & configuration.size!).deflate(.6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(15.4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          box.topCenter,
          box.topCenter + const Offset(0, 60),
          const [Color(0x57FFFFFF), Color(0x12FFFFFF)],
        ),
    );
  }
}

class _Back extends CustomPainter with GroundAware {
  _Back(this.ratio, {required this.savings})
    : super(repaint: LeatherShader.ready);

  final double ratio;
  final bool savings;

  @override
  void paint(Canvas canvas, Size size) => paintLeather(
    canvas,
    Offset.zero,
    Cut(size, top: 14, thread: 0),
    color: (savings ? savingsLeather : walletLeather).darker(.3),
    ratio: ratio,
    shadow: false,
  );

  @override
  bool shouldRepaint(_Back old) =>
      groundMoved(old) || old.ratio != ratio || old.savings != savings;
}

class _Front extends CustomPainter with GroundAware {
  _Front(this.ratio, {required this.savings})
    : super(repaint: LeatherShader.ready);

  final double ratio;
  final bool savings;

  @override
  void paint(Canvas canvas, Size size) {
    final leather = savings ? savingsLeather : walletLeather;
    final cut = savings ? Cut(size, top: 12, thread: 0) : Cut(size, dip: 12);
    paintLeather(
      canvas,
      Offset.zero,
      cut,
      color: leather,
      ratio: ratio,
      key: savings ? 'pouch' : 'wallet',
      trim: (c) => savings
          ? _zip(c, size, leather)
          : sew(
              c,
              cut.outline(cut.thread),
              Color.lerp(leather, walletInk, .5)!,
            ),
    );
  }

  static void _zip(Canvas c, Size size, Color leather) {
    final brass = Color.lerp(SpendWiseColors.palette.mine, Colors.white, .15)!;
    final tape = RRect.fromRectAndRadius(
      Rect.fromLTRB(11, 5, size.width - 11, 17),
      const Radius.circular(4),
    );
    c
      ..drawRRect(tape, Paint()..color = leather.darker(.62))
      ..drawRRect(
        tape.inflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.black.withValues(alpha: .35),
      );
    for (var x = 16.0; x < size.width - 16; x += 4) {
      final tooth = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 7.6, 2.5, 6.6),
        const Radius.circular(1),
      );
      c.drawRRect(
        tooth,
        Paint()
          ..shader = ui.Gradient.linear(
            tooth.outerRect.topCenter,
            tooth.outerRect.bottomCenter,
            [Color.lerp(brass, Colors.white, .35)!, brass.darker(.5)],
          ),
      );
    }
    // Drawn right back, because the cards are standing in it.
    final slider = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width - 40, 4.5, 15, 13),
      const Radius.circular(3.5),
    );
    final pull = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width - 36.5, 13, 8, 25),
      const Radius.circular(4),
    );
    for (final part in [slider, pull]) {
      c
        ..drawRRect(
          part.shift(const Offset(1, 2)),
          Paint()
            ..color = Colors.black.withValues(alpha: .45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        )
        ..drawRRect(
          part,
          Paint()
            ..shader = ui.Gradient.linear(
              part.outerRect.topLeft,
              part.outerRect.bottomRight,
              [
                Color.lerp(brass, Colors.white, .4)!,
                brass.darker(.12),
                brass.darker(.45),
              ],
              const [0, .45, 1],
            ),
        );
    }
    c.drawCircle(
      pull.outerRect.bottomCenter - const Offset(0, 5),
      1.7,
      Paint()..color = leather.darker(.5),
    );
    sew(
      c,
      Path()
        ..moveTo(14, 23)
        ..lineTo(size.width - 44, 23),
      Color.lerp(leather, Colors.white, .42)!,
    );
  }

  @override
  bool shouldRepaint(_Front old) =>
      groundMoved(old) || old.ratio != ratio || old.savings != savings;
}
