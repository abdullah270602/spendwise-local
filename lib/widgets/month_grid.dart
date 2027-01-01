import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/motion.dart';
import '../app/theme.dart';
import 'glaze_kit.dart';

/// The months of one year, and arrows or a swipe to the years either side. A
/// month with nothing recorded before it, or still to come, is there to be seen
/// and cannot be chosen.
class MonthGrid extends StatefulWidget {
  const MonthGrid({
    super.key,
    required this.current,
    required this.first,
    required this.onPick,
    this.opensOn,
  });

  final DateTime? current;
  final DateTime first;
  final ValueChanged<DateTime> onPick;

  /// A day in the year it opens on, where that is not [current]'s.
  final DateTime? opensOn;

  @override
  State<MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<MonthGrid> {
  final now = DateTime.now();
  late final from = DateTime(widget.first.year, widget.first.month);
  late int year = (widget.opensOn ?? widget.current ?? now).year.clamp(
    from.year,
    now.year,
  );

  /// Which way the last turn went: on, or back.
  int _way = 1;

  void _turn(int way) {
    if (year + way < from.year || year + way > now.year) return;
    setState(() {
      _way = way;
      year += way;
    });
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragEnd: (drag) {
      final speed = drag.primaryVelocity ?? 0;
      if (speed.abs() > 200) _turn(speed < 0 ? 1 : -1);
    },
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text('$year', style: SpendWiseType.title),
              ),
            ),
            StepArrow(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Year before',
              onPressed: year > from.year ? () => _turn(-1) : null,
            ),
            // Lined up with the edge of everything under it.
            Transform.translate(
              offset: const Offset(13, 0),
              child: StepArrow(
                icon: Icons.chevron_right_rounded,
                tooltip: 'Year after',
                onPressed: year < now.year ? () => _turn(1) : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRect(
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.curve,
            switchOutCurve: Motion.curve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  // The one leaving goes out the other side.
                  begin: Offset(
                    (child.key == ValueKey(year) ? .12 : -.12) * _way,
                    0,
                  ),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: Column(
              key: ValueKey(year),
              children: [
                for (var row = 0; row < 3; row++)
                  Row(
                    children: [
                      for (var column = 1; column <= 4; column++)
                        Expanded(
                          child: _month(DateTime(year, row * 4 + column)),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _month(DateTime month) => MonthCell(
    label: DateFormat('MMM').format(month),
    selected: month == widget.current,
    onTap: month.isBefore(from) || month.isAfter(now)
        ? null
        : () => widget.onPick(month),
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
