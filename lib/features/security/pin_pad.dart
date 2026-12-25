import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';

/// The PIN so far: a hollow disc for each digit, glazed as it is entered.
class PinDots extends StatelessWidget {
  const PinDots({
    super.key,
    required this.length,
    required this.filled,
    this.error = false,
    this.muted = false,
  });

  final int length;
  final int filled;
  final bool error;

  /// While the PIN is being checked: entered, but not yet answered.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    // A long PIN must not run off the edge of a narrow phone, so the discs
    // tighten rather than wrap.
    final long = length > 6;
    return AnimatedOpacity(
      opacity: muted ? .5 : 1,
      duration: Motion.of(context, Motion.quick),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var index = 0; index < length; index++)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: long ? 4 : 7),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: index < filled ? 1 : 0),
                duration: Motion.of(context, Motion.base),
                curve: Motion.curve,
                builder: (context, glaze, _) => CustomPaint(
                  size: Size(long ? 13 : 16, long ? 20 : 24),
                  painter: _PinDiscPainter(
                    glaze: glaze,
                    color: error ? SpendWiseColors.spend : SpendWiseColors.keep,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinDiscPainter extends CustomPainter with GroundAware {
  _PinDiscPainter({required this.glaze, required this.color});

  final double glaze;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawOval(
      (Offset.zero & size).deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = SpendWiseColors.dim.withValues(alpha: .7 * (1 - glaze)),
    );
    paintDisc(
      canvas,
      center: size.center(const Offset(1, 0)),
      radius: size.height / 2 * glaze,
      tilt: size.width / size.height,
      thickness: 2,
      color: color,
    );
  }

  @override
  bool shouldRepaint(_PinDiscPainter old) =>
      groundMoved(old) || old.glaze != glaze || old.color != color;
}

/// One entry in the bottom-left slot: biometrics, a cancel, or nothing.
class PinPadAction {
  const PinPadAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    this.leading,
    this.enabled = true,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final PinPadAction? leading;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
      ])
        Row(
          children: [
            for (final digit in row)
              _PadKey(
                enabled: enabled,
                onTap: () => onDigit(digit),
                child: Text(digit, style: _digitStyle),
              ),
          ],
        ),
      Row(
        children: [
          if (leading case final action?)
            _PadKey(
              enabled: enabled,
              onTap: action.onTap,
              semanticLabel: action.label,
              child: Icon(action.icon, size: 26, color: SpendWiseColors.keep),
            )
          else
            const _PadKey.blank(),
          _PadKey(
            enabled: enabled,
            onTap: () => onDigit('0'),
            child: Text('0', style: _digitStyle),
          ),
          _PadKey(
            enabled: enabled,
            onTap: onBackspace,
            semanticLabel: 'Delete',
            child: Icon(
              Icons.backspace_outlined,
              size: 21,
              color: SpendWiseColors.dim,
            ),
          ),
        ],
      ),
    ],
  );

  static TextStyle get _digitStyle => TextStyle(
    fontFamily: SpendWiseType.sans,
    fontSize: 28,
    fontWeight: FontWeight.w500,
    height: 1,
    color: SpendWiseColors.fg,
  );
}

class _PadKey extends StatelessWidget {
  const _PadKey({
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.semanticLabel,
  });

  const _PadKey.blank()
    : child = const SizedBox.shrink(),
      onTap = null,
      enabled = false,
      semanticLabel = null;

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: Pressable(
        // Answered by a haptic and a disc filling in as well as the press.
        onTap: enabled && onTap != null
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        borderRadius: BorderRadius.circular(36),
        child: AnimatedOpacity(
          opacity: enabled ? 1 : .35,
          duration: Motion.of(context, Motion.quick),
          child: SizedBox(height: 72, child: Center(child: child)),
        ),
      ),
    ),
  );
}

/// A brief left-right jolt, used only to answer a wrong PIN.
class ShakeBox extends StatelessWidget {
  const ShakeBox({super.key, required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, inner) {
      final t = animation.value;
      // Three decaying swings: enough to read as "no", short enough not to
      // delay the next attempt.
      final offset = t == 0 ? 0.0 : (1 - t) * 9 * math.sin(t * math.pi * 6);
      return Transform.translate(offset: Offset(offset, 0), child: inner);
    },
    child: child,
  );
}
