import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A sideways drag that was meant for the picture under it.
///
/// The pages behind these pictures turn with the same movement. A swipe is
/// across the slop almost before the finger has landed; somebody reading a
/// picture lands first and then moves. So a swipe is left for the page.
class SteadyDrag extends HorizontalDragGestureRecognizer {
  SteadyDrag({super.debugOwner});

  /// Longer than a swipe takes to be one.
  static const landed = Duration(milliseconds: 110);

  Duration _down = Duration.zero;
  Duration _now = Duration.zero;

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

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      _now - _down >= landed &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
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
