import 'package:flutter/material.dart';

/// Every duration and curve in the app.
///
/// Four lengths and one curve, so two things moving at once always look like
/// one gesture. Anything not expressible here should not be moving.
abstract final class Motion {
  /// A press, a colour, a tick.
  static const quick = Duration(milliseconds: 160);

  /// Something changing place: a pill, a tab, a disclosure.
  static const base = Duration(milliseconds: 300);

  /// A screen arriving, a row opening into its entry.
  static const slow = Duration(milliseconds: 460);

  /// Home's form unfolding. The one long animation there is.
  static const hero = Duration(milliseconds: 1400);

  /// Leaves at once, lands softly.
  static const curve = Cubic(.16, 1, .3, 1);

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// [duration], or nothing at all when the phone asks for less motion.
  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}

/// How one full screen replaces another: the new one rises a little and
/// clears, the old one recedes by less. Applied to every route by the theme.
class GlazePageTransitions extends PageTransitionsBuilder {
  const GlazePageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Motion.reduced(context)) return child;
    final arrive = CurvedAnimation(
      parent: animation,
      curve: Motion.curve,
      reverseCurve: Curves.easeInCubic,
    );
    final recede = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Motion.curve,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween(
        begin: Offset.zero,
        end: const Offset(-.06, 0),
      ).animate(recede),
      child: SlideTransition(
        position: Tween(
          begin: const Offset(.12, 0),
          end: Offset.zero,
        ).animate(arrive),
        child: FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: const Interval(0, .5, curve: Curves.easeOut),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A route that opens out of the thing that was tapped and closes back into
/// it.
///
/// [origin] is the context of the row, plate or button itself. Its box is
/// measured now, so the page grows from where the finger actually was.
Route<T> growRoute<T>(BuildContext origin, WidgetBuilder builder) {
  final box = origin.findRenderObject() as RenderBox?;
  final navigator = Navigator.of(origin).context.findRenderObject();
  final from = box != null && box.hasSize && box.attached
      ? box.localToGlobal(Offset.zero, ancestor: navigator) & box.size
      : null;
  final duration = Motion.of(origin, Motion.slow);
  return PageRouteBuilder<T>(
    transitionDuration: duration,
    reverseTransitionDuration: duration * .75,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, secondary, child) {
      if (from == null || duration == Duration.zero) return child;
      final t = CurvedAnimation(
        parent: animation,
        curve: Motion.curve,
        reverseCurve: Curves.easeInOutCubic,
      );
      return AnimatedBuilder(
        animation: t,
        // Kept in the tree at rest too: swapping the wrapper away on arrival
        // would rebuild the page's State the moment it finished opening.
        builder: (context, page) {
          final size = MediaQuery.sizeOf(context);
          final window = Rect.lerp(from, Offset.zero & size, t.value)!;
          return Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: .28 * t.value),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: window,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22 * (1 - t.value)),
                  child: ColoredBox(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: size.width,
                      maxWidth: size.width,
                      minHeight: size.height,
                      maxHeight: size.height,
                      child: Opacity(
                        opacity: const Interval(
                          .1,
                          .6,
                        ).transform(t.value.clamp(0, 1)),
                        child: page,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: child,
      );
    },
  );
}
