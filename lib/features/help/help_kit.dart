import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';

/// The small vocabulary every help page is built from.
///
/// The examples are live widgets rather than screenshots. A screenshot is out
/// of date the day the screen changes, ignores the palette the reader picked,
/// and weighs something; the real component is always current by construction.

class HelpProse extends StatelessWidget {
  const HelpProse(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Text(text, style: SpendWiseType.body),
  );
}

/// A part of the page, and never larger than the name of the page itself. The
/// space over it is what a fast thumb finds it by.
class HelpHeading extends StatelessWidget {
  const HelpHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Semantics(
      header: true,
      child: Text(text, style: SpendWiseType.lead),
    ),
  );
}

/// A thing to do, in order. Numbered because the order is real.
class HelpStep extends StatelessWidget {
  const HelpStep({
    super.key,
    required this.index,
    required this.title,
    required this.detail,
  });

  final int index;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 26),
          child: Text(
            '$index',
            style: SpendWiseType.row.copyWith(color: SpendWiseColors.dim),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: SpendWiseType.row),
              const SizedBox(height: 2),
              Text(detail, style: SpendWiseType.body),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A live piece of the app, captioned underneath, so the eye meets the thing
/// before the words. [framed] is off for pieces that bring their own panel.
class HelpExample extends StatelessWidget {
  const HelpExample({
    super.key,
    required this.child,
    this.caption,
    this.framed = true,
  });

  final Widget child;
  final String? caption;
  final bool framed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (framed)
          Panel(
            child: SizedBox(width: double.infinity, child: child),
          )
        else
          child,
        if (caption case final text?) ...[
          const SizedBox(height: 10),
          Text(text, style: SpendWiseType.meta),
        ],
      ],
    ),
  );
}

/// Two things side by side, where the difference is the lesson.
class HelpContrast extends StatelessWidget {
  const HelpContrast({
    super.key,
    required this.leftLabel,
    required this.left,
    required this.rightLabel,
    required this.right,
  });

  final String leftLabel;
  final String left;
  final String rightLabel;
  final String right;

  @override
  Widget build(BuildContext context) {
    final sides = [
      for (final (label, text) in [(leftLabel, left), (rightLabel, right)])
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: SpendWiseType.row),
            const SizedBox(height: 4),
            Text(text, style: SpendWiseType.body),
          ],
        ),
    ];
    // Side by side only while a column still holds a few words to a line.
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    return HelpExample(
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [sides.first, const SizedBox(height: 18), sides.last],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: sides.first),
                const SizedBox(width: 20),
                Expanded(child: sides.last),
              ],
            ),
    );
  }
}

/// Where in the app something lives, so the reader can go and do it rather
/// than only understand it.
class HelpWhere extends StatelessWidget {
  const HelpWhere(this.path, {super.key});

  final String path;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Eyebrow(path, color: SpendWiseColors.keep),
  );
}
