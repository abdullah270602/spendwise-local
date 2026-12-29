import 'package:flutter/material.dart';

import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';

/// Room for [child] that opens when there is one and closes when there is not.
///
/// The old child stays on screen while it closes, so an answered question
/// folds away rather than vanishing and leaving a gap to shrink.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child});

  final Widget? child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    value: widget.child == null ? 0 : 1,
  );
  late final _curved = CurvedAnimation(
    parent: _open,
    curve: Motion.curve,
    reverseCurve: Curves.easeInOutCubic,
  );
  late Widget? _shown = widget.child;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _open.duration = Motion.of(context, Motion.base);
  }

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (widget.child != null) {
      _shown = widget.child;
      _open.forward();
    } else if (old.child != null) {
      _open.reverse().whenComplete(() {
        if (mounted && widget.child == null) setState(() => _shown = null);
      });
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _shown == null
      ? const SizedBox(width: double.infinity)
      : SizeTransition(
          sizeFactor: _curved,
          alignment: Alignment.topCenter,
          child: FadeTransition(
            opacity: _open,
            child: IgnorePointer(ignoring: widget.child == null, child: _shown),
          ),
        );
}

/// One line that opens. Nothing under it exists until it is asked for.
class Disclosure extends StatefulWidget {
  const Disclosure({
    super.key,
    required this.title,
    required this.child,
    this.sub,
  });

  final String title;
  final String? sub;
  final Widget child;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        button: true,
        expanded: _open,
        child: Pressable(
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: SpendWiseType.row),
                        if (widget.sub case final sub?) ...[
                          const SizedBox(height: 2),
                          Text(sub, style: SpendWiseType.meta),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.curve,
                    child: const ChangeMark(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      Reveal(
        child: _open
            ? Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 16),
                child: widget.child,
              )
            : null,
      ),
    ],
  );
}

/// The one mark that says a value can be changed by touching it, the same one
/// Home puts beside its period.
class ChangeMark extends StatelessWidget {
  const ChangeMark({super.key});

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.expand_more_rounded, size: 18, color: SpendWiseColors.dim);
}

/// A value that is its own control.
class Changeable extends StatelessWidget {
  const Changeable({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.alignment = Alignment.centerLeft,
    this.marks = kAlwaysCompleteAnimation,
  });

  /// How plainly the mark beside it is there.
  final Animation<double> marks;

  /// What a screen reader is told touching it does.
  final String label;

  /// Null where this fact is not one that can be changed here.
  final VoidCallback? onTap;
  final Widget child;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final value = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Align(
        alignment: alignment,
        widthFactor: 1,
        heightFactor: 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            if (onTap != null) ...[
              const SizedBox(width: 3),
              FadeTransition(opacity: marks, child: const ChangeMark()),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return value;
    return Semantics(
      button: true,
      hint: label,
      child: Pressable(onTap: onTap, child: value),
    );
  }
}

/// Words that give way to other words in the same place.
class TurningText extends StatelessWidget {
  const TurningText(
    this.text, {
    super.key,
    required this.style,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.base),
    switchInCurve: Motion.curve,
    switchOutCurve: const Threshold(1),
    layoutBuilder: (current, previous) => Stack(
      alignment: alignment,
      children: [
        for (final gone in previous) Positioned.fill(child: gone),
        ?current,
      ],
    ),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .5),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: Text(
      text,
      semanticsLabel: spoken(text),
      key: ValueKey(text),
      textAlign: alignment == Alignment.centerRight
          ? TextAlign.right
          : TextAlign.left,
      style: style,
    ),
  );
}
