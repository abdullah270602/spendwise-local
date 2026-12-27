import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/steady_drag.dart';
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
    this.only,
    this.strip = 56,
    this.savings = false,
    this.startsOut = false,
    this.tucked = false,
    this.onUntuck,
    this.height,
    this.under,
  });

  final SpendWiseViewModel viewModel;

  /// The first stands at the back.
  final List<AccountViewData> accounts;

  /// The one currency whose cards stand up, or null for all of them. The rest
  /// are down behind the leather, and keep their places in the pack.
  final String? only;

  /// How much of each card shows. Larger type takes more.
  final double strip;

  /// The zipped pouch rather than the wallet.
  final bool savings;

  /// Few enough cards that all of them fit on the page: no need to keep them
  /// in.
  final bool startsOut;

  /// Pushed down into the leather until only their coloured edges show, saying
  /// nothing about whose they are or what is on them.
  final bool tucked;

  /// Touched anywhere while they were.
  final VoidCallback? onUntuck;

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

  /// How many notes stand between it and the back, each wanting more room
  /// above it than a card does.
  final notes = Sprung(0);

  /// Up from inside the pocket, and whether that is where it belongs.
  final risen = Sprung(0);
  bool shows = true;

  /// How long it still waits its turn to rise or sink.
  double wait = 0;

  /// Behind the leather altogether, so not there to be drawn or touched.
  bool get gone => !shows && risen.to == 0 && risen.at < .02;

  /// Lifted by a finger.
  final lift = Sprung(0);

  /// Pushed along by a finger going through the pack, in pixels.
  final fan = Sprung(0);

  /// 1 while it is the one under that finger.
  final near = Sprung(0);

  void settle() {
    wait = 0;
    slot.settle();
    notes.settle();
    risen.to = shows ? 1 : 0;
    risen.settle();
    lift.settle();
    fan.settle();
    near.settle();
  }
}

class CardPocketState extends State<CardPocket>
    with SingleTickerProviderStateMixin {
  /// Once the wallet has been seen filling up, it only stirs.
  static bool _met = false;

  late final _mover = Mover(this, _step);
  final _cards = <String, _Held>{};
  late final _out = Sprung(widget.startsOut && !widget.tucked ? 1 : 0);
  final _shown = ValueNotifier<double>(0);

  /// How far each face is down to its edge. One that is out is whole.
  final _thin = ValueNotifier<double>(0);
  late final _height = widget.height ?? ValueNotifier<double>(0);
  final _many = Sprung(0);
  final _notes = Sprung(0);

  /// How long those that stay wait before they close up.
  double _hold = 0;
  final _strip = Sprung(0);

  /// 1 with the cards pushed down to their edges.
  late final _tuck = Sprung(widget.tucked ? 1 : 0);

  /// The finger on the pack, and which card it is over.
  int? _finger;
  int? _under;
  bool _riffling = false;

  /// Which way it leans, from one edge of the card to the other.
  final _swing = Sprung(0);
  late _Layout _layout;
  late Listenable _light = _mover;
  ScrollPosition? _page;
  double _foot = 0;

  /// Somebody moving from card to card without looking needs them all to be
  /// where they say they are.
  bool _plain = false;
  bool _started = false;
  bool _dragging = false;
  bool _opening = false;

  /// 0 with every card in the pocket, 1 with all of them out.
  @visibleForTesting
  double get out => _out.at;

  /// 0 with the cards standing up, 1 with only their edges showing.
  @visibleForTesting
  double get tuck => _tuck.at;

  /// The card a finger is over.
  @visibleForTesting
  int? get under => _under;

  bool get _isOut => _out.to > .5;

  List<AccountViewData> get _showing => [
    for (final account in widget.accounts)
      if (_showsHere(account)) account,
  ];

  bool _showsHere(AccountViewData account) =>
      widget.only == null || account.currency == widget.only;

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
  void didUpdateWidget(CardPocket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.only != oldWidget.only) _release();
    if (widget.tucked == oldWidget.tucked) return;
    _release();
    _tuck.to = widget.tucked ? 1 : 0;
    _out.to = !widget.tucked && widget.startsOut ? 1 : 0;
    _follow();
    _move();
  }

  @override
  void dispose() {
    _met = true;
    _mover.dispose();
    _shown.dispose();
    _thin.dispose();
    if (widget.height == null) _height.dispose();
    super.dispose();
  }

  bool _step(double dt) {
    _hold -= dt;
    final held = _hold > 0;
    var moving = held;
    for (final card in _cards.values) {
      card.wait -= dt;
      if (card.wait <= 0) card.risen.to = card.shows ? 1 : 0;
      card.risen.step(dt, 12.5, .8);
      if (!held) {
        card.slot.step(dt, 14, .9);
        card.notes.step(dt, 14, .9);
      }
      card.lift.step(dt, card.lift.to > card.lift.at ? 26 : 15, .8);
      card.fan.step(dt, _finger == null ? 15 : 24, _finger == null ? .5 : .62);
      card.near.step(dt, 18, .8);
      moving |=
          card.wait > 0 ||
          !card.risen.rests() ||
          !card.slot.rests() ||
          !card.notes.rests() ||
          !card.lift.rests() ||
          !card.fan.rests(.04) ||
          !card.near.rests(.004);
    }
    if (!held) {
      _many.step(dt, 14, 1);
      _notes.step(dt, 14, 1);
      _strip.step(dt, 14, 1);
    }
    _tuck.step(dt, 12, .76);
    if (_tuck.rests()) _tuck.settle();
    _swing.step(dt, 14, .8);
    moving |=
        !_many.rests() ||
        !_notes.rests() ||
        !_strip.rests(.01) ||
        !_tuck.rests() ||
        !_swing.rests(.004);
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
    _thin.value = _tuck.at * (1 - _out.at.clamp(0.0, 1.0));
    _height.value = _natural + _layout.leather + 8;
  }

  void _move() {
    if (!Motion.reduced(context)) return _mover.wake();
    _out.settle();
    _tuck.settle();
    for (final card in _cards.values) {
      card.settle();
    }
    _measure();
    _mover.redraw();
  }

  /// Where the lip of the pocket is with the whole pack above it.
  double get _natural {
    // A pack this low would otherwise be lost against the back of the pocket.
    final closed = _many.at * _each + 7 * _tuck.at;
    final opened =
        _many.at * (_layout.card.height + _Layout.gap) +
        _notes.at * _Layout.note +
        4;
    return closed + (opened - closed) * _out.at;
  }

  /// How much of each card stands clear of the one in front.
  double get _each => ui.lerpDouble(_strip.at, _Layout.edge, _tuck.at)!;

  double get _travel =>
      math.max(80, _showing.length * _layout.card.height * .82);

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
    return math.min(_natural, math.max(_each, lowest));
  }

  /// How far down the page the pocket starts.
  double? _top() {
    final box = context.findRenderObject();
    final page = RenderAbstractViewport.maybeOf(box);
    return page?.getOffsetToReveal(box!, 0).offset;
  }

  /// The top edge of a card, given where the lip is.
  double _at(_Held card, double lip) {
    final inside = lip + 10;
    final y = _stands(card, lip) + card.fan.at;
    return inside + (y - inside) * card.risen.at - card.lift.at * 22;
  }

  /// Where it stands when nobody is touching it.
  double _stands(_Held card, double lip) {
    final out = _out.at;
    final slot = card.slot.at;
    // Those at the back are drawn first, and the rest are drawn after them.
    final share = math
        .pow(out.clamp(0.0, 1.0), 1 + .4 * slot / math.max(1, _many.at))
        .toDouble();
    final beyond = out - out.clamp(0.0, 1.0);
    final strip = _each;
    final own =
        slot *
            (strip +
                (_layout.card.height + _Layout.gap - strip) *
                    (share + beyond)) +
        card.notes.at * _Layout.note * (share + beyond);
    // What has not been drawn up yet waits in the pocket, its edge showing.
    const edge = 20.0;
    final under = own - (lip - edge);
    return under <= 0 ? own : lip - edge + edge * under / (under + edge);
  }

  /// How much of a card can be seen above the one in front of it.
  double _visible(String id) {
    final accounts = _showing;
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
    // Turning under a finger, it catches the light.
    final caught = card.near.at * (.16 + .22 * _swing.at);
    return (y / 620 + _out.speed * .04 + caught).clamp(-.3, 1.3);
  }

  // A finger through the pack. Whatever else it turns out to be doing, the
  // cards give a little under it; one that lands and then moves is going
  // through them, and they part for it.
  void _touch(PointerEvent event) {
    if (_finger != null && _finger != event.pointer) return;
    if (_opening || Motion.reduced(context)) {
      return;
    }
    final lip = _lip;
    var y = event.localPosition.dy;
    if (_riffling) {
      y = y.clamp(0, lip - 1);
    } else if (y < 0 || y >= lip) {
      return _finger == null ? null : _part(null);
    }
    _finger = event.pointer;
    _swing.to = (event.localPosition.dx / _layout.width * 2 - 1).clamp(-1, 1);
    int? under;
    for (final (i, account) in _showing.indexed) {
      if (_stands(_cards[account.id]!, lip) <= y) under = i;
    }
    _part(under);
  }

  void _part(int? under) {
    final crossed = under != _under && _under != null && under != null;
    _under = under;
    if (crossed && _riffling) HapticFeedback.selectionClick();
    final grip = _riffling ? 1.0 : .38;
    final room = (1 - .6 * _out.at.clamp(0.0, 1.0)) * (widget.tucked ? .6 : 1);
    for (final (i, account) in _showing.indexed) {
      final card = _cards[account.id]!;
      card.near.to = i == under ? grip : 0;
      if (under == null) {
        card.fan.to = 0;
        continue;
      }
      // Those behind go up with it, those in front are pressed down.
      card.fan.to =
          grip *
          room *
          (i <= under
              ? -19 * math.exp((i - under) * .34)
              : 11 * math.exp((under + 1 - i) * .8));
      // Flicked by the finger leaving it, as the edge of a card is.
      if (crossed && i == under) card.fan.speed -= 90 * grip * room;
    }
    _mover.wake();
  }

  void _riffle(DragStartDetails details) {
    _riffling = true;
    HapticFeedback.selectionClick();
    _part(_under);
  }

  void _release([PointerEvent? event]) {
    if (event != null && event.pointer != _finger) return;
    _finger = null;
    _riffling = false;
    _swing.to = 0;
    _part(null);
  }

  /// Laid out whole there is nothing to go through, and the page is long.
  bool _mayRiffle(double moved, Duration since) {
    if (_finger == null || _under == null) return false;
    if (_out.at >= .02) return false;
    // Where the page has nowhere to go, the cards are all that is meant. A
    // phone calls 8 points a drag, and a slow finger is over that in this long.
    final page = _page;
    return page == null ||
        since >= const Duration(milliseconds: 60) ||
        (moved > 0
            ? page.pixels <= page.minScrollExtent
            : page.pixels >= page.maxScrollExtent);
  }

  void _toggle() {
    if (widget.tucked) return widget.onUntuck?.call();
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
    if (widget.tucked) return false;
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
    // Asked for something else before the last was done, everything goes from
    // where it is, and nobody waits their turn.
    final calm = _cards.values.every(
      (card) => card.wait <= 0 && card.risen.rests(),
    );
    _cards.removeWhere((id, _) => accounts.every((item) => item.id != id));
    final leaving = <_Held>[], coming = <_Held>[];
    var slot = 0, notes = 0;
    for (final account in accounts) {
      final shows = _showsHere(account);
      final known = _cards[account.id];
      final card = _cards[account.id] ??= _Held(slot.toDouble());
      if (known == null) {
        card.shows = shows;
        // Back on a page already seen, the pack only settles into place.
        if (_met && !_started && shows) card.risen.at = .88;
        if (!_met && !_started) card.wait = .06 + slot * .034;
      } else if (shows != card.shows) {
        (shows ? coming : leaving).add(card);
        card.shows = shows;
      }
      if (shows) {
        if (slot > 0 && account.isCash) notes++;
        card
          ..slot.to = slot.toDouble()
          ..notes.to = notes.toDouble();
        // Out of sight there is nowhere to come from but straight up.
        if (known == null || card.risen.at < .02) {
          card
            ..slot.settle()
            ..notes.settle();
        }
        slot++;
      }
    }
    if (leaving.isNotEmpty || coming.isNotEmpty) {
      for (final card in _cards.values) {
        card.wait = 0;
      }
      _hold = calm ? .04 : 0;
      if (calm) {
        for (final (i, card) in leaving.reversed.indexed) {
          card.wait = i * .02;
        }
        for (final (i, card) in coming.indexed) {
          card.wait = .06 + i * .024;
        }
      }
    }
    _many.to = slot.toDouble();
    _notes.to = notes.toDouble();
    _strip.to = strip;
    if (still) {
      for (final card in _cards.values) {
        card.settle();
      }
    }
    if (still || !_started) {
      _hold = 0;
      _many.settle();
      _notes.settle();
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
        _measure();
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final touch = MediaQuery.maybeGestureSettingsOf(context);
        final flow = Flow(
          clipBehavior: Clip.none,
          delegate: _Pack(this, layout, _light),
          children: [
            CustomPaint(painter: _Back(ratio, savings: widget.savings)),
            for (final (i, account) in accounts.indexed)
              KeyedSubtree(
                key: ValueKey(account.id),
                child: IgnorePointer(
                  ignoring: widget.tucked || !_showsHere(account),
                  child: ExcludeSemantics(
                    excluding: widget.tucked || !_showsHere(account),
                    child: _card(account, i, layout),
                  ),
                ),
              ),
            _front(ratio, layout),
          ],
        );
        return ValueListenableBuilder(
          valueListenable: _height,
          builder: (_, height, child) => SizedBox(height: height, child: child),
          child: Listener(
            onPointerDown: _touch,
            onPointerMove: _touch,
            onPointerUp: _release,
            onPointerCancel: _release,
            child: RawGestureDetector(
              excludeFromSemantics: true,
              behavior: widget.tucked ? HitTestBehavior.opaque : null,
              gestures: {
                if (widget.tucked)
                  TapGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        TapGestureRecognizer
                      >(
                        () => TapGestureRecognizer(debugOwner: this),
                        (tap) => tap
                          ..gestureSettings = touch
                          ..onTap = widget.onUntuck,
                      ),
                SteadyPull: GestureRecognizerFactoryWithHandlers<SteadyPull>(
                  () => SteadyPull(_mayRiffle, debugOwner: this),
                  (pull) => pull
                    ..gestureSettings = touch
                    ..onStart = _riffle
                    // What the finger does next is heard above.
                    ..onUpdate = (_) {},
                ),
              },
              child: flow,
            ),
          ),
        );
      },
    );
  }

  Widget _card(AccountViewData account, int i, _Layout layout) {
    final alike =
        widget.accounts.where((item) => item.name == account.name).length > 1;
    final step = i / math.max(1, widget.accounts.length - 1);
    final behind = account.isCash && _showing.indexOf(account) > 0;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: _showsHere(account) ? () => _open(account) : null,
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
                  thin: AlwaysStoppedAnimation(_thin.value * (1 - t)),
                  light: flight,
                  glint: () => .1 + .45 * flight.value,
                  step: step * (1 - t),
                  alike: alike,
                  behind: behind && t == 0,
                ),
              ),
              child: AccountFace(
                viewModel: widget.viewModel,
                account: account,
                strip: layout.strip,
                out: _shown,
                thin: _thin,
                light: _light,
                glint: () => _glint(account.id),
                step: step,
                alike: alike,
                behind: behind,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _front(double ratio, _Layout layout) {
    final many = _showing.length > 1 ? 'cards' : 'card';
    final style = SpendWiseType.eyebrow.copyWith(color: walletInk);
    return RawGestureDetector(
      gestures: {
        _Pull: GestureRecognizerFactoryWithHandlers<_Pull>(
          () => _Pull(_mayPull),
          (pull) => pull
            ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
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
                        widget.tucked
                            ? 'Show $many'
                            : _isOut
                            ? 'Put $many back'
                            : 'Take $many out',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    const SizedBox(width: 3),
                    AnimatedRotation(
                      turns: _isOut || widget.tucked ? .5 : 0,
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
    final foot = lip + state._layout.leather - 24 - state._at(card, lip);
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

  /// How much more a note takes above it, for the two that stand behind it.
  static const note = 6.0;

  /// What shows of a card that is pushed down.
  static const edge = 16.0;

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
      if (card.gone) continue;
      final y = state._at(card, lip);
      final behind =
          (state._many.at - 1 - card.slot.at) *
          (1 - state._out.at.clamp(0.0, 1.0));
      final near = card.near.at;
      final double scale = 1 - (behind * .009).clamp(0.0, .05) + near * .014;
      final transform = Matrix4.translationValues(layout.width / 2, y, 0);
      if (lean.abs() > .0005 || near.abs() > .002) {
        transform
          ..multiply(Matrix4.identity()..setEntry(3, 2, .0009))
          ..rotateX(-lean + near * .07)
          ..rotateZ(near * state._swing.at * .013);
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
