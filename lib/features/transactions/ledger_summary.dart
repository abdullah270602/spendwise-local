import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';

/// The answer above the list: what can be spent now, how the month got there,
/// and what came in against what went out.
///
/// Dragging along the line turns the figure into that evening's.
class LedgerSummary extends StatefulWidget {
  const LedgerSummary({
    super.key,
    required this.balance,
    required this.moneyIn,
    required this.moneyOut,
    this.month,
    this.points = const [],
    this.review,
  });

  final int balance;
  final int moneyIn;
  final int moneyOut;

  /// The month [points] belongs to, when there is a line to draw.
  final DateTime? month;

  /// Balance at the end of each day of [month], oldest first.
  final List<int> points;
  final Widget? review;

  @override
  State<LedgerSummary> createState() => _LedgerSummaryState();
}

class _LedgerSummaryState extends State<LedgerSummary> {
  int? _day;

  @override
  Widget build(BuildContext context) {
    final held = _day;
    final month = widget.month;
    String evening(int day) =>
        DateFormat('EEE d MMM')
            .format(DateTime(month!.year, month.month, day + 1));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        14,
        SpendWiseTheme.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Eyebrow(
                      held == null
                          ? 'Balance now'
                          : 'Balance, ${evening(held)}',
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AnimatedMinor(
                        held == null ? widget.balance : widget.points[held],
                        duration: held == null
                            ? const Duration(milliseconds: 800)
                            : Motion.quick,
                        style: SpendWiseType.figure,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.review != null)
                Flexible(
                  flex: 0,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: widget.review!,
                  ),
                ),
            ],
          ),
          if (month != null && widget.points.isNotEmpty) ...[
            const SizedBox(height: 14),
            LedgerTrace(
              points: widget.points,
              month: month,
              held: held,
              onDay: (day) => setState(() => _day = day),
              describe: (day) =>
                  '${evening(day)}, ${formatMinor(widget.points[day])}',
            ),
          ],
          if (widget.moneyIn != 0 || widget.moneyOut != 0) ...[
            const SizedBox(height: 14),
            LedgerFlows(moneyIn: widget.moneyIn, moneyOut: widget.moneyOut),
          ],
        ],
      ),
    );
  }
}

/// What came in and went out across the entries listed below it.
///
/// Counts debt movements, unlike the figures on Home and Insights: this heads
/// a list of what moved, and a total that left some of those rows out could
/// not be reconciled against them.
class LedgerFlows extends StatelessWidget {
  const LedgerFlows({super.key, required this.moneyIn, required this.moneyOut});

  final int moneyIn;
  final int moneyOut;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 22,
    runSpacing: 2,
    children: [
      for (final (word, minor, color) in [
        ('In', moneyIn, SpendWiseColors.keep),
        ('Out', moneyOut, SpendWiseColors.fg),
      ])
        // Nothing in one direction is not worth a line saying so.
        if (minor != 0)
          Text.rich(
            TextSpan(
              text: '$word  ',
              style: SpendWiseType.eyebrow,
              children: [
                TextSpan(
                  text: formatMinor(minor),
                  style: SpendWiseType.rowStrong.copyWith(color: color),
                ),
              ],
            ),
          ),
    ],
  );
}

/// The month's balance as one line, with a disc riding on it.
///
/// Drawn as steps, because money lands and leaves; it does not drift. Days
/// still to come are the bare rod, as they are on Home.
class LedgerTrace extends StatefulWidget {
  const LedgerTrace({
    super.key,
    required this.points,
    required this.month,
    required this.held,
    required this.onDay,
    required this.describe,
  });

  final List<int> points;
  final DateTime month;
  final int? held;
  final ValueChanged<int?> onDay;
  final String Function(int day) describe;

  @override
  State<LedgerTrace> createState() => _LedgerTraceState();
}

class _LedgerTraceState extends State<LedgerTrace> {
  static const _height = 58.0;

  /// The last day that has happened.
  int get _last {
    final now = DateTime.now();
    final current =
        widget.month.year == now.year && widget.month.month == now.month;
    return current ? now.day - 1 : widget.points.length - 1;
  }

  int _dayAt(double dx, double width) =>
      (dx / width * (widget.points.length - 1)).round().clamp(0, _last);

  void _hold(int? day) {
    if (day == widget.held) return;
    if (day != null) HapticFeedback.selectionClick();
    widget.onDay(day);
  }

  /// A step for a screen reader: past the last day is back to now.
  void _step(int by) {
    final next = (widget.held ?? _last) + by;
    if (next < 0) return;
    widget.onDay(next >= _last ? null : next);
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.held ?? _last;
    return Semantics(
      slider: true,
      label: 'Balance through ${DateFormat('MMMM').format(widget.month)}',
      value: widget.describe(shown),
      increasedValue: widget.describe(math.min(_last, shown + 1)),
      decreasedValue: widget.describe(math.max(0, shown - 1)),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: LayoutBuilder(
        builder: (context, space) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) =>
              _hold(_dayAt(d.localPosition.dx, space.maxWidth)),
          onHorizontalDragUpdate: (d) =>
              _hold(_dayAt(d.localPosition.dx, space.maxWidth)),
          onHorizontalDragEnd: (_) => _hold(null),
          onHorizontalDragCancel: () => _hold(null),
          // A tap holds a day so it can be read; tapping it again lets go.
          onTapUp: (d) {
            final day = _dayAt(d.localPosition.dx, space.maxWidth);
            _hold(day == widget.held ? null : day);
          },
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: shown.toDouble()),
            duration: Motion.of(context, Motion.quick),
            curve: Curves.easeOut,
            builder: (context, at, _) => CustomPaint(
              size: Size(space.maxWidth, _height),
              painter: _TracePainter(widget.points, _last, at),
            ),
          ),
        ),
      ),
    );
  }
}

class _TracePainter extends CustomPainter with GroundAware {
  _TracePainter(this.points, this.last, this.at);

  final List<int> points;
  final int last;
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = points.reduce(math.min);
    final hi = points.reduce(math.max);
    final top = 10.0, bottom = size.height - 10;
    double x(num day) => size.width * day / math.max(1, points.length - 1);
    double y(int day) => hi == lo
        ? size.height / 2
        : bottom - (points[day] - lo) / (hi - lo) * (bottom - top);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (last < points.length - 1) {
      canvas.drawLine(
        Offset(x(last), y(last)),
        Offset(x(points.length - 1), y(last)),
        line..color = SpendWiseColors.edge,
      );
    }
    final path = Path()..moveTo(x(0), y(0));
    for (var day = 1; day <= last; day++) {
      path
        ..lineTo(x(day), y(day - 1))
        ..lineTo(x(day), y(day));
    }
    canvas.drawPath(path, line..color = SpendWiseColors.keep);

    final from = at.floor().clamp(0, last), to = at.ceil().clamp(0, last);
    paintDisc(
      canvas,
      center: Offset(x(at), y(from) + (y(to) - y(from)) * (at - from)),
      radius: 9,
      tilt: .5,
      thickness: 2.5,
      color: SpendWiseColors.keep,
      light: .4,
    );
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      groundMoved(old) ||
      old.points != points ||
      old.last != last ||
      old.at != at;
}
