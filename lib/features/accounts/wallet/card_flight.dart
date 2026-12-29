import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../app/motion.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_screen.dart';
import 'wallet_kit.dart';

/// Something a page came out of the list below it with, that a [PullBack] can
/// take hold of.
abstract interface class Pulled {
  /// See [CardFlight.still].
  bool get still;
  ValueNotifier<bool> get settled;

  /// It is past being caught.
  bool get gone;
  bool holds(Offset point);
  void hold(Offset point);
  void drag(Offset by);
  bool release(Offset speed);
}

/// A card between the wallet and the head of its own page, either way, and in a
/// hand on the way back.
///
/// It is drawn twice in one place. The wallet draws its own card out where this
/// has it, in its order among the others; the page's card is over everything,
/// and clears once the page has. So the card goes in behind what stands before
/// it, and what is left at the end is the wallet's own.
class CardFlight extends ChangeNotifier implements Pulled {
  CardFlight(
    TickerProvider vsync, {
    required this.id,
    required this.strip,
    required this.still,
    required this.place,
    required Rect from,
  }) : _slot = from,
       _x = Sprung(from.left),
       _y = Sprung(from.top) {
    _mover = Mover(vsync, _step);
    if (still) {
      _near.at = 1;
      settled.value = true;
    }
  }

  /// The account.
  final String id;

  /// How much of the card its wallet shows, which its page keeps to.
  final double strip;

  /// Nothing flies for somebody who asked for less motion: the page fades.
  @override
  final bool still;

  /// Where the wallet has the card, asked every frame because it may have
  /// moved; null once the wallet has no such card.
  final Rect? Function() place;

  /// Where the page has it; null until the page is laid out.
  Rect? Function()? head;

  late final Mover _mover;
  Rect _slot;
  Rect? _head;
  final Sprung _x, _y;

  /// 0 in the wallet, 1 on the page. All that is not a place goes by it.
  final _near = Sprung(0);

  /// At rest at the head of its page, and part of it.
  @override
  final settled = ValueNotifier(false);

  /// How much of the whole face is laid out.
  late final out = ValueNotifier<double>(still ? 1 : 0);

  bool _back = false;
  bool _held = false;
  bool _over = false;

  /// The wallet has gone, and the page has to end this.
  bool orphan = false;

  /// The page has nothing left to draw and can go.
  @override
  bool get gone => _back && _near.at <= _clear.$1;

  /// Everything has come to rest in the wallet.
  VoidCallback? onLanded;

  // By how near the page is: the page's card, its ground, and its words, which
  // are gone before the wallet's can be read under them. A hand never takes it
  // below [_least], so the card in it stays whole.
  static const _clear = (.16, .42), _ground = (.44, .9), _said = (.86, .985);
  static const _least = .62;
  static double _in((double, double) part, double at) =>
      ((at - part.$1) / (part.$2 - part.$1)).clamp(0.0, 1.0);

  /// How plainly the page's own card is drawn over the wallet's.
  double get cover => _in(_clear, _near.at);

  /// How much of the page's ground hides the wallet.
  double get ground => still ? 1 : _in(_ground, _near.at);
  static final words = CurveTween(curve: Interval(_said.$1, _said.$2));

  /// How far the page has sunk as it lets go.
  double get sag => still ? 0 : 20 * (1 - _in(_said, _near.at));

  double get near => _near.at;

  /// How wide it is drawn when it is this near.
  double _wide(double near) =>
      ui.lerpDouble(_slot.width, _head?.width ?? _slot.width, near)!;
  double get width => _wide(_near.at);
  Offset get at => Offset(_x.at, _y.at);

  @override
  bool holds(Offset point) =>
      (at & Size(width, width * _slot.height / _slot.width)).contains(point);

  // In a hand. The point of the card that was taken stays under the finger,
  // whatever size the card is.
  Offset _finger = Offset.zero, _grip = Offset.zero;
  bool _would = false;

  /// How far down it must be brought to go back by itself.
  static const enough = 96.0;

  /// How fast it must be going, down to go back or up to stay, in points a
  /// second.
  static const _flick = 650.0, _refused = -250.0;

  double get _pulled => _finger.dy - (_head!.top + _grip.dy * _head!.width);

  /// Sets off for the page.
  void open() {
    if (!still) _mover.wake();
  }

  /// Takes it from under [point], on the page or on its way.
  @override
  void hold(Offset point) {
    if (_over || _head == null && !_meet()) return;
    if (settled.value) _stand();
    _held = true;
    final size = Size(width, width * _head!.height / _head!.width);
    _finger = Offset(
      point.dx.clamp(at.dx, at.dx + size.width),
      point.dy.clamp(at.dy, at.dy + size.height),
    );
    _grip = (_finger - at) / width;
    _would = _pulled > enough;
    settled.value = false;
    _mover.wake();
  }

  @override
  void drag(Offset by) {
    if (!_held) return;
    _finger += by;
    if (_would != _pulled > (_would ? enough * .85 : enough)) {
      _would = !_would;
      if (_would) HapticFeedback.selectionClick();
    }
    _follow();
    _mover.wake();
    notifyListeners();
  }

  void _follow() {
    // Above its place there is nowhere for it to go.
    final over = math.min(0.0, _pulled) * .75;
    final to = _finger - Offset(0, over) - _grip * width;
    _x.start(to.dx);
    _y.start(to.dy);
  }

  /// Whether letting go at [speed], having come [far] down, sends it back.
  static bool sends(Offset speed, double far) =>
      speed.dy > _flick || speed.dy > _refused && far > enough;

  /// Lets go of it at [speed]. True if that sends it back to the wallet.
  @override
  bool release(Offset speed) {
    if (!_held) return _back;
    _held = false;
    final back = sends(speed, _pulled);
    // What it was doing it goes on doing, and that includes shrinking.
    final own = speed - _grip * ((_wide(1) - _wide(0)) * _near.speed);
    _back = back;
    if (still) {
      if (!back) _arrive();
      return back;
    }
    _aim();
    _x.start(_x.at, speed: own.dx, rate: _rate);
    _y.start(_y.at, speed: own.dy, rate: _rate);
    _near
      ..to = back ? 0 : 1
      ..start(_near.at, speed: _near.speed, rate: _rate);
    _mover.wake();
    return back;
  }

  /// Sends it back to the wallet from wherever it is.
  void close() {
    if (_back || _over || still) return;
    _held = false;
    if (settled.value && _meet()) _stand();
    _back = true;
    settled.value = false;
    _mover.wake();
  }

  bool _meet() => (_head = head?.call() ?? _head) != null;

  /// Takes up its place on the page, wherever that has been scrolled to.
  void _stand() {
    _meet();
    _x.start(_head!.left);
    _y.start(math.max(_head!.top, -_head!.height));
  }

  static const _rate = 15.0;

  void _aim() {
    if (!_back) {
      _x.to = _head!.left;
      _y.to = _head!.top;
    } else if (place() case final now?) {
      // With the page gone it belongs to the wallet, and goes where that does.
      if (gone) _y.shift(now.top - _slot.top);
      _slot = now;
      _x.to = now.left;
      _y.to = now.top;
    } else if (!_lost) {
      _lost = true;
      _x.to = _x.at;
      _y.to = _y.at + 30;
    }
  }

  /// The wallet has no place for it any more, so it fades where it is.
  bool _lost = false;

  bool _step(double dt) {
    if (!_meet()) return true;
    if (_held) {
      final pulled = math.max(0.0, _pulled);
      _near
        ..to = 1 - (1 - _least) * (1 - math.exp(-pulled / 90))
        ..step(dt, 30);
      _follow();
      _tell();
      return !_near.rests();
    }
    _aim();
    _near.to = _back ? 0 : 1;
    for (final part in [_x, _y, _near]) {
      part.step(dt, _rate, eased: true);
    }
    final rests = _x.rests(.05) && _y.rests(.05) && _near.rests(.0005);
    if (rests) _arrive();
    _tell();
    if (rests && _back) {
      _over = true;
      SchedulerBinding.instance.addPostFrameCallback((_) => onLanded?.call());
    }
    return !rests;
  }

  void _arrive() {
    _aim();
    for (final part in [_x, _y, _near]) {
      part.settle();
    }
    if (_back) return;
    _near.at = 1;
    settled.value = true;
    if (still) notifyListeners();
  }

  void _tell() {
    out.value = _in(const (.24, _least), _near.at);
    notifyListeners();
  }

  @override
  void dispose() {
    _over = true;
    _mover.dispose();
    super.dispose();
  }
}

/// An account's page, over the wallet its card came from.
class AccountRoute extends PageRoute<void> {
  AccountRoute({
    required this.viewModel,
    required this.account,
    required this.flight,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final CardFlight flight;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => Motion.quick;

  /// A fade is what is left when motion is turned off, so that must not turn it
  /// off too.
  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    animationBehavior: AnimationBehavior.preserve,
    vsync: navigator!,
  );

  @override
  TickerFuture didPush() {
    final pushed = super.didPush();
    if (!flight.still) {
      flight
        ..addListener(_follow)
        ..open();
      _follow();
    }
    return pushed;
  }

  @override
  bool didPop(void result) {
    final popped = super.didPop(result);
    // Popped by something other than its card coming down, it comes down now.
    if (!flight.still && !flight.gone) {
      flight.close();
      _follow();
    }
    return popped;
  }

  /// The route is wherever the card is.
  void _follow() {
    if (!flight.gone) {
      controller!.value = flight.settled.value
          ? 1
          : flight.near.clamp(.001, .999);
      return;
    }
    flight.removeListener(_follow);
    controller!.value = 0;
    if (isActive) isCurrent ? navigator!.pop() : navigator!.removeRoute(this);
  }

  @override
  void dispose() {
    flight.removeListener(_follow);
    if (flight.orphan || flight.still) flight.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => AccountScreen(viewModel: viewModel, account: account, flight: flight);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final ground = Theme.of(context).scaffoldBackgroundColor;
    if (flight.still) {
      return FadeTransition(
        opacity: animation,
        child: ColoredBox(color: ground, child: child),
      );
    }
    return AnimatedBuilder(
      animation: flight,
      builder: (_, page) => ColoredBox(
        color: ground.withValues(alpha: flight.ground),
        child: Transform.translate(offset: Offset(0, flight.sag), child: page),
      ),
      child: child,
    );
  }
}

/// The card at the head of its page, drawn wherever its flight has it.
class FlyingCard extends StatefulWidget {
  const FlyingCard({super.key, required this.flight, required this.child});

  final CardFlight? flight;
  final Widget child;

  @override
  State<FlyingCard> createState() => _FlyingCardState();
}

class _FlyingCardState extends State<FlyingCard> {
  @override
  void initState() {
    super.initState();
    widget.flight?.head = _place;
  }

  Rect? _place() {
    if (!mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return (box.localToGlobal(Offset.zero) - Offset(0, widget.flight!.sag)) &
        box.size;
  }

  @override
  Widget build(BuildContext context) => Flow(
    clipBehavior: Clip.none,
    delegate: _Carried(widget.flight, _place),
    children: [widget.child],
  );
}

class _Carried extends FlowDelegate {
  _Carried(this.flight, this.place) : super(repaint: flight);

  final CardFlight? flight;
  final Rect? Function() place;

  @override
  void paintChildren(FlowPaintingContext context) {
    final flight = this.flight;
    if (flight == null || flight.settled.value) return context.paintChild(0);
    final cover = flight.cover;
    if (cover == 0) return;
    final by = flight.at - place()!.topLeft - Offset(0, flight.sag);
    final scale = flight.width / context.size.width;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(by.dx, by.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      opacity: cover,
    );
  }

  @override
  bool shouldRepaint(_Carried old) => old.flight != flight;
}

/// Takes the card of the page inside it when that is pulled down from its top,
/// or touched while it is on its way.
class PullBack extends StatefulWidget {
  const PullBack({
    super.key,
    required this.flight,
    required this.page,
    required this.onBack,
    required this.child,
  });

  final Pulled flight;
  final ScrollController page;

  /// Let go of where nothing flies back.
  final VoidCallback onBack;
  final Widget child;

  @override
  State<PullBack> createState() => _PullBackState();
}

class _PullBackState extends State<PullBack> {
  bool _top = false, _caught = false, _pulling = false;

  Pulled get flight => widget.flight;

  void _down(PointerDownEvent event) {
    if (_pulling || _caught) return;
    final page = widget.page.position;
    _top = page.pixels <= page.minScrollExtent;
    if (!flight.settled.value && !flight.gone && flight.holds(event.position)) {
      _caught = true;
      flight.hold(event.position);
    }
  }

  void _up(PointerEvent event) {
    if (_caught && !_pulling) _let(Offset.zero);
  }

  void _let(Offset speed) {
    _caught = _pulling = false;
    if (flight.release(speed) && flight.still) widget.onBack();
  }

  /// Down, more than across, and from the very top.
  bool _may(Offset moved, double slop) =>
      _caught ||
      flight.settled.value &&
          _top &&
          moved.dy > slop &&
          moved.dy > moved.dx.abs();

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _Pull: GestureRecognizerFactoryWithHandlers<_Pull>(
          () => _Pull(_may, debugOwner: this),
          (pull) => pull
            ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
            ..onStart = (start) {
              _pulling = true;
              if (!_caught) flight.hold(start.globalPosition);
            }
            ..onUpdate = ((moved) => flight.drag(moved.delta))
            ..onEnd = ((end) => _let(end.velocity.pixelsPerSecond)),
        ),
      },
      child: widget.child,
    ),
  );
}

class _Pull extends PanGestureRecognizer {
  _Pull(this.may, {super.debugOwner});

  final bool Function(Offset moved, double slop) may;

  int? _pointer;
  Offset _from = Offset.zero, _moved = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer == null) {
      _pointer = event.pointer;
      _from = event.position;
      _moved = Offset.zero;
    }
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer == _pointer) _moved = event.position - _from;
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => may(_moved, deviceTouchSlop ?? kTouchSlop);
}
