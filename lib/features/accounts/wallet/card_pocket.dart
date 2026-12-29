import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../app/currencies.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/steady_drag.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_mark.dart';
import 'account_face.dart';
import 'card_flight.dart';
import 'leather.dart';
import 'wallet_kit.dart';

/// A wallet of cards. Open, they stand in it, each by the strip that names it;
/// closed, its strap is snapped down over them and nothing on them can be read.
/// They can all be taken out to full size, and put back.
///
/// The leather never leaves the screen while its cards are on it: a pack longer
/// than the page is drawn up out of it by scrolling.
class CardPocket extends StatefulWidget {
  const CardPocket({
    super.key,
    required this.viewModel,
    required this.accounts,
    required this.closed,
    required this.out,
    required this.onToggle,
    required this.clock,
    this.only,
    this.strip = 56,
    this.savings = false,
    this.hints = false,
  });

  final SpendWiseViewModel viewModel;

  /// The first stands at the back.
  final List<AccountViewData> accounts;

  /// The strap is down, or on its way there.
  final bool closed;

  /// Its cards are laid out whole. A closed wallet has none that are.
  final bool out;

  /// The leather was touched, which opens it or closes it.
  final VoidCallback onToggle;

  /// Shared by the wallets of a page.
  final WalletClock clock;

  /// The one currency whose cards stand up, or null for all of them. The rest
  /// are down behind the leather, and keep their places in the pack.
  final String? only;

  /// How much of each card shows. Larger type takes more.
  final double strip;

  /// The dark grey pouch rather than the cream wallet.
  final bool savings;

  /// Nobody has found out yet that the leather can be touched, so now and then
  /// a light passes over its snap.
  final bool hints;

  @override
  State<CardPocket> createState() => CardPocketState();
}

/// When each part of the wallet is told to move, along one line of time that
/// runs from closed at 0 to open at 1, and backwards to close. The parts are on
/// springs, so they overlap, and one called back half way turns round from
/// where it is at the speed it has.
///
/// Measured from the film this is after: everything in it fits a spring.
abstract final class _Cue {
  /// How much of the line goes by in a second.
  static const opens = 1.42, closes = 1.2;

  /// Opening, the strap has stood up and drops behind; then the cards rise.
  static const drop = .22, rise = .25;

  /// Closing, the cards are falling and the wallet goes up to meet them; they
  /// have gone in and the strap comes up; then goes over.
  static const follow = .93, lift = .64, over = .51;

  /// How far in the cards must be before a wallet with them out can close.
  static const home = .5;
}

/// How quick the large things are: a wallet's own size and place, its cards
/// laid out, and the page. They share a spring, so their sum is one movement.
const _pace = 10.5;

/// The one clock of the wallets on a page, and of the page itself while one of
/// them opens or closes. Each part is told where the others will come to rest,
/// never where they are, so none has to swerve or stop for another.
class WalletClock {
  WalletClock(TickerProvider vsync, {required this.onRest}) {
    _mover = Mover(vsync, _step);
  }

  /// Everything has stopped: the time for whatever a movement should not wait
  /// for.
  final VoidCallback onRest;

  late final Mover _mover;
  final _pockets = <CardPocketState>[];

  /// The page on its way, where it was asked to go, and where it came from.
  final _page = Sprung(0);
  double? _want;
  double _from = 0;

  /// A wallet is letting its cards fall before it follows them, and all that
  /// goes with it waits too. Cards laid out are gathered in at once.
  bool get _waits => _pockets.any(
    (pocket) =>
        pocket.widget.closed &&
        pocket._time > _Cue.follow &&
        pocket._out.at < .02,
  );

  /// A finger has the page.
  void letGo() => _want = null;

  /// The card on its way to its page or back, or there now.
  CardFlight? _flight;

  /// Said whenever it has moved.
  final _air = ValueNotifier<int>(0);

  void _fly(CardFlight flight) {
    _land();
    // Where nothing flies, the wallet keeps its card.
    if (flight.still) return;
    _flight = flight
      ..addListener(_carry)
      ..onLanded = _land;
    _carry();
  }

  void _carry() {
    for (final pocket in _pockets) {
      pocket._carry();
    }
    _air.value++;
  }

  void _land() {
    final flight = _flight;
    if (flight == null) return;
    _flight = null;
    _carry();
    flight
      ..removeListener(_carry)
      ..onLanded = null;
    // Its page may still have it.
    flight.gone ? flight.dispose() : flight.orphan = true;
  }

  Rect? _placeOf(String id) {
    for (final pocket in _pockets) {
      if (pocket.placeOf(id) case final place?) return place;
    }
    return null;
  }

  void dispose() {
    _land();
    _air.dispose();
    _mover.dispose();
  }

  /// How much taller those above [pocket] have yet to grow, or all of them.
  double _growth([CardPocketState? pocket]) => _pockets.fold(
    0,
    (sum, other) => pocket == null || pocket._isUnder(other)
        ? sum + other._ending - other._tall.value
        : sum,
  );

  void _send(ScrollPosition page, double to) {
    if (_want == null) {
      _from = page.pixels;
      _page
        ..to = page.pixels
        ..settle();
    }
    _want = math.min(_from, to);
  }

  bool _step(double dt) {
    final page = _pockets.firstOrNull?._page;
    for (final pocket in _pockets) {
      pocket._aim();
    }
    if (_want case final want? when page != null) {
      // The page can end no lower than what will be on it.
      final last = math.max(
        page.minScrollExtent,
        page.maxScrollExtent + _growth(),
      );
      // Told by the page itself that there was no more of it.
      if ((page.pixels - _page.at).abs() > .01) _page.at = page.pixels;
      if (!_waits) _page.to = math.min(want, last);
      _page.step(dt, _pace, eased: true);
      if (!_waits && _page.rests(.1)) {
        _page.settle();
        _want = null;
      }
      page.jumpTo(_page.at);
    }
    final stepped = [
      for (final pocket in _pockets)
        if (pocket._awake ||
            _want != null ||
            _pockets.any((other) => other._awake && pocket._isUnder(other)))
          pocket,
    ];
    final turning = _want != null || _pockets.any((pocket) => pocket._turning);
    for (final pocket in stepped) {
      pocket._awake = pocket._step(dt, turning: turning);
    }
    final moving = _want != null || _pockets.any((pocket) => pocket._awake);
    for (final pocket in _pockets) {
      pocket._led = moving && stepped.contains(pocket);
    }
    for (final pocket in stepped) {
      pocket._moves.value++;
    }
    if (!moving) onRest();
    return moving;
  }
}

/// Where the lip of a pocket is drawn, where it is with the wallet open, and
/// where that is with the cards in and with them out.
typedef _Lips = ({double now, double full, double held, double laid});

/// One card's own movement.
class _Held {
  _Held(double slot) : slot = Sprung(slot);

  /// Its place in the pack, counted from the back.
  final Sprung slot;

  /// How many notes stand between it and the back, each wanting more room
  /// above it than a card does.
  final notes = Sprung(0);

  /// 0 with only its edge out of a closed wallet, 1 standing in an open one.
  final up = Sprung(1);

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

  /// How much of its whole face is laid out.
  final shown = ValueNotifier<double>(0);

  /// Said when it is somewhere else on its way to its page or back.
  final flown = ValueNotifier<int>(0);

  void settle() {
    wait = 0;
    slot.settle();
    notes.settle();
    risen.to = shows ? 1 : 0;
    risen.settle();
    up.settle();
    lift.settle();
    fan.settle();
    near.settle();
  }
}

class CardPocketState extends State<CardPocket>
    with SingleTickerProviderStateMixin {
  /// Once the wallet has been seen filling up, it only stirs.
  static bool _met = false;

  late final WalletClock _clock = widget.clock;

  /// Said whenever anything here is drawn somewhere else.
  final _moves = ValueNotifier<int>(0);
  bool _awake = false;
  final _cards = <String, _Held>{};
  late final _out = Sprung(widget.out && !widget.closed ? 1 : 0);

  /// How far the lowest card is up, 0 while they are too far down to say
  /// anything.
  late final _up = ValueNotifier<double>(widget.closed ? 0 : 1);

  /// The same, for a card: past this it says all it has to, and is not drawn
  /// again for the rest of the way.
  late final _clear = ValueNotifier<double>(widget.closed ? 0 : _said);
  static const _said = .2;

  /// How tall this is while it moves.
  final _tall = ValueNotifier<double>(0);

  /// Where the lip of the open wallet stands with the cards in it, and with
  /// them laid out. Whichever it is leaving stays put, so what moves is only
  /// how far it is from one to the other. Both are kept while this is [_led],
  /// for the page as it was when last [_seen].
  final _held = Sprung(0), _laid = Sprung(0);
  bool _led = false;
  double _seen = 0;
  final _many = Sprung(0);
  final _notes = Sprung(0);

  /// How long those that stay wait before they close up.
  double _hold = 0;
  final _strip = Sprung(0);

  /// Where on the line of [_Cue]s it is: 0 closed, 1 open.
  late double _time = widget.closed ? 0 : 1;

  /// The strap over its hinge, and then down out of sight.
  late final _flap = Sprung(widget.closed ? 0 : 1);
  late final _sunk = Sprung(widget.closed ? 0 : 1);

  /// The wallet itself, smaller and higher when it is closed.
  late final _body = Sprung(widget.closed ? 0 : 1);
  late bool _snapped = widget.closed;

  /// Leather giving under a finger, and where the finger landed.
  final _give = Sprung(0);
  Offset? _pressed;

  /// The finger on the pack, and which card it is over.
  int? _finger;
  int? _under;
  bool _riffling = false;

  /// Which way it leans, from one edge of the card to the other.
  final _swing = Sprung(0);
  late _Layout _layout;

  /// The cards as they were last made. Opening and closing changes nothing on
  /// them, and making a dozen again is more than a frame.
  final _made = <String, Widget>{};

  /// What they were made of. A list is a new one whenever anything in the app
  /// has changed, and what is in it seldom is.
  late List<Object?> _of;

  List<Object?> _faces() => [
    widget.viewModel,
    widget.viewModel.homeCurrency,
    SpendWiseColors.stamp,
    for (final account in widget.accounts) ...[
      account,
      accountApp(widget.viewModel, account)?.iconPng,
    ],
  ];
  _Layout? _madeFor;
  late Listenable _light = _moves;
  ScrollPosition? _page;
  double _foot = 0;

  /// Somebody moving from card to card without looking needs them all to be
  /// where they say they are.
  bool _plain = false;
  bool _started = false;
  bool _opening = false;

  /// 0 with every card in the pocket, 1 with all of them out.
  @visibleForTesting
  double get out => _out.at;

  /// 0 with the strap snapped down, 1 with it out of the way.
  @visibleForTesting
  double get flap => _flap.at;

  /// 0 with the front card down in a closed wallet, 1 with it standing.
  @visibleForTesting
  double get up => _up.value;

  /// The card a finger is over.
  @visibleForTesting
  int? get under => _under;

  bool get _isOut => widget.out && !widget.closed;

  List<AccountViewData> get _showing => [
    for (final account in widget.accounts)
      if (_showsHere(account)) account,
  ];

  bool _showsHere(AccountViewData account) =>
      widget.only == null || account.currency == widget.only;

  /// A light on its way over the snap. It passes a few times and then no more,
  /// and between those nothing runs.
  late final _hint = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  static const _hintAfter = Duration(seconds: 3), _hintAgain = 3;
  Timer? _wait;
  int _hinted = 0;

  void _hintSoon() {
    _wait?.cancel();
    if (!widget.hints || _hinted >= _hintAgain || Motion.reduced(context)) {
      return;
    }
    _wait = Timer(_hintAfter * (_hinted + 1), () {
      // Under another page, or in a hand, nobody would see it.
      if (ModalRoute.of(context)?.isCurrent != false && !_awake) {
        _hinted++;
        _hint.forward(from: 0);
      }
      _hintSoon();
    });
  }

  @visibleForTesting
  int get hinted => _hinted;

  @override
  void initState() {
    super.initState();
    LeatherShader.load();
    _clock._pockets.add(this);
    _of = _faces();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = Scrollable.maybeOf(context)?.position;
    _light = Listenable.merge([_moves, _page]);
    _foot = SpendWiseTheme.footer(context);
    _plain = MediaQuery.accessibleNavigationOf(context);
    _made.clear();
    if (_wait == null) _hintSoon();
  }

  @override
  void didUpdateWidget(CardPocket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.accounts, oldWidget.accounts)) {
      final faces = _faces();
      if (!listEquals(faces, _of)) _made.clear();
      _of = faces;
    }
    if (widget.only != oldWidget.only) _made.clear();
    if (!widget.hints && oldWidget.hints) {
      _wait?.cancel();
      _hint.value = 0;
    }
    if (widget.only != oldWidget.only) _release();
    if (widget.closed == oldWidget.closed && widget.out == oldWidget.out) {
      return;
    }
    _release();
    _follow(back: !_isOut && (widget.closed || oldWidget.out));
    _move();
  }

  @override
  void dispose() {
    _met = true;
    _clock._pockets.remove(this);
    _wait?.cancel();
    _hint.dispose();
    _moves.dispose();
    _up.dispose();
    _clear.dispose();
    _tall.dispose();
    super.dispose();
  }

  void _wake() {
    _awake = true;
    _clock._mover.wake();
  }

  /// The pouch stands under the wallet.
  bool _isUnder(CardPocketState other) =>
      widget.savings && !other.widget.savings;

  /// Its size or its cards' are on their way, and not only a finger's doing.
  bool get _turning =>
      _body.to == (widget.closed ? 1 : 0) ||
      !_body.rests(.0002) ||
      !_out.rests(.00005);

  /// Tells the lip where it will stand, before anything has been moved on.
  void _aim() {
    final page = _page;
    if (page == null || !page.hasPixels || _top() == null) return;
    final to = _clock._want == null ? page.pixels : _clock._page.to;
    for (final (lip, out) in [(_held, false), (_laid, true)]) {
      final here = _out.at == (out ? 1 : 0);
      if (!_led) {
        // One that cannot be seen is there already.
        lip
          ..to = here && _body.at > 0 ? _lipNow : _lipEnd(to, out)
          ..settle();
      } else if (_clock._want == null) {
        // Scrolled by hand, it is wherever that puts it.
        lip.shift(_lipEnd(page.pixels, out) - _lipEnd(_seen, out));
      }
      if (!_clock._waits && !widget.closed && _isOut == out) {
        lip.to = _lipEnd(to, out);
      }
    }
    _seen = page.pixels;
  }

  bool _step(double dt, {required bool turning}) {
    _hold -= dt;
    final held = _hold > 0;
    // Laid out whole, the cards have some way to come before it can close.
    if (!widget.closed || _out.at < _Cue.home) {
      _time += dt * (widget.closed ? -_Cue.closes : _Cue.opens);
      _time = _time.clamp(0.0, 1.0);
    }
    _cue();
    final front = math.max(1.0, _many.to - 1);
    var moving = held || _time != (widget.closed ? 0 : 1);
    for (final card in _cards.values) {
      card.wait -= dt;
      if (card.wait <= 0) card.risen.to = card.shows ? 1 : 0;
      card.risen.step(dt, card.risen.to > 0 ? 14 : 18, damping: .92);
      // Going in, the ones behind have further to go and get there first.
      final behind = (1 - card.slot.at / front).clamp(0.0, 1.0);
      card.up.step(dt, card.up.to > 0 ? 12 - behind : 17, eased: true);
      if (!held) {
        card.slot.step(dt, 14, damping: .9);
        card.notes.step(dt, 14, damping: .9);
      }
      card.lift.step(dt, card.lift.to > card.lift.at ? 26 : 15, damping: .8);
      card.fan.step(
        dt,
        _finger == null ? 15 : 24,
        damping: _finger == null ? .5 : .62,
      );
      card.near.step(dt, 18, damping: .8);
      moving |=
          card.wait > 0 ||
          !card.risen.rests() ||
          !card.up.rests(.0002) ||
          !card.slot.rests() ||
          !card.notes.rests() ||
          !card.lift.rests() ||
          !card.fan.rests(.04) ||
          !card.near.rests(.004);
    }
    if (!held) {
      _many.step(dt, 14);
      _notes.step(dt, 14);
      _strip.step(dt, 14);
    }
    if (turning || !held) {
      for (final lip in [_held, _laid]) {
        lip.step(dt, turning ? _pace : 14, eased: turning);
      }
    }
    _flap.step(
      dt,
      _flap.to > 0 ? 36 : 17,
      damping: _flap.to > 0 ? 1 : .72,
      eased: true,
    );
    // It lands on the wallet, which does not give.
    if (_flap.at <= 0 && _flap.to == 0) _flap.settle();
    _sunk.step(dt, 21, eased: true);
    _body.step(dt, _pace, eased: true);
    _give.step(dt, _give.to > 0 ? 34 : 20, damping: .8);
    if (!_snapped && _flap.at == 0 || _snapped && _flap.at > .03) {
      _snapped = !_snapped;
      HapticFeedback.lightImpact();
    }
    _swing.step(dt, 14, damping: .8);
    moving |=
        !_many.rests() ||
        !_notes.rests() ||
        !_strip.rests(.01) ||
        !_held.rests(.05) ||
        !_laid.rests(.05) ||
        !_flap.rests() ||
        !_sunk.rests() ||
        !_body.rests(.0002) ||
        !_give.rests() ||
        !_swing.rests(.004);
    _out.step(dt, _pace, eased: true);
    if (_out.rests(.00005)) _out.settle();
    moving |= _out.at != _out.to;
    // At rest it is exactly where it belongs, and not a hair off for good.
    if (!moving) _settle();
    _measure();
    return moving;
  }

  void _settle() {
    for (final part in [
      ...[_flap, _sunk, _body, _give, _swing],
      ...[_many, _notes, _strip, _held, _laid],
    ]) {
      part.settle();
    }
    for (final card in _cards.values) {
      card.settle();
    }
  }

  /// Tells each part what the time on the line calls for.
  void _cue() {
    final open = !widget.closed;
    _flap.to = open || _time > _Cue.over ? 1 : 0;
    _sunk.to = _time > (open ? _Cue.drop : _Cue.lift) ? 1 : 0;
    _body.to = open || _time > _Cue.follow ? 1 : 0;
    final up = open ? _time > _Cue.rise : _out.at > _Cue.home;
    for (final card in _cards.values) {
      card.up.to = up ? 1 : 0;
    }
    _out.to = _isOut && _time > _Cue.rise ? 1 : 0;
  }

  void _measure() {
    var up = 1.0;
    for (final MapEntry(key: id, value: card) in _cards.entries) {
      card.shown.value = math.max(_out.at, _flying(id)?.out.value ?? 0);
      if (card.shows) up = math.min(up, card.up.at);
    }
    _up.value = up;
    _clear.value = math.min(up, _said);
    _tall.value = _height(_natural, _scale);
  }

  double _height(double lip, double scale) =>
      lip + _layout.cut.front.height * scale + _Layout.below;

  /// How tall it will be.
  double get _ending => widget.closed
      ? _height(_layout.cut.rim * _Layout.shut, _Layout.shut)
      : _height(_packEnd(_isOut), 1);

  void _move() {
    if (!Motion.reduced(context)) return _wake();
    _time = widget.closed ? 0 : 1;
    _out
      ..to = _isOut ? 1 : 0
      ..settle();
    _cue();
    _settle();
    if (_snapped != widget.closed) {
      _snapped = widget.closed;
      HapticFeedback.lightImpact();
    }
    _measure();
    _led = false;
    for (final pocket in _clock._pockets) {
      pocket._moves.value++;
    }
  }

  /// How large the leather is drawn: a closed wallet is smaller in the hand,
  /// and any gives a little when it is pressed.
  double get _scale => ui.lerpDouble(_Layout.shut, 1, _body.at)!;
  double get _drawn => _scale * (1 - .016 * _give.at);

  /// How deep an open wallet's whole pack is.
  double _pack(double many, double notes, double strip, double out) {
    final standing = many * strip;
    final laid =
        many * (_layout.card.height + _Layout.gap) +
        notes * _Layout.note +
        _layout.cut.rim;
    return standing + (laid - standing) * out;
  }

  double get _packNow => _pack(_many.at, _notes.at, _strip.at, _out.at);
  double _packEnd(bool out) =>
      _pack(_many.to, _notes.to, _strip.to, out ? 1 : 0);

  /// Where the lip of the pocket is with the whole pack above it.
  double get _natural => _shutting(_packNow);

  /// The way from where the lip of a closed wallet is to [open].
  double _shutting(double open) =>
      ui.lerpDouble(_layout.cut.rim * _Layout.shut, open, _body.at)!;

  /// Finding them walks up to the page, so they are asked for once and handed
  /// on.
  _Lips get _lips {
    if (!_led) {
      final full = _lipNow;
      return (now: _shutting(full), full: full, held: full, laid: full);
    }
    final now = _clock._want == null ? _page?.pixels ?? _seen : _seen;
    double at(Sprung lip, bool out) => now == _seen
        ? lip.at
        : lip.at + _lipEnd(now, out) - _lipEnd(_seen, out);
    final held = at(_held, false), laid = at(_laid, true);
    final full = ui.lerpDouble(held, laid, _out.at)!;
    return (now: _shutting(full), full: full, held: held, laid: laid);
  }

  double get _lipNow => _inSight(_packNow, _strip.at, _page?.pixels ?? 0, 0);

  /// Where the lip will be with everything at rest and the page at [pixels].
  double _lipEnd(double pixels, bool out) =>
      _inSight(_packEnd(out), _strip.to, pixels, _clock._growth(this));

  /// No lower than leaves the leather in sight.
  double _inSight(double pack, double least, double pixels, double lower) {
    final page = _page, top = _top();
    if (_plain || page == null || top == null || !page.hasViewportDimension) {
      return pack;
    }
    final lowest =
        page.viewportDimension - _foot - _layout.peek - (top + lower - pixels);
    return math.min(pack, math.max(least, lowest));
  }

  /// How far down the page the pocket starts.
  double? _top() {
    final box = context.findRenderObject();
    final page = RenderAbstractViewport.maybeOf(box);
    return page?.getOffsetToReveal(box!, 0).offset;
  }

  /// The flight a card is on, if it is out of the wallet.
  CardFlight? _flying(String id) =>
      _clock._flight?.id == id ? _clock._flight : null;

  void _carry() {
    final id = _clock._flight?.id ?? _flew;
    final card = _cards[id];
    _flew = _clock._flight?.id;
    if (card == null) return;
    card.shown.value = math.max(_out.at, _flying(id!)?.out.value ?? 0);
    card.flown.value++;
  }

  String? _flew;

  /// Where on the screen a card stands, or would if it were not on its way.
  Rect? placeOf(String id) {
    final card = _cards[id];
    if (card == null || !mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final size = _layout.card * _size(card);
    return box.localToGlobal(
          Offset((_layout.width - size.width) / 2, _at(card, _lips)),
        ) &
        size;
  }

  /// Where the top of a card is drawn and how large, on its way or not.
  ({Offset at, double scale}) _drawnAt(String id, _Lips lips) {
    final card = _cards[id]!;
    final flight = _flying(id);
    if (flight == null) {
      final scale = _size(card);
      final x = (_layout.width - _layout.card.width * scale) / 2;
      return (at: Offset(x, _at(card, lips)), scale: scale);
    }
    final box = context.findRenderObject()! as RenderBox;
    return (
      at: flight.at - box.localToGlobal(Offset.zero),
      scale: flight.width / _layout.card.width,
    );
  }

  /// The top edge of a card, given where the lip is.
  double _at(_Held card, _Lips lips) {
    // Only an edge of it is out of a closed wallet, in front of the lining.
    final behind = math.max(0, _many.at - 1 - card.slot.at);
    final step = math.min(
      3.4,
      _layout.cut.rim * .56 / math.max(1, _many.at - 1),
    );
    final edge = -(2.6 + behind * step) * _scale;
    final standing = _stands(card, lips) - lips.full;
    final y =
        lips.now +
        edge +
        // Never further up than the wallet has gone down to let them.
        (standing - edge) * card.up.at * _body.at +
        card.fan.at;
    final inside = lips.now + _layout.cut.notch + 10;
    return inside +
        (y - inside) * card.risen.at -
        card.lift.at * 22 +
        _give.at * 1.5;
  }

  /// How large it is drawn: those further back are further away.
  double _size(_Held card) {
    final behind =
        (_many.at - 1 - card.slot.at) * (1 - _out.at.clamp(0.0, 1.0));
    final step = math.min(.017, .105 / math.max(1, _many.at - 1));
    return (1 - math.max(0, behind) * step + card.near.at * .014) * _drawn;
  }

  /// Where it stands when nobody is touching it.
  double _stands(_Held card, _Lips lips) {
    final out = _out.at;
    final slot = card.slot.at;
    // Those at the back are drawn first, and the rest are drawn after them.
    final share = math
        .pow(out.clamp(0.0, 1.0), 1 + .4 * slot / math.max(1, _many.at))
        .toDouble();
    // What has not been drawn up yet waits in the pocket, its edge showing.
    double kept(double own, double lip) {
      const edge = 20.0;
      final under = own - (lip - edge);
      return under <= 0 ? own : lip - edge + edge * under / (under + edge);
    }

    return ui.lerpDouble(
      kept(slot * _strip.at, lips.held),
      kept(
        slot * (_layout.card.height + _Layout.gap) +
            card.notes.at * _Layout.note,
        lips.laid,
      ),
      share,
    )!;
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
    final y = top + _at(card, _lips);
    // Turning under a finger, it catches the light.
    final caught = card.near.at * (.16 + .22 * _swing.at);
    return (y / 620 + _out.speed * .04 + caught).clamp(-.3, 1.3);
  }

  // A finger through the pack. Whatever else it turns out to be doing, the
  // cards give a little under it; one that lands and then moves is going
  // through them, and they part for it.
  void _touch(PointerEvent event) {
    if (_finger != null && _finger != event.pointer) return;
    if (_opening || Motion.reduced(context)) return;
    final lips = _lips, lip = lips.now;
    var y = event.localPosition.dy;
    final leather = widget.closed || y >= lip;
    if (event is PointerDownEvent && leather) {
      _pressed = event.localPosition;
      _give.to = 1;
      _wake();
    } else if (_pressed case final from?
        when (event.localPosition - from).distance > kTouchSlop) {
      _letGo();
    }
    if (_riffling) {
      y = y.clamp(0, lip - 1);
    } else if (y < 0 || leather || _pressed != null) {
      return _finger == null ? null : _part(null);
    }
    _finger = event.pointer;
    _swing.to = (event.localPosition.dx / _layout.width * 2 - 1).clamp(-1, 1);
    int? under;
    for (final (i, account) in _showing.indexed) {
      if (_stands(_cards[account.id]!, lips) <= y) under = i;
    }
    _part(under);
  }

  void _letGo() {
    _pressed = null;
    _give.to = 0;
    _wake();
  }

  void _part(int? under) {
    final crossed = under != _under && _under != null && under != null;
    _under = under;
    if (crossed && _riffling) HapticFeedback.selectionClick();
    final grip = _riffling ? 1.0 : .38;
    final room = 1 - .6 * _out.at.clamp(0.0, 1.0);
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
    if (!Motion.reduced(context)) _wake();
  }

  void _riffle(DragStartDetails details) {
    _riffling = true;
    HapticFeedback.selectionClick();
    _part(_under);
  }

  void _release([PointerEvent? event]) {
    if (_pressed != null) _letGo();
    if (event != null && event.pointer != _finger) return;
    _finger = null;
    _riffling = false;
    _swing.to = 0;
    _part(null);
  }

  /// Laid out whole there is nothing to go through, and the page is long.
  bool _mayRiffle(double moved, Duration since) {
    if (_finger == null || _under == null) return false;
    if (_out.at >= .02 || widget.closed) return false;
    // Where the page has nowhere to go, the cards are all that is meant. A
    // phone calls 8 points a drag, and a slow finger is over that in this long.
    final page = _page;
    return page == null ||
        since >= const Duration(milliseconds: 60) ||
        (moved > 0
            ? page.pixels <= page.minScrollExtent
            : page.pixels >= page.maxScrollExtent);
  }

  /// Closing it or putting the cards back shortens the page under whoever is
  /// far down it, so the page goes back up with them.
  void _follow({required bool back}) {
    final page = _page, top = _top();
    if (page == null || top == null) return;
    // Called round before it got there, it goes back to where it was.
    if (!back) {
      if (_clock._want != null) _clock._want = _clock._from;
      return;
    }
    // Put back below the screen, it is not the one being looked at.
    if (top - page.pixels > page.viewportDimension) return;
    final to = math.max(page.minScrollExtent, top + _clock._growth(this) - 120);
    if (!Motion.reduced(context)) {
      _clock._send(page, to);
    } else if (page.pixels > to) {
      page.jumpTo(to);
    }
  }

  /// The card itself goes to the head of its own page, and comes back.
  Future<void> _open(AccountViewData account) async {
    if (_opening) return;
    _opening = true;
    final id = account.id;
    final before = _flying(id);
    final flight = CardFlight(
      Navigator.of(context),
      id: id,
      strip: _layout.strip,
      still: Motion.reduced(context),
      place: () => _clock._placeOf(id),
      from: before == null
          ? placeOf(id)!
          : before.at & (_layout.card * (before.width / _layout.card.width)),
    );
    _clock._fly(flight);
    // Its place is where it stands at rest, whatever the finger did to it.
    _cards[id]!.lift.to = 0;
    _wake();
    await Navigator.push(
      context,
      AccountRoute(
        viewModel: widget.viewModel,
        account: account,
        flight: flight,
      ),
    );
    _opening = false;
  }

  void _press(AccountViewData account, bool down) {
    if (_opening || Motion.reduced(context)) return;
    _cards[account.id]?.lift.to = down ? .35 : 0;
    _wake();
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
        card.up.at = widget.closed ? 0 : 1;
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
    if (!still) _wake();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.accounts;
    return LayoutBuilder(
      builder: (context, space) {
        final width = space.maxWidth - cardInset;
        final layout = _layout = _Layout(
          width: space.maxWidth,
          count: accounts.length,
          strip: math.max(widget.strip, faceStrip(context)),
          card: Size(width, faceHeight(context, width)),
        );
        if (_madeFor != layout) _made.clear();
        _madeFor = layout;
        _place(layout.strip);
        _measure();
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final touch = MediaQuery.maybeGestureSettingsOf(context);
        final flow = Flow(
          clipBehavior: Clip.none,
          delegate: _Pack(
            this,
            layout,
            Listenable.merge([_light, _clock._air]),
          ),
          children: [
            CustomPaint(painter: WalletBack(ratio, savings: widget.savings)),
            for (final (i, account) in accounts.indexed)
              KeyedSubtree(
                key: ValueKey(account.id),
                child: IgnorePointer(
                  ignoring: widget.closed || !_showsHere(account),
                  child: ExcludeSemantics(
                    excluding: widget.closed || !_showsHere(account),
                    child: _made[account.id] ??= _card(account, i, layout),
                  ),
                ),
              ),
            _front(context, ratio, layout),
            // The leather under it is what is touched.
            IgnorePointer(
              child: CustomPaint(
                painter: WalletStrap(
                  ratio,
                  savings: widget.savings,
                  // Pressed, it starts to come up off its snap.
                  turn: () => _flap.at + .035 * _give.at * (1 - _flap.at),
                  sunk: () => _sunk.at,
                  moves: _moves,
                ),
              ),
            ),
            IgnorePointer(child: CustomPaint(painter: SnapGlint(_hint))),
          ],
        );
        return ValueListenableBuilder(
          valueListenable: _tall,
          builder: (_, height, child) => SizedBox(height: height, child: child),
          child: Listener(
            onPointerDown: _touch,
            onPointerMove: _touch,
            onPointerUp: _release,
            onPointerCancel: _release,
            child: RawGestureDetector(
              excludeFromSemantics: true,
              // All of a closed wallet opens it. A card that is up is its own.
              behavior: widget.closed ? HitTestBehavior.opaque : null,
              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      () => TapGestureRecognizer(debugOwner: this),
                      (tap) => tap
                        ..gestureSettings = touch
                        ..onTap = widget.onToggle,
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
            clipper: _Pocketed(
              this,
              account.id,
              Listenable.merge([_light, _cards[account.id]!.flown]),
            ),
            // What is cut moves every frame, and what is on the card does not.
            child: RepaintBoundary(
              child: AccountFace(
                viewModel: widget.viewModel,
                account: account,
                strip: layout.strip,
                out: _cards[account.id]!.shown,
                up: account.isCash ? _up : _clear,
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

  Widget _front(BuildContext context, double ratio, _Layout layout) {
    final many = widget.accounts.length, seen = _showing.length;
    final name = widget.savings ? 'Savings' : 'Everyday';
    final words = '${name.toUpperCase()} · $many';
    return Semantics(
      button: true,
      label: [
        '$name wallet',
        widget.closed ? 'closed' : 'open',
        '$many ${many == 1 ? 'account' : 'accounts'}',
        if (seen < many) '$seen showing',
      ].join(', '),
      onTapHint: widget.closed ? 'open it' : 'close it',
      onTap: widget.onToggle,
      child: CustomPaint(
        painter: WalletFront(
          ratio,
          savings: widget.savings,
          words: words,
          type: math.min(
            MediaQuery.textScalerOf(context).scale(10),
            (layout.width - 72) / words.length / .92,
          ),
        ),
      ),
    );
  }
}

/// Room round a face for its shadow and the notes behind it.
Rect _open(Size size) =>
    Rect.fromLTRB(-24, -40, size.width + 24, size.height + 24);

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
    final lips = state._lips;
    final (:at, :scale) = state._drawnAt(id, lips);
    final foot =
        (lips.now +
            (state._layout.cut.front.height - 24) * state._drawn -
            at.dy) /
        scale;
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

/// The sizes of things, which only a change of screen or type alters.
@immutable
class _Layout {
  const _Layout({
    required this.width,
    required this.count,
    required this.strip,
    required this.card,
  });

  static const gap = 14.0;

  /// How much more a note takes above it, for the two that stand behind it.
  static const note = 6.0;

  /// How large a closed wallet is drawn beside an open one.
  static const shut = .92;

  /// Kept under the leather for the shadow it throws.
  static const below = 14.0;

  final double width;
  final int count;

  /// What stands clear of the card in front.
  final double strip;
  final Size card;

  WalletCut get cut => WalletCut(width);

  /// How much of the leather stays above the bar: down past its notch and snap,
  /// which is enough to know it by and to touch.
  double get peek => cut.front.height * .42;

  @override
  bool operator ==(Object other) =>
      other is _Layout &&
      other.width == width &&
      other.count == count &&
      other.strip == strip &&
      other.card == card;

  @override
  int get hashCode => Object.hash(width, count, strip, card);
}

class _Pack extends FlowDelegate {
  _Pack(this.state, this.layout, Listenable moves) : super(repaint: moves);

  final CardPocketState state;
  final _Layout layout;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(
        i == 0
            ? Size(layout.width, layout.cut.front.height * .5)
            : i <= layout.count
            ? layout.card
            : layout.cut.front,
      );

  @override
  void paintChildren(FlowPaintingContext context) {
    final lips = state._lips;
    final drawn = state._drawn;
    // Pressed, it goes away from the finger and not up the page.
    final give = (state._scale - drawn) * layout.cut.front.height / 2;
    Matrix4 leather(double above) => Matrix4.identity()
      ..translateByDouble(layout.width / 2, lips.now + give, 0, 1)
      ..scaleByDouble(drawn, drawn, 1, 1)
      ..translateByDouble(-layout.width / 2, -above, 0, 1);
    final strap = layout.count + 2;
    final behind = WalletStrap.behind(state._flap.at);
    if (behind) context.paintChild(strap, transform: leather(0));
    context.paintChild(0, transform: leather(layout.cut.rim));
    // Drawn quickly, the cards lean back from the pull.
    final lean = (state._out.speed * .055).clamp(-.22, .22);
    for (final (i, account) in state.widget.accounts.indexed) {
      final card = state._cards[account.id]!;
      final flies = state._flying(account.id) != null;
      if (card.gone && !flies) continue;
      final near = card.near.at;
      final (:at, :scale) = state._drawnAt(account.id, lips);
      final transform = Matrix4.translationValues(
        at.dx + layout.card.width * scale / 2,
        at.dy,
        0,
      );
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
    context.paintChild(layout.count + 1, transform: leather(0));
    if (!behind) context.paintChild(strap, transform: leather(0));
    context.paintChild(strap + 1, transform: leather(0));
  }

  @override
  bool shouldRelayout(_Pack old) => old.layout != layout;

  @override
  bool shouldRepaint(_Pack old) => true;
}
