import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/theme.dart';
import 'glaze_kit.dart';
import 'shape_kit.dart';

/// Every month there is anything in, a year at a time, the newest year first.
/// A month with nothing recorded before it, or still to come, is there to be
/// seen and cannot be chosen.
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.current,
    required this.first,
    required this.onPick,
  });

  final DateTime? current;
  final DateTime first;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = DateTime(first.year, first.month);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var year = now.year; year >= first.year; year--) ...[
          if (year != now.year) const SizedBox(height: 18),
          Eyebrow('$year'),
          const SizedBox(height: 6),
          for (var row = 0; row < 3; row++)
            Row(
              children: [
                for (var column = 1; column <= 4; column++)
                  Expanded(
                    child: _month(DateTime(year, row * 4 + column), from, now),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _month(DateTime month, DateTime from, DateTime now) => MonthCell(
    label: DateFormat('MMM').format(month),
    selected: month == current,
    onTap: month.isBefore(from) || month.isAfter(now)
        ? null
        : () => onPick(month),
  );
}

/// One of them. Nothing to tap where [onTap] is null.
class MonthCell extends StatelessWidget {
  const MonthCell({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Whether it has a ground of its own while it is not the one chosen.
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: selected,
    child: Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: SpendWiseColors.fg.withValues(
            alpha: selected
                ? 1
                : filled
                ? .06
                : 0,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: SpendWiseType.row.copyWith(
              color: selected
                  ? SpendWiseColors.bg
                  : onTap != null
                  ? SpendWiseColors.fg
                  : SpendWiseColors.edge,
            ),
          ),
        ),
      ),
    ),
  );
}

/// An icon at the head of a page, packed beside others of its kind.
class StepArrow extends StatelessWidget {
  const StepArrow({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    // Packed side by side, where a small target costs the wrong month.
    constraints: const BoxConstraints(
      minWidth: kMinInteractiveDimension,
      minHeight: kMinInteractiveDimension,
    ),
    icon: Icon(
      icon,
      size: 21,
      // The month after this one is not there to be stepped to. Its place is
      // kept, so that the arrow before it never moves under the thumb.
      color: onPressed == null
          ? Colors.transparent
          : active
          ? SpendWiseColors.fg
          : SpendWiseColors.dim,
    ),
  );
}
