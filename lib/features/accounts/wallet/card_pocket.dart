import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_screen.dart';
import 'account_face.dart';
import 'wallet_kit.dart';

/// Cards standing out of a pocket, each by the strip that names it. They can
/// all be taken out to full size, and put back.
///
/// The pocket never leaves the screen while its cards are on it: a pack longer
/// than the page is drawn up out of the leather by scrolling.
class CardPocket extends StatefulWidget {
  const CardPocket({
    super.key,
    required this.viewModel,
    required this.accounts,
    this.strip = 56,
    this.savings = false,
    this.startsOut = false,
    this.height,
    this.under,
  });

  final SpendWiseViewModel viewModel;

  /// The first stands at the back.
  final List<AccountViewData> accounts;

  /// How much of each card shows. Larger type takes more.
  final double strip;

  /// The zipped pouch rather than the wallet.
  final bool savings;

  /// Few enough cards that all of them fit on the page: no need to keep them
  /// in.
  final bool startsOut;

  /// Told how tall this is while it moves.
  final ValueNotifier<double>? height;

  /// The height of what this stands under. Its own place on the page follows
  /// from it, and nothing else says when that changes.
  final Listenable? under;

  @override
  State<CardPocket> createState() => CardPocketState();
}

/// One card's own movement.
class _Held {
  _Held(double slot) : slot = Sprung(slot);

  /// Its place in the pack, counted from the back.
  final Sprung slot;

  /// Up from inside the pocket.
  final risen = Sprung(0);

  /// Lifted by a finger.
  final lift = Sprung(0);

  void settle() {
    slot.settle();
    risen
      ..to = 1
      ..settle();
    lift.settle();
  }
}

class CardPocketState extends State<CardPocket>
    with SingleTickerProviderStateMixin {
  /// Once the wallet has been seen filling up, it only stirs.
  static bool _met = false;

  late final _mover = Mover(this, _step);
  final _cards = <String, _Held>{};
  late final _out = Sprung(widget.startsOut ? 1 : 0);
  final _shown = ValueNotifier<double>(0);
  late final _height = widget.height ?? ValueNotifier<double>(0);
  final _many = Sprung(0);
  final _strip = Sprung(0);
  late _Layout _layout;
  late Listenable _light = _mover;
  ScrollPosition? _page;
  double _foot = 0;

  /// Somebody moving from card to card without looking needs them all to be
  /// where they say they are.
  bool _plain = false;
  double _age = 0;
  bool _started = false;
  bool _dragging = false;
  bool _opening = false;

  /// 0 with every card in the pocket, 1 with all of them out.
  @visibleForTesting
  double get out => _out.at;

  bool get _isOut => _out.to > .5;

  @override
  void initState() {
    super.initState();
    LeatherShader.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = Scrollable.maybeOf(context)?.position;
    _light = Listenable.merge([_mover, _page, widget.under]);
    _foot = SpendWiseTheme.footer(context);
    _plain = MediaQuery.accessibleNavigationOf(context);
  }

  @override
  void dispose() {
    _met = true;
    _mover.dispose();
    _shown.dispose();
    if (widget.height == null) _height.dispose();
    super.dispose();
  }

  bool _step(double dt) {
    _age += dt;
    var moving = false;
    for (final (i, account) in widget.accounts.indexed) {
      final card = _cards[account.id];
      if (card == null) continue;
      card.risen.to = _met || _age > .06 + i * .034 ? 1 : 0;
      card.risen.step(dt, 12.5, .8);
      card.slot.step(dt, 14, .9);
      card.lift.step(dt, card.lift.to > card.lift.at ? 26 : 15, .8);
      moving |=
          card.risen.to == 0 ||
          !card.risen.rests() ||
          !card.slot.rests() ||
          !card.lift.rests();
    }
    _many.step(dt, 14, 1);
    _strip.step(dt, 14, 1);
    moving |= !_many.rests() || !_strip.rests(.01);
    if (!_dragging) {
      _out.step(dt, 9.5, .86);
      if (_out.rests(.0004)) _out.settle();
      moving |= _out.at != _out.to;
    }
    _measure();
    return moving;
  }

  void _measure() {
    _shown.value = _out.at;
    _height.value = _natural + _layout.leather + 8;
  }

  void _move() {
    if (!Motion.reduced(context)) return _mover.wake();
    _out.settle();
    for (final card in _cards.values) {
      card.settle();
    }
    _measure();
    _mover.redraw();
  }

  /// Where the lip of the pocket is with the whole pack above it.
  double get _natural {
    final closed = _many.at * _strip.at;
    final opened = _many.at * (_layout.card.height + _Layout.gap) + 4;
    return closed + (opened - closed) * _out.at;
  }

  double get _travel =>
      math.max(80, widget.accounts.length * _layout.card.height * .82);

  /// Where the lip is drawn: no lower than leaves the pocket in sight.
  double get _lip {
    final page = _page;
    if (page == null || !page.hasPixels || !page.hasViewportDimension) {
      return _natural;
    }
    if (_plain) return _natural;
    final top = _top();
    if (top == null) return _natural;
    final lowest =
        page.viewportDimension - _foot - _layout.peek - (top - page.pixels);
    return math.min(_natural, math.max(_strip.at, lowest));
  }

  /// How far down the page the pocket starts.
  double? _top() {
    final box = context.findRenderObject();
    final page = RenderAbstractViewport.maybeOf(box);
    return page?.getOffsetToReveal(box!, 0).offset;
  }

  /// The top edge of a card, given where the lip is.
  double _at(_Held card, double lip) {
    final out = _out.at;
    final slot = card.slot.at;
    // Those at the back are drawn first, and the rest are drawn after them.
    final share = math
        .pow(out.clamp(0.0, 1.0), 1 + .4 * slot / math.max(1, _many.at))
        .toDouble();
    final beyond = out - out.clamp(0.0, 1.0);
    final strip = _strip.at;
    final own =
        slot *
        (strip +
            (_layout.card.height + _Layout.gap - strip) * (share + beyond));
    // What has not been drawn up yet waits in the pocket, its edge showing.
    const edge = 20.0;
    final under = own - (lip - edge);
    final y = under <= 0 ? own : lip - edge + edge * under / (under + edge);
    final inside = lip + 10;
    return inside + (y - inside) * card.risen.at - card.lift.at * 22;
  }

  /// How much of a card can be seen above the one in front of it.
  double _visible(String id) {
    final accounts = widget.accounts;
    final i = accounts.indexWhere((item) => item.id == id);
    final card = _cards[id];
    if (i < 0 || card == null) return 0;
    final lip = _lip;
    final front = i + 1 < accounts.length
        ? _at(_cards[accounts[i + 1].id]!, lip)
        : lip + 8;
    return (front - _at(card, lip)).clamp(0.0, _layout.card.height);
  }

  /// Where the light falls on a card: by its place on the screen, and by how
  /// far it is leaning.
  double _glint(String id) {
    final card = _cards[id];
    final page = _page;
    if (card == null) return .5;
    final top = page == null || !page.hasPixels
        ? 0
        : (_top() ?? 0) - page.pixels;
    final y = top + _at(card, _lip);
    return (y / 620 + _out.speed * .04).clamp(-.3, 1.3);
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _out.to = _isOut ? 0 : 1);
    _follow();
    _move();
  }

  /// Putting the cards back shortens the page under whoever is far down it, so
  /// the page goes back up with them.
  void _follow() {
    final page = _page, top = _top();
    if (_isOut || page == null || top == null) return;
    final to = math.max(page.minScrollExtent, top - 120);
    if (page.pixels <= to) return;
    Motion.reduced(context)
        ? page.jumpTo(to)
        : page.animateTo(
            to,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
  }

  // The pocket itself can be pulled down off the cards, and pushed back up
  // over them. A page that could scroll that way scrolls instead.
  bool _mayPull(double moved) {
    if (_out.at > .02 && _out.at < .98) return true;
    final page = _page;
    if (page == null) return false;
    return moved > 0
        ? _out.at <= .02 && page.pixels <= page.minScrollExtent
        : _out.at >= .98 && page.pixels >= page.maxScrollExtent;
  }

  void _pull(DragUpdateDetails details) {
    _out
      ..at = (_out.at + details.delta.dy / _travel).clamp(-.02, 1.02)
      ..speed = 0;
    _measure();
    _mover.redraw();
  }

  void _letGo(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond.dy;
    final moved = (_out.at - _out.to) * _travel;
    // A short pull is enough: the way is long and the intent is plain.
    final turned =
        moved.abs() > 56 && speed * moved >= 0 ||
        speed.abs() > 350 && speed * moved > 0;
    setState(() {
      _dragging = false;
      if (turned) _out.to = moved > 0 ? 1 : 0;
      _out.speed = (speed / _travel).clamp(-6.0, 6.0);
    });
    if (turned) _follow();
    _move();
  }

  /// The card itself goes to the head of its own page, and comes back.
  Future<void> _open(AccountViewData account) async {
    if (_opening) return;
    _opening = true;
    final held = _cards[account.id]!;
    if (!Motion.reduced(context)) {
      held.lift.to = 1;
      _mover.wake();
    }
    await Navigator.push(
      context,
      accountRoute(context, widget.viewModel, account),
    );
    _opening = false;
    if (!mounted) return;
    held.lift.to = 0;
    _move();
  }

  void _press(AccountViewData account, bool down) {
    if (_opening || Motion.reduced(context)) return;
    _cards[account.id]?.lift.to = down ? .35 : 0;
    _mover.wake();
  }

  void _place(double strip) {
    final accounts = widget.accounts;
    final still = Motion.reduced(context);
    _cards.removeWhere((id, _) => accounts.every((item) => item.id != id));
    for (final (i, account) in accounts.indexed) {
      final card = _cards.putIfAbsent(account.id, () {
        final card = _Held(i.toDouble());
        // Back on a page already seen, the pack only settles into place.
        if (_met && !_started) card.risen.at = .88;
        return card;
      });
      card.slot.to = i.toDouble();
      if (still) card.settle();
    }
    _many.to = accounts.length.toDouble();
    _strip.to = strip;
    if (still || !_started) {
      _many.settle();
      _strip.settle();
    }
    _started = true;
    if (!still) _mover.wake();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.accounts;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, space) {
        final width = space.maxWidth - 28;
        final layout = _layout = _Layout(
          width: space.maxWidth,
          count: accounts.length,
          strip: math.max(widget.strip, faceStrip(context)),
          card: Size(width, faceHeight(context, width)),
          words: scaler.scale(19),
        );
        _place(layout.strip);
        _shown.value = _out.at;
        _height.value = _natural + layout.leather + 8;
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final flow = Flow(
          clipBehavior: Clip.none,
          delegate: _Pack(this, layout, _light),
          children: [
            CustomPaint(painter: _Back(ratio, savings: widget.savings)),
            for (final (i, account) in accounts.indexed)
              KeyedSubtree(
                key: ValueKey(account.id),
                child: _card(account, i, layout),
              ),
            _front(ratio, layout),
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

  Widget _card(AccountViewData account, int i, _Layout layout) {
    final alike =
        widget.accounts.where((item) => item.name == account.name).length > 1;
    final step = i / math.max(1, widget.accounts.length - 1);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => _open(account),
          onHighlightChanged: (down) => _press(account, down),
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: ClipRect(
            clipper: _Pocketed(this, account.id, _light),
            child: Hero(
              tag: accountCardTag(account.id),
              curve: cardTravel,
              reverseCurve: Curves.easeInOutCubic,
              flightShuttleBuilder: (_, flight, _, _, _) => _Flight(
                flight,
                visible: () => _visible(account.id),
                face: (t) => AccountFace(
                  viewModel: widget.viewModel,
                  account: account,
                  strip: ui.lerpDouble(layout.strip, accountPageStrip, t)!,
                  out: AlwaysStoppedAnimation(math.max(t, _out.at)),
                  light: flight,
                  glint: () => .1 + .45 * flight.value,
                  step: step * (1 - t),
                  alike: alike,
                ),
              ),
              child: AccountFace(
                viewModel: widget.viewModel,
                account: account,
                strip: layout.strip,
                out: _shown,
                light: _light,
                glint: () => _glint(account.id),
                step: step,
                alike: alike,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _front(double ratio, _Layout layout) {
    final many = widget.accounts.length > 1 ? 'cards' : 'card';
    final style = SpendWiseType.eyebrow.copyWith(color: walletInk);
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
            painter: _Front(ratio, savings: widget.savings),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, _Layout.above, 26, 0),
              child: Align(
                alignment: Alignment.topCenter,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _isOut ? 'Put $many back' : 'Take $many out',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A card between the wallet and its own page. It leaves from behind whatever
/// stands in front of it, so it is uncovered as it rises.
class _Flight extends StatelessWidget {
  const _Flight(this.flight, {required this.visible, required this.face});

  /// 0 in the wallet, 1 on the page.
  final Animation<double> flight;
  final double Function() visible;
  final Widget Function(double t) face;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: AnimatedBuilder(
      animation: flight,
      builder: (context, _) {
        final t = flight.value.clamp(0.0, 1.0);
        return ClipRect(
          clipper: _Uncovered(visible(), Curves.easeOut.transform(t)),
          child: face(t),
        );
      },
    ),
  );
}

/// Room round a face for its shadow and the notes behind it.
Rect _open(Size size) =>
    Rect.fromLTRB(-24, -40, size.width + 24, size.height + 24);

class _Uncovered extends CustomClipper<Rect> {
  _Uncovered(this.visible, this.t);

  final double visible;
  final double t;

  @override
  Rect getClip(Size size) {
    final box = _open(size);
    return Rect.fromLTRB(
      box.left,
      box.top,
      box.right,
      ui.lerpDouble(visible, box.bottom, t)!,
    );
  }

  @override
  bool shouldReclip(_Uncovered old) => old.t != t || old.visible != visible;
}

/// Keeps a card that is still in the pocket from showing below the leather.
class _Pocketed extends CustomClipper<Rect> {
  _Pocketed(this.state, this.id, Listenable moves) : super(reclip: moves);

  final CardPocketState state;
  final String id;

  @override
  Rect getClip(Size size) {
    final card = state._cards[id];
    final box = _open(size);
    if (card == null) return box;
    final lip = state._lip;
    final foot = lip + state._layout.leather - 16 - state._at(card, lip);
    return Rect.fromLTRB(
      box.left,
      box.top,
      box.right,
      math.min(box.bottom, math.max(0, foot)),
    );
  }

  @override
  bool shouldReclip(_Pocketed old) => true;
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

/// The sizes of things, which only a change of screen or type alters.
@immutable
class _Layout {
  const _Layout({
    required this.width,
    required this.count,
    required this.strip,
    required this.card,
    required this.words,
  });

  static const gap = 14.0;

  /// From the lip down to the words on the leather.
  static const above = 40.0;

  final double width;
  final int count;

  /// What stands clear of the card in front.
  final double strip;
  final Size card;
  final double words;

  /// How tall the front of the pocket is.
  double get leather => above + words + 38;

  /// How much of it stays above the bar: down to its words.
  double get peek => above + words - 6;

  @override
  bool operator ==(Object other) =>
      other is _Layout &&
      other.width == width &&
      other.count == count &&
      other.strip == strip &&
      other.card == card &&
      other.words == words;

  @override
  int get hashCode => Object.hash(width, count, strip, card, words);
}

class _Pack extends FlowDelegate {
  _Pack(this.state, this.layout, Listenable moves) : super(repaint: moves);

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
    final lip = state._lip;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(3, lip - _back, 0),
    );
    // Drawn quickly, the cards lean back from the pull.
    final lean = (state._out.speed * .055).clamp(-.22, .22);
    for (final (i, account) in state.widget.accounts.indexed) {
      final card = state._cards[account.id]!;
      final y = state._at(card, lip);
      final behind =
          (state._many.at - 1 - card.slot.at) *
          (1 - state._out.at.clamp(0.0, 1.0));
      final double scale = 1 - (behind * .009).clamp(0.0, .05);
      final transform = Matrix4.translationValues(layout.width / 2, y, 0);
      if (lean.abs() > .0005) {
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
  bool shouldRepaint(_Pack old) => true;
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
    color: (savings ? savingsLeather : walletLeather).darker(.34),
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
