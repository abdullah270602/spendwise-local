import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/motion.dart';
import '../app/theme.dart';
import '../features/shell/spendwise_view_model.dart';
import 'glaze_kit.dart';

/// Amount without the currency code. Every dense surface in the redesign shows
/// bare figures -- the currency is stated once per screen, not once per row,
/// which is what let the register get twice as tight.
String formatAmount(
  MoneyViewData money, {
  bool signed = false,
  bool cents = true,
}) {
  final value = money.majorUnits.abs();
  final fixed = value.toStringAsFixed(2);
  final pieces = fixed.split('.');
  final grouped = pieces.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final decimals = !cents || pieces.last == '00' ? '' : '.${pieces.last}';
  final sign = signed ? (money.minorUnits < 0 ? '−' : '+') : '';
  return '$sign$grouped$decimals';
}

String formatMinor(int minorUnits, {bool signed = false, bool cents = true}) =>
    formatAmount(MoneyViewData(minorUnits), signed: signed, cents: cents);

/// Uppercase tracked label. The only kind of section header in the app.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color, this.trailing});

  final String text;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: SpendWiseType.eyebrow.copyWith(color: color),
    );
    if (trailing == null) return label;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: label),
        trailing!,
      ],
    );
  }
}

/// The `Chart / Plain` and `Map / Plain` control. Two or three flat segments in
/// a single hairline box; the active one inverts. No radius, no shadow.
class ViewToggle extends StatelessWidget {
  const ViewToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: IntrinsicWidth(
      child: Stack(
        children: [
          // Drawn 34 tall inside a 48 tall touch area: at 48 drawn it read
          // on the phone as a slab rather than a switch.
          Positioned.fill(
            top: 7,
            bottom: 7,
            child: DecoratedBox(
              key: const ValueKey('view-toggle-track'),
              decoration: ShapeDecoration(
                color: SpendWiseColors.fg.withValues(alpha: .06),
                shape: const StadiumBorder(),
              ),
            ),
          ),
          // One pill that travels, rather than one per option taking turns.
          Positioned.fill(
            left: 3,
            right: 3,
            top: 10,
            bottom: 10,
            child: AnimatedAlign(
              duration: Motion.of(context, Motion.base),
              curve: Motion.curve,
              alignment: Alignment(
                options.length < 2
                    ? 0
                    : -1 + 2 * selected / (options.length - 1),
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: 1 / options.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: SpendWiseColors.fg,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < options.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == selected,
                    button: true,
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: i == selected ? null : () => onSelected(i),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Center(
                            widthFactor: 1,
                            child: AnimatedDefaultTextStyle(
                              duration: Motion.of(context, Motion.quick),
                              style: SpendWiseType.eyebrow.copyWith(
                                fontWeight: FontWeight.w600,
                                color: i == selected
                                    ? SpendWiseColors.bg
                                    : SpendWiseColors.dim,
                              ),
                              child: Text(options[i], maxLines: 1),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// A figure that travels to its new value, and never counts up from nothing.
class AnimatedMinor extends StatelessWidget {
  const AnimatedMinor(
    this.minorUnits, {
    super.key,
    this.style,
    this.cents = true,
    this.duration = const Duration(milliseconds: 800),
  });

  final int minorUnits;
  final TextStyle? style;
  final bool cents;
  final Duration duration;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    tween: IntTween(end: minorUnits),
    // A raw TweenAnimationBuilder gets none of the help Flutter gives the
    // Animated* widgets, so reduced motion has to be honoured by hand or it
    // is not honoured at all.
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : duration,
    curve: Curves.easeOutQuint,
    builder: (context, value, _) =>
        Text(formatMinor(value, cents: cents), style: style),
  );
}

/// A month of running balance, drawn as steps: money does not drift, it lands
/// and then steps down. The largest single rise gets a marker because that is
/// almost always the moment salary arrived.
class BalanceLine extends StatelessWidget {
  const BalanceLine({
    super.key,
    required this.points,
    this.height = 84,
    this.color,
  });

  /// Running balance in minor units, one entry per day, oldest first.
  final List<int> points;
  final double height;

  /// Defaults to the palette's "kept" tone, which is not a compile-time
  /// constant because the palette is a user choice.
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _BalanceLinePainter(points, color ?? SpendWiseColors.keep),
    ),
  );
}

class _BalanceLinePainter extends CustomPainter with GroundAware {
  _BalanceLinePainter(this.points, this.color);

  final List<int> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rule = Paint()
      ..color = SpendWiseColors.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, 4), Offset(size.width, 4), rule);
    canvas.drawLine(
      Offset(0, size.height - 4),
      Offset(size.width, size.height - 4),
      rule,
    );
    if (points.length < 2) return;

    final lo = points.reduce(math.min).toDouble();
    final hi = points.reduce(math.max).toDouble();
    final span = math.max(1.0, hi - lo);
    const top = 10.0;
    final bottom = size.height - 10;

    double x(int i) => size.width * (i / (points.length - 1));
    double y(int i) => bottom - ((points[i] - lo) / span) * (bottom - top);

    final path = Path()..moveTo(0, y(0));
    for (var i = 1; i < points.length; i++) {
      path.lineTo(x(i), y(i - 1));
      path.lineTo(x(i), y(i));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );

    // Biggest single-day rise: the salary landing.
    var jump = 0;
    var jumpAt = -1;
    for (var i = 1; i < points.length; i++) {
      final delta = points[i] - points[i - 1];
      if (delta > jump) {
        jump = delta;
        jumpAt = i;
      }
    }
    final dot = Paint()..style = PaintingStyle.fill;
    if (jumpAt > 0 && jump > 0) {
      canvas.drawCircle(
        Offset(x(jumpAt), y(jumpAt)),
        2.6,
        dot..color = SpendWiseColors.fg,
      );
    }
    canvas.drawCircle(
      Offset(size.width, y(points.length - 1)),
      3.2,
      dot..color = color,
    );
  }

  @override
  bool shouldRepaint(_BalanceLinePainter old) =>
      groundMoved(old) || old.points != points || old.color != color;
}

/// Proportional stacked bar. Segments carry the category ramp in order, so the
/// bar and the list beneath it are the same reading.
class SegmentBar extends StatelessWidget {
  const SegmentBar({
    super.key,
    required this.weights,
    required this.colors,
    this.height = 10,
    this.gap = 3,
    this.ids,
  });

  final List<double> weights;
  final List<Color> colors;
  final double height;
  final double gap;

  /// Identifies each segment across rebuilds, so a category's own slice
  /// travels to its new width when the figures change rather than whichever
  /// segment now happens to sit at the same position -- two categories
  /// swapping rank would otherwise read as a segment's colour snapping
  /// mid-animation while its width kept sliding toward the wrong target.
  /// Left null by callers whose segments never change rank against
  /// each other.
  final List<Object>? ids;

  @override
  Widget build(BuildContext context) {
    if (weights.isEmpty) return SizedBox(height: height);
    final duration = Motion.of(context, const Duration(milliseconds: 800));
    final total = weights.fold<double>(0, (sum, w) => sum + math.max(0.0, w));
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final usable = math.max(
            0.0,
            constraints.maxWidth - gap * (weights.length - 1),
          );
          double widthFor(int i) => total <= 0
              ? usable / weights.length
              : usable * (math.max(0.0, weights[i]) / total);
          // Stretch is load-bearing: a bare ColoredBox sized only by width
          // would collapse to zero height and draw nothing.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < weights.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                TweenAnimationBuilder<double>(
                  key: ids == null ? null : ValueKey(ids![i]),
                  tween: Tween(end: widthFor(i)),
                  duration: duration,
                  curve: Curves.easeOutQuint,
                  // Shares rather than widths: a segment that joins mid-travel
                  // squeezes the others instead of overflowing the bar.
                  builder: (context, width, _) => Expanded(
                    flex: math.max(1, (width * 1000).round()),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors[i % colors.length],
                        borderRadius: BorderRadius.circular(
                          math.min(height / 2, 6),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The mono day header inside the register: weekday, day number, day net.
class RegisterDay extends StatelessWidget {
  const RegisterDay({super.key, required this.label, required this.total});

  final String label;
  final String total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 22, 0, 6),
    child: LayoutBuilder(
      builder: (context, space) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: space.maxWidth * .55),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SpendWiseType.eyebrow.copyWith(
                color: SpendWiseColors.fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              total,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SpendWiseType.eyebrow,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Which way the money went, for the one row that has to say so.
enum RegisterDirection {
  /// It arrived: the register's income.
  incoming,

  /// It left: the register's spending.
  outgoing,

  /// It only crossed between two accounts the same person already owns, so it
  /// neither arrived nor left.
  ownTransfer,
}

/// One dense register row: name over metadata on the left, amount right, one
/// hairline underneath and no other ornament.
///
/// Direction used to be carried by [amountColor] and by nothing else, so
/// income and expense printed the identical glyphs and differed only in a
/// hue. That is unreadable twice over -- to a screen reader, which cannot see
/// a colour at all, and to anyone who cannot separate sage from clay -- and
/// this row is both the ledger and the review inbox, the densest surface in
/// the app. It now states the direction in a sign, and once again in words
/// for the reader who is being read to.
class RegisterRow extends StatelessWidget {
  const RegisterRow({
    super.key,
    required this.name,
    required this.meta,
    required this.amount,
    required this.amountColor,
    this.ownTransfer = false,
    this.onTap,
    this.pending = false,
    this.disc,
    this.share = 0,
  });

  /// The tone of the entry's disc, usually its category's. Null draws none.
  final Color? disc;

  /// How large this entry is against the largest beside it, 0..1.
  final double share;

  final String name;
  final String meta;
  final String amount;
  final Color amountColor;
  final bool ownTransfer;
  final bool pending;
  final VoidCallback? onTap;

  /// A leading sign, in any of the forms the app writes one.
  static const _signs = ['+', '−', '-'];

  /// Which way the money went, read back out of [amountColor].
  ///
  /// Every caller already derives that colour from the transaction's kind
  /// against the palette's three semantic tones, so the fact was always here
  /// -- it was simply being stated in the one form a screen reader cannot
  /// repeat. Reading it back is what lets the row say it properly without
  /// five call sites having to remember a new argument. A colour from outside
  /// the three means the caller is not talking about direction at all, and
  /// the row then says nothing about it rather than guessing.
  RegisterDirection? get _direction {
    if (ownTransfer || amountColor == SpendWiseColors.mine) {
      return RegisterDirection.ownTransfer;
    }
    if (amountColor == SpendWiseColors.keep) return RegisterDirection.incoming;
    if (amountColor == SpendWiseColors.spend) {
      return RegisterDirection.outgoing;
    }
    return null;
  }

  /// [amount] with its leading sign stripped, whoever put it there.
  String get _magnitude => amount.isNotEmpty && _signs.contains(amount[0])
      ? amount.substring(1)
      : amount;

  /// The figure as printed.
  ///
  /// Callers hand over a bare magnitude because `formatAmount` is unsigned
  /// everywhere else in the app, and making it signed by default would put a
  /// `+` in front of every debt balance and every category total. The sign
  /// belongs to the row that knows which way the money went. A caller that
  /// already signed its own figure -- the help and onboarding examples write
  /// theirs out by hand -- keeps exactly what it wrote.
  String get _printedAmount {
    if (amount.isEmpty || _signs.contains(amount[0])) return amount;
    return switch (_direction) {
      RegisterDirection.incoming => '+$amount',
      RegisterDirection.outgoing => '−$amount',
      // Money crossing between a person's own accounts neither arrived nor
      // left, so either sign would be a claim that is not true. The ⇄ before
      // the name is what marks it.
      RegisterDirection.ownTransfer || null => amount,
    };
  }

  /// What one row sounds like: what it was, which way the money went, how
  /// much, and whether it is still waiting to be confirmed.
  ///
  /// The direction is spoken as a word rather than left to the sign, because
  /// a screen reader meeting `−` either says "minus" or skips it, and neither
  /// of those is the sentence. The metadata is spoken as it was given, not as
  /// it is drawn, because the row draws it in capitals and a capitalised word
  /// is liable to be spelled out letter by letter.
  String get _semanticLabel {
    final amountSpoken = switch (_direction) {
      RegisterDirection.incoming => '$_magnitude in',
      RegisterDirection.outgoing => '$_magnitude out',
      RegisterDirection.ownTransfer =>
        '$_magnitude moved between your own accounts',
      null => _magnitude,
    };
    return [
      name,
      amountSpoken,
      if (meta.isNotEmpty) meta,
      // The pending mark is a five-pixel dot with no text anywhere near it,
      // so this sentence is the only way anyone hears that the row is still
      // an alert waiting to be confirmed rather than a settled entry.
      if (pending) 'Not confirmed yet',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: _semanticLabel,
      button: onTap != null,
      // The row's own Text nodes are dropped rather than merged into the
      // label above them: read out as they are drawn they would shout the
      // metadata in capitals, give the amount without saying which way it
      // went, and say nothing whatsoever about the pending dot.
      child: Pressable(
        onTap: onTap,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                if (disc != null) ...[
                  Disc(color: disc!, share: share),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SpendWiseType.row,
                            ),
                          ),
                          if (pending)
                            Container(
                              margin: const EdgeInsets.only(left: 7),
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: SpendWiseColors.warning,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SpendWiseType.meta,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Most of a ledger is money going out, so going out is plain
                // ink and the sign carries it. Only what arrived is coloured.
                Text(
                  _printedAmount,
                  style: SpendWiseType.rowStrong.copyWith(
                    color: switch (_direction) {
                      RegisterDirection.outgoing => SpendWiseColors.fg,
                      RegisterDirection.ownTransfer => SpendWiseColors.dim,
                      _ => amountColor,
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A block in the Accounts map. Height carries the share of the total, so the
/// biggest account is literally the biggest thing on screen.
class ProportionBlock extends StatelessWidget {
  const ProportionBlock({
    super.key,
    required this.name,
    required this.amount,
    required this.height,
    required this.filled,
    this.detail = '',
    this.onTap,
  });

  final String name;
  final String amount;
  final String detail;
  final double height;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? SpendWiseColors.bg : SpendWiseColors.fg;
    final compact = height < 44;
    // The map's whole idea is that a bigger balance is a bigger block, so a
    // balance that actually changes has to be seen changing size -- snapping
    // straight to a new height said the same thing a bar chart with no axis
    // does: a number moved, with no sense of how much.
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutQuint,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            // A held-back block is money too, so it gets a tinted ground and a
            // solid left rule -- at 7% on a graphite screen it read as a hole.
            color: filled
                ? SpendWiseColors.keep
                : SpendWiseColors.keep.withValues(alpha: .11),
            border: filled
                ? null
                : Border(
                    left: BorderSide(color: SpendWiseColors.keep, width: 2),
                    top: BorderSide(color: SpendWiseColors.edge),
                    right: BorderSide(color: SpendWiseColors.edge),
                    bottom: BorderSide(color: SpendWiseColors.edge),
                  ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.row.copyWith(
                        color: fg,
                        fontSize: compact ? 13 : 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (detail.isNotEmpty && !compact) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SpendWiseType.metaTight.copyWith(
                          color: fg.withValues(alpha: .72),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                amount,
                style: SpendWiseType.rowStrong.copyWith(
                  color: fg,
                  fontSize: compact ? 13 : 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width inverted action bar. Used where one tap resolves a whole rule --
/// it is the loudest object in the app and there is never more than one per
/// decision.
class PrimaryAction extends StatelessWidget {
  const PrimaryAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.tone,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final Color? tone;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: tone,
        disabledBackgroundColor: (tone ?? SpendWiseColors.fg).withValues(
          alpha: busy ? .7 : .2,
        ),
        disabledForegroundColor: busy
            ? SpendWiseColors.bg
            : SpendWiseColors.dim,
        minimumSize: const Size(48, 56),
      ),
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.quick),
        child: busy
            ? SizedBox.square(
                key: const ValueKey('busy'),
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: SpendWiseColors.bg,
                ),
              )
            : Text(label, textAlign: TextAlign.center),
      ),
    ),
  );
}

/// Quiet full-bleed state for "there is nothing here, and that is fine".
class RestState extends StatelessWidget {
  const RestState({
    super.key,
    required this.headline,
    required this.detail,
    this.action,
  });

  final String headline;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: SpendWiseTheme.gutter,
      vertical: 44,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CustomPaint(size: const Size(150, 56), painter: _BareRodPainter()),
        const SizedBox(height: 26),
        Text(headline, style: SpendWiseType.statement),
        const SizedBox(height: 10),
        Text(detail, style: SpendWiseType.body),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}

/// Home's rod with nothing turned on it yet: one hollow disc, waiting.
class _BareRodPainter extends CustomPainter with GroundAware {
  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final line = Paint()
      ..color = SpendWiseColors.edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(12, middle), Offset(size.width - 3, middle), line)
      ..drawCircle(
        Offset(size.width - 3, middle),
        3,
        Paint()..color = SpendWiseColors.edge,
      );
    final disc = Rect.fromCenter(
      center: Offset(12, middle),
      width: 20,
      height: size.height - 4,
    );
    canvas
      ..drawOval(disc, Paint()..color = SpendWiseColors.bg)
      ..drawOval(disc, line..color = SpendWiseColors.keep);
  }

  @override
  bool shouldRepaint(_BareRodPainter old) => groundMoved(old);
}
