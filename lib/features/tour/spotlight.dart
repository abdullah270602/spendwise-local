import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';

/// One stop on the walkthrough.
@immutable
class SpotlightStop {
  const SpotlightStop({
    required this.title,
    required this.body,
    this.rect,
    this.onEnter,
  });

  final String title;
  final String body;

  /// What to cut out of the scrim, in global coordinates. Null dims the whole
  /// screen, which is right for a stop that is about the screen itself.
  final Rect Function()? rect;

  /// Run before the stop is drawn, e.g. to switch to the tab being described.
  final VoidCallback? onEnter;
}

/// A spotlight walkthrough over the live app.
///
/// Deliberately opt-in and short. The measured record for tours that fire on
/// their own is poor -- a controlled study found people who took one no more
/// successful than those who skipped it, and more likely to call the task
/// hard -- but a tour someone asked for, of four stops on one screen, is the
/// configuration that actually gets finished.
///
/// Tapping anywhere advances. That is the one simplification that removes
/// most of the difficulty: the scrim never has to pass a tap through to the
/// thing underneath, so the visible hole and the touchable hole can never
/// disagree.
class Spotlight with WidgetsBindingObserver {
  Spotlight._(this._stops, this._onDone);

  final List<SpotlightStop> _stops;
  final VoidCallback? _onDone;
  OverlayEntry? _entry;
  int _index = 0;
  bool _leaving = false;

  static Spotlight? _current;

  /// Starts a walkthrough, replacing any that is already running.
  static void run(
    BuildContext context,
    List<SpotlightStop> stops, {
    VoidCallback? onDone,
  }) {
    if (stops.isEmpty) return;
    _current?._dismiss();
    final tour = Spotlight._(stops, onDone);
    _current = tour;
    tour._show(context);
  }

  static bool get isRunning => _current != null;

  /// System back leaves the tour rather than the screen underneath it.
  ///
  /// A PopScope would be the obvious way and does nothing here: an overlay
  /// entry is not a route, so the Navigator never consults it and back pops
  /// whatever is beneath, leaving an orphaned scrim over a screen the user
  /// did not expect. Answering the pop at the binding is what actually
  /// intercepts it.
  @override
  Future<bool> didPopRoute() async {
    if (_entry == null || _leaving) return false;
    _dismiss();
    return true;
  }

  void _show(BuildContext context) {
    final overlay = Overlay.of(context, rootOverlay: true);
    WidgetsBinding.instance.addObserver(this);
    _stops[_index].onEnter?.call();
    _entry = OverlayEntry(
      builder: (overlayContext) => _SpotlightLayer(
        stop: _stops[_index],
        index: _index,
        total: _stops.length,
        onNext: _next,
        onSkip: _dismiss,
        leaving: _leaving,
        onLeft: _remove,
      ),
    );
    // After the frame, so a stop that switched tabs is measuring the tab it
    // actually landed on rather than the one it left.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_entry case final entry?) overlay.insert(entry);
    });
    // Nothing else may be asking for one: the first stop can be the tab the
    // app is already on.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _next() {
    if (_index >= _stops.length - 1) return _dismiss();
    _index++;
    _stops[_index].onEnter?.call();
    // One frame for the tab switch to lay out before the hole is measured.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _entry?.markNeedsBuild(),
    );
    _entry?.markNeedsBuild();
  }

  void _dismiss() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_current, this)) _current = null;
    // Over from here on: what is left on screen is only fading out, and
    // passes every touch through to the app.
    _entry?.markNeedsBuild();
    _onDone?.call();
  }

  void _remove() {
    _entry?.remove();
    _entry = null;
  }
}

/// The scrim and the card, travelling from one stop to the next.
///
/// The opening is what moves; the card only follows it. So the eye is carried
/// to the new place rather than having to go looking for it.
class _SpotlightLayer extends StatelessWidget {
  const _SpotlightLayer({
    required this.stop,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onSkip,
    required this.leaving,
    required this.onLeft,
  });

  final SpotlightStop stop;
  final int index;
  final int total;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final bool leaving;
  final VoidCallback onLeft;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hole = stop.rect?.call();
    // Put the card on the roomier side of the opening, and out of its way.
    final above = hole != null && hole.top > size.height - hole.bottom;

    return IgnorePointer(
      ignoring: leaving,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: leaving ? 0 : 1),
        duration: Motion.of(context, Motion.base),
        onEnd: () {
          if (leaving) onLeft();
        },
        builder: (context, shown, layer) =>
            Opacity(opacity: shown, child: layer),
        child: Material(
          type: MaterialType.transparency,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onNext,
            child: TweenAnimationBuilder<Rect?>(
              // A stop with nothing to point at closes the opening to a point
              // rather than leaving the last one open on the wrong thing.
              tween: RectTween(
                end:
                    hole ??
                    Offset(size.width / 2, size.height * .34 - 22) & Size.zero,
              ),
              duration: Motion.of(context, Motion.slow),
              curve: Motion.curve,
              child: _Card(
                stop: stop,
                index: index,
                total: total,
                onNext: onNext,
                onSkip: onSkip,
              ),
              builder: (context, open, card) => Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _ScrimPainter(open)),
                    ),
                  ),
                  Positioned(
                    left: SpendWiseTheme.gutter,
                    right: SpendWiseTheme.gutter,
                    top: above ? null : open!.bottom + 22,
                    bottom: above ? size.height - open!.top + 22 : null,
                    child: card!,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The scrim, with a rounded opening in it.
///
/// One path with an even-odd fill rather than a saveLayer and BlendMode.clear:
/// no offscreen layer per frame.
class _ScrimPainter extends CustomPainter with GroundAware {
  _ScrimPainter(this.hole);

  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRect(Offset.zero & size);
    if (hole case final rect? when !rect.isEmpty) {
      path
        ..addRRect(
          RRect.fromRectAndRadius(
            rect,
            Radius.circular(math.min(rect.shortestSide / 2, 28)),
          ),
        )
        ..fillType = PathFillType.evenOdd;
    }
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: .62));
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => groundMoved(old) || old.hole != hole;
}

class _Card extends StatelessWidget {
  const _Card({
    required this.stop,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onSkip,
  });

  final SpotlightStop stop;
  final int index;
  final int total;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(22, 20, 12, 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSize(
          duration: Motion.of(context, Motion.base),
          curve: Motion.curve,
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: const Interval(.4, 1),
            switchOutCurve: const Interval(.6, 1),
            layoutBuilder: (current, previous) => Stack(
              children: [
                for (final old in previous)
                  Positioned(left: 0, right: 0, top: 0, child: old),
                ?current,
              ],
            ),
            child: Padding(
              key: ValueKey(index),
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(stop.title, style: SpendWiseType.title),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: Text(stop.body, style: SpendWiseType.body),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: Eyebrow('${index + 1} of $total')),
            // Skip stays on every stop, not just the first.
            TextButton(
              onPressed: onSkip,
              style: TextButton.styleFrom(foregroundColor: SpendWiseColors.dim),
              child: const Text('Skip'),
            ),
            TextButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                onNext();
              },
              child: Text(index == total - 1 ? 'Done' : 'Next'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Asking for the walkthrough from somewhere that is not the shell.
///
/// The guide sits two routes above the tabs it wants to point at, so it
/// raises this instead of reaching down through the tree; the shell listens,
/// unwinds back to itself, and runs the tour.
final walkthroughRequested = ValueNotifier<int>(0);
