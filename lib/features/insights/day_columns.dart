import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/shape_kit.dart';
import '../dashboard/dashboard_screen.dart' show dayName;
import 'spending_analytics.dart';

/// When the money went: one glazed column per bucket on one baseline, as tall
/// as what was spent.
///
/// A quiet day keeps its place as a dot, and so does a day still to come, so
/// the row is always the whole period. Dragging along it reads a day out;
/// letting go returns.
class DayColumns extends StatefulWidget {
  const DayColumns({
    super.key,
    required this.analytics,
    this.height = 132,
    this.held,
    this.onHold,
  });

  final SpendingAnalytics analytics;
  final double height;

  /// The bucket being read, or null for the period as it stands.
  final int? held;

  /// Leaving it out makes this a picture, which is what the previews want.
  final ValueChanged<int?>? onHold;

  @override
  State<DayColumns> createState() => _DayColumnsState();
}

/// The bucket in words: "Tue 9 Dec", "March 2026", "2024".
String bucketName(AnalyticsResolution resolution, DateTime start) =>
    switch (resolution) {
      AnalyticsResolution.thisWeek ||
      AnalyticsResolution.thisMonth => dayName(start),
      AnalyticsResolution.months =>
        '${dayName(start).split(' ').last} ${start.year}',
      AnalyticsResolution.years => '${start.year}',
    };

class _DayColumnsState extends State<DayColumns> with TickerProviderStateMixin {
  late final _travel = AnimationController(vsync: this, duration: Motion.slow);
  late final _hold = AnimationController(
    vsync: this,
    duration: Motion.base,
    reverseDuration: Motion.base,
  );
  late List<_Column> _to = _columns(widget.analytics);

  /// They rise from the baseline the first time.
  late List<_Column> _from = [for (final column in _to) column.flat];

  /// Kept after letting go, so the others return around the same day.
  int _focus = 0;
  bool _slotsMoved = false;
  bool _started = false;

  int get _count => widget.analytics.buckets.length;

  /// Newest first. Two periods have different numbers of days, and today is
  /// the one they share, so that is the end they are matched from.
  static List<_Column> _columns(SpendingAnalytics analytics) {
    final buckets = analytics.buckets;
    final peak = buckets.fold(1, (m, b) => math.max(m, b.spendingMinor));
    final pitch = 1 / analytics.slots;
    return [
      for (var i = buckets.length - 1; i >= 0; i--)
        _Column(
          x: (i + .5) * pitch,
          pitch: pitch,
          tall: buckets[i].spendingMinor / peak,
          spent: buckets[i].spendingMinor > 0 ? 1 : 0,
        ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _run();
  }

  void _run() =>
      Motion.reduced(context) ? _travel.value = 1 : _travel.forward(from: 0);

  @override
  void didUpdateWidget(DayColumns old) {
    super.didUpdateWidget(old);
    if (widget.held case final held?) _focus = held;
    if ((old.held == null) != (widget.held == null)) {
      final target = widget.held == null ? 0.0 : 1.0;
      Motion.reduced(context)
          ? _hold.value = target
          : _hold.animateTo(target, curve: Curves.easeOut);
    }
    final next = _columns(widget.analytics);
    _slotsMoved = old.analytics.slots != widget.analytics.slots;
    if (_same(next, _to)) return;
    // From wherever they are now, not from where they were last at rest.
    _from = _blend();
    _to = next;
    _run();
  }

  static bool _same(List<_Column> a, List<_Column> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].x != b[i].x || a[i].tall != b[i].tall) return false;
    }
    return true;
  }

  List<_Column> _blend() {
    final t = Motion.curve.transform(_travel.value);
    return [
      for (var i = 0; i < math.max(_from.length, _to.length); i++)
        // A day only one of them has comes out of, or folds into, the far end.
        if (t < 1 || i < _to.length)
          _Column.lerp(
            i < _from.length ? _from[i] : _from.last.gone,
            i < _to.length ? _to[i] : _to.last.gone,
            t,
          ),
    ];
  }

  @override
  void dispose() {
    _travel.dispose();
    _hold.dispose();
    super.dispose();
  }

  void _touch(double dx, double width) {
    final at = (dx / width * widget.analytics.slots).floor();
    final next = at.clamp(0, _count - 1);
    if (next == widget.held) return;
    HapticFeedback.selectionClick();
    widget.onHold!(next);
  }

  /// A step for a screen reader: past the last bucket is back to the period.
  void _step(int by) {
    final next = (widget.held ?? _count) + by;
    if (next < 0) return;
    widget.onHold!(next >= _count ? null : next);
  }

  String _describe(int index) {
    if (index >= _count) {
      return 'All of it, ${formatMinor(widget.analytics.totalSpendingMinor, cents: false)} spent';
    }
    final bucket = widget.analytics.buckets[math.max(0, index)];
    return '${bucketName(widget.analytics.resolution, bucket.start)}, '
        '${formatMinor(bucket.spendingMinor, cents: false)} spent';
  }

  @override
  Widget build(BuildContext context) {
    final analytics = widget.analytics;
    final scaler = MediaQuery.textScalerOf(context);
    final label = SpendWiseType.metaTight;
    // With nothing spent there is nothing to stand up, only days to mark.
    final reach = analytics.buckets.any((b) => b.spendingMinor > 0)
        ? widget.height
        : 12.0;
    final drawing = TweenAnimationBuilder<double>(
      tween: Tween(end: reach),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (context, reach, _) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_travel, _hold]),
          builder: (context, _) => CustomPaint(
            size: Size(
              double.infinity,
              reach + 8 + scaler.scale(label.fontSize!) * 1.4,
            ),
            painter: _ColumnsPainter(
              columns: _blend(),
              slots: analytics.slots,
              passed: _count,
              ahead: _slotsMoved ? _travel.value : 1,
              focus: _count - 1 - _focus,
              hold: _hold.value,
              reach: reach,
              first: switch (analytics.resolution) {
                AnalyticsResolution.thisWeek || AnalyticsResolution.thisMonth =>
                  dayName(analytics.buckets.first.start),
                final other => bucketName(other, analytics.buckets.first.start),
              },
              last: switch (analytics.resolution) {
                AnalyticsResolution.thisWeek ||
                AnalyticsResolution.thisMonth => 'Today',
                AnalyticsResolution.months => 'This month',
                AnalyticsResolution.years => 'This year',
              },
              label: label,
              scaler: scaler,
            ),
          ),
        ),
      ),
    );
    if (widget.onHold == null) return ExcludeSemantics(child: drawing);

    final shown = widget.held ?? _count;
    return Semantics(
      slider: true,
      value: _describe(shown),
      increasedValue: _describe(math.min(_count, shown + 1)),
      decreasedValue: _describe(shown - 1),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: LayoutBuilder(
        builder: (context, space) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) =>
              _touch(d.localPosition.dx, space.maxWidth),
          onHorizontalDragUpdate: (d) =>
              _touch(d.localPosition.dx, space.maxWidth),
          onHorizontalDragEnd: (_) => widget.onHold!(null),
          // A tap holds a day so it can be read; tapping it again lets go.
          onTapUp: (d) {
            final before = widget.held;
            final at = (d.localPosition.dx / space.maxWidth * analytics.slots)
                .floor()
                .clamp(0, _count - 1);
            if (before == at) return widget.onHold!(null);
            _touch(d.localPosition.dx, space.maxWidth);
          },
          child: drawing,
        ),
      ),
    );
  }
}

/// One bucket, in fractions of the row it stands in.
class _Column {
  const _Column({
    required this.x,
    required this.pitch,
    required this.tall,
    required this.spent,
    this.there = 1,
  });

  final double x;
  final double pitch;
  final double tall;

  /// 1 for a column, 0 for a quiet day's dot, and between while it changes.
  final double spent;

  /// 0 when this bucket is not in the period at all.
  final double there;

  _Column get flat => _Column(x: x, pitch: pitch, tall: 0, spent: spent);
  _Column get gone =>
      _Column(x: x, pitch: pitch, tall: 0, spent: spent, there: 0);

  static _Column lerp(_Column a, _Column b, double t) {
    double mix(double from, double to) => from + (to - from) * t;
    return _Column(
      x: mix(a.x, b.x),
      pitch: mix(a.pitch, b.pitch),
      tall: mix(a.tall, b.tall),
      spent: mix(a.spent, b.spent),
      there: mix(a.there, b.there),
    );
  }
}

class _ColumnsPainter extends CustomPainter with GroundAware {
  _ColumnsPainter({
    required this.columns,
    required this.slots,
    required this.passed,
    required this.ahead,
    required this.focus,
    required this.hold,
    required this.reach,
    required this.first,
    required this.last,
    required this.label,
    required this.scaler,
  });

  final List<_Column> columns;
  final int slots;

  /// Slots already reached, and how far the ones still to come have faded in.
  final int passed;
  final double ahead;

  /// Counted from today, like [columns].
  final int focus;
  final double hold;
  final double reach;
  final String first;
  final String last;
  final TextStyle label;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint();
    // Days still to come.
    final pitch = size.width / slots;
    for (var i = passed; i < slots; i++) {
      canvas.drawCircle(
        Offset((i + .5) * pitch, reach - 2),
        math.min(1.5, pitch * .3),
        dot
          ..color = SpendWiseColors.edge.withValues(
            alpha: SpendWiseColors.edge.a * ahead,
          ),
      );
    }

    // Oldest first, so today lies over whatever is travelling past it.
    for (var i = columns.length - 1; i >= 0; i--) {
      final column = columns[i];
      final wide = (column.pitch * size.width * .6).clamp(1.5, 20.0);
      final center = column.x * size.width;
      final rest = i == 0 ? 1.0 : .7;
      final presence =
          (i == focus ? rest + (1 - rest) * hold : rest * (1 - .6 * hold)) *
          column.there;
      if (column.spent < 1) {
        canvas.drawCircle(
          Offset(center, reach - 2),
          math.min(2, wide / 2),
          dot
            ..color = SpendWiseColors.dim.withValues(
              alpha: presence * (1 - column.spent),
            ),
        );
      }
      if (column.spent <= 0) continue;
      // The smallest amount is still a whole disc.
      final height = math.max(wide, column.tall * reach);
      _paintColumn(
        canvas,
        Rect.fromLTWH(center - wide / 2, reach - height, wide, height),
        // Blended rather than faded, or the shaded edge shows through.
        Color.lerp(SpendWiseColors.bg, SpendWiseColors.spend, presence)!,
        column.spent * column.there,
        presence,
      );
    }

    _paintLabels(canvas, size);
  }

  /// The disc of `paintDisc` drawn up into a column: a shaded edge to the
  /// left, a face lit from above, and the light along its rim.
  static void _paintColumn(
    Canvas canvas,
    Rect face,
    Color color,
    double alpha,
    double presence,
  ) {
    final edge = math.min(2.0, face.width * .2);
    final body = RRect.fromRectAndRadius(face, Radius.circular(face.width / 2));
    Color tint(Color to, double by) =>
        Color.lerp(color, to, by)!.withValues(alpha: alpha);
    canvas
      ..drawRRect(
        body.shift(Offset(-edge, 0)),
        Paint()..color = tint(Colors.black, .34),
      )
      ..drawRRect(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              tint(Colors.white, .16),
              tint(color, 0),
              tint(Colors.black, .14),
            ],
            stops: const [0, .45, 1],
          ).createShader(face),
      );
    if (face.width < 5) return;
    canvas.drawRRect(
      body.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = tint(
          Colors.white,
          .42,
        ).withValues(alpha: alpha * .6 * presence * presence),
    );
  }

  /// Where the row starts and where it has got to. Everything between is a
  /// drag away, so nothing else is written.
  void _paintLabels(Canvas canvas, Size size) {
    if (columns.isEmpty) return;
    TextPainter text(String value, Color color) => TextPainter(
      text: TextSpan(
        text: value,
        style: label.copyWith(color: color.withValues(alpha: 1 - .7 * hold)),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout(maxWidth: size.width);
    final now = text(last, SpendWiseColors.fg);
    final left = (columns.first.x * size.width - now.width / 2).clamp(
      0.0,
      size.width - now.width,
    );
    now.paint(canvas, Offset(left, reach + 8));
    final start = text(first, SpendWiseColors.dim);
    if (start.width + 16 <= left) start.paint(canvas, Offset(0, reach + 8));
  }

  /// What the tests read, since a picture has no text.
  @override
  String toString() =>
      'DayColumns(${columns.reversed.map((c) => c.tall.toStringAsFixed(3)).join(' ')}; '
      'slots: $slots, hold: ${hold.toStringAsFixed(3)}, focus: $focus)';

  @override
  bool shouldRepaint(_ColumnsPainter old) => true;
}
