import 'package:flutter/material.dart';

import '../app/money_words.dart';
import '../app/motion.dart';
import '../core/currency.dart';
import 'shape_kit.dart';

/// Whether the type is large enough that a label and its control each need a
/// line of their own.
bool typeStacks(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

/// One of the three currencies an account can be kept in, or [among] them.
class CurrencyToggle extends StatelessWidget {
  const CurrencyToggle({
    super.key,
    required this.selected,
    required this.onSelected,
    this.among = ledgerCurrencies,
    this.wide = false,
  });

  final String selected;
  final ValueChanged<String> onSelected;
  final List<String> among;
  final bool wide;

  @override
  Widget build(BuildContext context) => ViewToggle(
    options: among,
    spoken: [for (final code in among) currencyName(code)],
    selected: among.indexOf(selected),
    onSelected: (i) => onSelected(among[i]),
    wide: wide,
  );
}

/// The row that says what an account is kept in. It stands over the balance,
/// because the balance is what it changes the meaning of.
class CurrencyField extends StatelessWidget {
  const CurrencyField({
    super.key,
    required this.currency,
    required this.onChanged,
  });

  final String currency;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const label = Eyebrow('Currency');
    final stacked = typeStacks(context);
    final toggle = CurrencyToggle(
      selected: currency,
      onSelected: onChanged,
      wide: stacked,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [label, toggle],
            )
          : Row(
              children: [
                const Expanded(child: label),
                toggle,
              ],
            ),
    );
  }
}

/// What it shows, crossfaded whenever [turn] changes: the old is gone by half
/// way and the new comes up into its place.
///
/// For figures going from one currency to another. No amount of one is on the
/// way to an amount of the other, so nothing counts and nothing is seen
/// through anything else.
class Turning extends StatelessWidget {
  const Turning({
    super.key,
    required this.turn,
    required this.child,
    this.rise = 5,
    this.snug = false,
  });

  final Object turn;
  final Widget child;
  final double rise;

  /// No wider than what it holds, for something drawn round that.
  final bool snug;

  static const _second = Interval(.5, 1);

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.base),
    // As wide as there is room for, so that what is going keeps the size it
    // had, however short its replacement is.
    layoutBuilder: (child, before) => Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        // Gone is gone, and never in the way of what replaces it.
        for (final gone in before)
          Positioned(
            left: 0,
            right: snug ? null : 0,
            top: 0,
            bottom: snug ? 0 : null,
            child: IgnorePointer(child: ExcludeSemantics(child: gone)),
          ),
        ?child,
      ],
    ),
    transitionBuilder: (child, t) => AnimatedBuilder(
      animation: t,
      builder: (context, child) => Opacity(
        opacity: _second.transform(t.value),
        child: Transform.translate(
          offset: Offset(
            0,
            t.status == AnimationStatus.reverse ? 0 : rise * (1 - t.value),
          ),
          child: child,
        ),
      ),
      child: child,
    ),
    child: SizedBox(
      key: ValueKey(turn),
      width: snug ? null : double.infinity,
      child: child,
    ),
  );
}

/// A list [Turning] into one of another length. What is under it follows at the
/// same pace, and the rows that are going go under that edge rather than
/// through what comes up to them.
class TurningList extends StatelessWidget {
  const TurningList({super.key, required this.turn, required this.child});

  final Object turn;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Growing(
      child: Turning(turn: turn, child: child),
    ),
  );
}

/// Its room, following [child] from one size to the next. An [AnimatedSize]
/// that takes no time restarts itself while it is being laid out, so where
/// nothing is to move there is none.
class Growing extends StatelessWidget {
  const Growing({
    super.key,
    required this.child,
    this.alignment = Alignment.topLeft,
  });

  final Widget child;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : AnimatedSize(
          duration: Motion.base,
          curve: Motion.curve,
          alignment: alignment,
          child: child,
        );
}
