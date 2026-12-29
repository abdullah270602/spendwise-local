import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Something that gives a little under the thumb.
///
/// The only press feedback in the app. It is an [InkWell] underneath, so
/// focus, keyboard activation and semantics come from the framework.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.borderRadius = SpendWiseRadius.control,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _down ? .97 : 1,
    duration: Motion.of(context, Motion.quick),
    curve: Curves.easeOut,
    child: InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      borderRadius: widget.borderRadius,
      onHighlightChanged: (down) => setState(() => _down = down),
      child: widget.child,
    ),
  );
}

/// One glazed disc, turned slightly away: the app's unit of money.
///
/// [share] is 0..1 and is drawn by area, so a disc twice as wide stands for
/// four times as much. It never vanishes: the smallest is still a disc.
class Disc extends StatelessWidget {
  const Disc({super.key, required this.color, this.share = 1, this.size = 30});

  final Color color;
  final double share;

  /// The box it sits in, so a column of them shares one axis.
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: math.sqrt(share.clamp(0.0, 1.0))),
    duration: Motion.of(context, Motion.slow),
    curve: Motion.curve,
    builder: (context, scale, _) => CustomPaint(
      size: Size.square(size),
      painter: _DiscPainter(color, .28 + .72 * scale),
    ),
  );
}

class _DiscPainter extends CustomPainter with GroundAware {
  _DiscPainter(this.color, this.scale);

  final Color color;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) => paintDisc(
    canvas,
    center: size.center(Offset.zero),
    radius: size.height / 2 * scale,
    tilt: .5,
    thickness: 2.5,
    color: color,
  );

  @override
  bool shouldRepaint(_DiscPainter old) =>
      groundMoved(old) || old.color != color || old.scale != scale;
}

/// Draws one disc: its edge, its face, and the light along its rim.
///
/// [tilt] is how much of the face is showing, 0 edge-on to 1 flat. Every disc
/// in the app comes through here, which is why they look like one material.
void paintDisc(
  Canvas canvas, {
  required Offset center,
  required double radius,
  required double tilt,
  required double thickness,
  required Color color,
  double light = 0,
}) {
  if (radius <= 0) return;
  final face = Rect.fromCenter(
    center: center,
    width: radius * 2 * tilt,
    height: radius * 2,
  );
  final back = face.shift(Offset(-thickness, 0));
  final shade = Color.lerp(color, Colors.black, .34)!;
  final body = Paint()..color = shade;
  canvas
    ..drawOval(back, body)
    ..drawRect(
      Rect.fromLTRB(back.center.dx, back.top, face.center.dx, back.bottom),
      body,
    )
    ..drawOval(
      face,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(color, Colors.white, .16 + .3 * light)!,
            color,
            Color.lerp(color, Colors.black, .14)!,
          ],
          stops: const [0, .45, 1],
        ).createShader(face),
    )
    ..drawOval(
      face.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Color.lerp(
          color,
          Colors.white,
          .42 + .4 * light,
        )!.withValues(alpha: .75),
    );
}

/// A group of rows, told apart from the ground by its fill alone.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: SpendWiseColors.surfaceRaised,
    borderRadius: SpendWiseRadius.panel,
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// The way into Review, present only while something is waiting there.
///
/// It counts decisions, not alerts, and it leaves when they are answered. A
/// tab that is empty on most days is a tab that teaches people to ignore it.
class ReviewChip extends StatelessWidget {
  const ReviewChip({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.base),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween(begin: .9, end: 1.0).animate(animation),
        child: child,
      ),
    ),
    child: count == 0
        ? const SizedBox.shrink()
        : Semantics(
            button: true,
            label: count == 1
                ? 'Review, 1 decision waiting'
                : 'Review, $count decisions waiting',
            onTap: onTap,
            child: ExcludeSemantics(
              child: Pressable(
                onTap: onTap,
                borderRadius: BorderRadius.circular(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: ShapeDecoration(
                        // On paper a tint darkens, and the words in it are the
                        // same colour: a thinner one, on white, keeps them read.
                        color: SpendWiseColors.ground.isLight
                            ? Color.alphaBlend(
                                SpendWiseColors.spend.withValues(alpha: .08),
                                SpendWiseColors.surfaceRaised,
                              )
                            : SpendWiseColors.spend.withValues(alpha: .14),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        '$count to review',
                        maxLines: 1,
                        style: SpendWiseType.eyebrow.copyWith(
                          color: SpendWiseColors.spend,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
  );
}
