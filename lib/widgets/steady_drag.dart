import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Knows whether a finger came to rest before it moved.
///
/// The pages behind these pictures turn and scroll with the same movements. A
/// swipe is across the slop almost before the finger has landed; somebody
/// reading a picture lands first and then moves. So a swipe is left for the
/// page.
mixin _Landing on OneSequenceGestureRecognizer {
  /// Longer than a swipe takes to be one.
  static const _rest = Duration(milliseconds: 110);

  Duration _down = Duration.zero;
  Duration _now = Duration.zero;

  Duration get since => _now - _down;

  bool get landed => since >= _rest;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down = _now = event.timeStamp;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    _now = event.timeStamp;
    super.handleEvent(event);
  }
}

/// A sideways drag that was meant for the picture under it.
class SteadyDrag extends HorizontalDragGestureRecognizer with _Landing {
  SteadyDrag({super.debugOwner});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      landed &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
}

/// The same up and down, over a picture on a page that scrolls.
class SteadyPull extends VerticalDragGestureRecognizer with _Landing {
  SteadyPull(this.may, {super.debugOwner});

  /// Whether a finger that has gone this far, this long after it landed, is
  /// reading what is here.
  final bool Function(double moved, Duration since) may;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      may(globalDistanceMoved, since);
}

/// Reads a picture by touch: a steady drag along it, or a tap.
class SteadyTouch extends StatelessWidget {
  const SteadyTouch({
    super.key,
    required this.onDrag,
    required this.onRelease,
    required this.onTap,
    required this.child,
  });

  /// Where the finger is, from the picture's own left edge.
  final ValueChanged<double> onDrag;
  final VoidCallback onRelease;
  final ValueChanged<double> onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      SteadyDrag: GestureRecognizerFactoryWithHandlers<SteadyDrag>(
        () => SteadyDrag(debugOwner: this),
        (drag) => drag
          // Or the page, which is told, always hears of it first.
          ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
          ..onStart = ((d) => onDrag(d.localPosition.dx))
          ..onUpdate = ((d) => onDrag(d.localPosition.dx))
          ..onEnd = ((_) => onRelease()),
      ),
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            () => TapGestureRecognizer(debugOwner: this),
            (tap) => tap.onTapUp = (d) => onTap(d.localPosition.dx),
          ),
    },
    child: child,
  );
}
