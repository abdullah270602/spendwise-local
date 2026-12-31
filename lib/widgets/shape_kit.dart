import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../app/money_words.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import 'entry_seat.dart';
import 'currency_kit.dart';
import 'glaze_kit.dart';
import 'money_figure.dart';

export '../app/money_words.dart' show formatAmount, formatMinor, formatMoney;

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
    this.spoken,
    this.wide = false,
    this.snug = false,
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;

  /// What each is called aloud, where that is not what is written.
  final List<String>? spoken;

  /// As wide as it is allowed to be, rather than as its words need.
  final bool wide;

  /// Each segment as wide as its own words. For two answers of very different
  /// length, where equal halves would shrink both.
  final bool snug;

  @override
  Widget build(BuildContext context) {
    final style = SpendWiseType.eyebrow.copyWith(fontWeight: FontWeight.w600);
    final shares = snug
        ? [
            for (final width in wordWidths(context, options, style))
              width.ceil() + 24,
          ]
        : List.filled(options.length, 1);
    final segments = Stack(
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
          child: TravellingPill(
            shares: shares,
            selected: selected,
            color: SpendWiseColors.fg,
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < options.length; i++)
              Expanded(
                flex: shares[i],
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: i == selected ? null : () => onSelected(i),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        // With a line to itself it has room to grow with the
                        // type, and to keep the same space round its words.
                        minHeight: wide
                            ? math.max(
                                48,
                                MediaQuery.textScalerOf(context).scale(14) + 34,
                              )
                            : 48,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: snug || wide ? 11 : 16,
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: AnimatedDefaultTextStyle(
                              duration: Motion.of(context, Motion.quick),
                              style: style.copyWith(
                                color: i == selected
                                    ? SpendWiseColors.bg
                                    : SpendWiseColors.dim,
                              ),
                              child: Text(
                                options[i],
                                maxLines: 1,
                                semanticsLabel: spoken?[i],
                              ),
                            ),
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
    );
    if (wide) return segments;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: snug
          ? SizedBox(
              width: shares.fold<double>(0, (sum, width) => sum + width),
              child: segments,
            )
          : IntrinsicWidth(child: segments),
    );
  }
}

/// How wide each of [words] is, set in [style] at the phone's type size.
List<double> wordWidths(
  BuildContext context,
  List<String> words,
  TextStyle style,
) => [
  for (final word in words)
    () {
      final ruler = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = ruler.width;
      ruler.dispose();
      return width;
    }(),
];

/// The pill under the chosen one of several segments, which slides to the next
/// and takes its size on the way. [shares] is how the length is divided.
class TravellingPill extends StatelessWidget {
  const TravellingPill({
    super.key,
    required this.shares,
    required this.selected,
    required this.color,
    this.axis = Axis.horizontal,
    this.shape = const StadiumBorder(),
  });

  final List<int> shares;
  final int selected;
  final Color color;
  final Axis axis;
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) {
    final whole = shares.fold(0, (sum, share) => sum + share);
    final own = shares[selected];
    final before = shares.take(selected).fold(0, (sum, share) => sum + share);
    final at = whole == own ? 0.0 : 2 * before / (whole - own) - 1;
    final across = axis == Axis.horizontal;
    return AnimatedFractionallySizedBox(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      alignment: across ? Alignment(at, 0) : Alignment(0, at),
      widthFactor: across ? own / whole : 1,
      heightFactor: across ? 1 : own / whole,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: shape),
      ),
    );
  }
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
  const RegisterDay({
    super.key,
    required this.label,
    required this.total,
    this.turn = '',
  });

  final String label;
  final String total;

  /// What the total is in: it crossfades when this changes, and when there is
  /// first a total to show.
  final String turn;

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
            child: Turning(
              turn: (turn, total.isEmpty),
              rise: 0,
              child: total.isEmpty
                  ? const SizedBox.shrink()
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        total,
                        semanticsLabel: spoken(total),
                        maxLines: 1,
                        style: SpendWiseType.eyebrow,
                      ),
                    ),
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

/// The small line under a row's figure: the charge beside what it cost, or the
/// way to say what it cost while nobody has.
///
/// With [onTap] the figure and this line are a button of their own, apart from
/// the row, and [says] is what it is called. Without, it is only read out
/// after the figure.
typedef RowAside = ({
  String text,
  String says,

  /// Whether it is the missing figure being asked for.
  bool asks,
  VoidCallback? onTap,
});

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
    this.quiet = false,
    this.onTap,
    this.onHold,
    this.turning,
    this.pending = false,
    this.mark,
    this.aside,
  });

  final RowAside? aside;

  /// What the entry was, as a picture: usually an `EntryMarks` face.
  final Widget? mark;

  final String name;
  final String meta;
  final String amount;
  final Color amountColor;
  final bool ownTransfer;

  /// Drawn grey, as a move is: no part of the sums over the list.
  final bool quiet;
  final bool pending;
  final VoidCallback? onTap;

  /// Holding any of it, its figures too, to change its category.
  final VoidCallback? onHold;

  /// What [meta] said until now, and how far it has turned into what it says.
  final (String, Animation<double>)? turning;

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
    final figure = spoken(_magnitude);
    final amountSpoken = switch (_direction) {
      RegisterDirection.incoming => '$figure in',
      RegisterDirection.outgoing => '$figure out',
      RegisterDirection.ownTransfer =>
        '$figure moved between your own accounts',
      null => figure,
    };
    return [
      name,
      // A figure that is a button of its own says so itself.
      if (aside?.onTap == null) ...[amountSpoken, ?aside?.says],
      if (meta.isNotEmpty) meta,
      // The pending mark is a five-pixel dot with no text anywhere near it,
      // so this sentence is the only way anyone hears that the row is still
      // an alert waiting to be confirmed rather than a settled entry.
      if (pending) 'Not confirmed yet',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final asked = aside?.onTap;
    // Above this a second figure and a long one take a line each. A row in one
    // currency has neither and stays as it was.
    final stacked =
        (aside != null || _magnitude.contains('\u00A0')) &&
        MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final figures = _Figures(
      amount: _printedAmount,
      // Most of a ledger is money going out, so going out is plain ink and the
      // sign carries it. Only what arrived is coloured.
      color: switch (_direction) {
        _ when quiet => SpendWiseColors.dim,
        RegisterDirection.outgoing => SpendWiseColors.fg,
        RegisterDirection.ownTransfer => SpendWiseColors.dim,
        _ => amountColor,
      },
      aside: aside,
      stacked: stacked,
    );
    Widget button(Widget child) => asked == null
        ? child
        : Semantics(
            // A place of its own, or a list folds it over the whole row.
            container: true,
            button: true,
            label: aside!.says,
            excludeSemantics: true,
            onTap: asked,
            child: Pressable(onTap: asked, onLongPress: onHold, child: child),
          );
    Widget row(Widget child) => MergeSemantics(
      child: Semantics(
        label: _semanticLabel,
        button: onTap != null,
        customSemanticsActions: onHold == null
            ? null
            : {const CustomSemanticsAction(label: 'Change category'): onHold!},
        // The row's own Text nodes are dropped rather than merged into the
        // label above them: read out as they are drawn they would shout the
        // metadata in capitals, give the amount without saying which way it
        // went, and say nothing whatsoever about the pending dot.
        child: Pressable(
          onTap: onTap,
          onLongPress: onHold,
          child: ExcludeSemantics(child: child),
        ),
      ),
    );
    final face = [
      if (mark != null) ...[
        EntryPart(EntryPiece.mark, child: mark!),
        const SizedBox(width: 14),
      ],
    ];
    if (stacked) {
      final under = EdgeInsets.only(left: mark == null ? 0 : 54);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            Padding(
              padding: EdgeInsets.only(top: 10, bottom: asked == null ? 10 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ...face,
                      Expanded(
                        // The figure goes under a name it has no room beside,
                        // sooner than the name is broken for it.
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [_name(lines: 2), figures],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: under,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (meta.isNotEmpty) _meta(),
                        if (aside case final it? when asked == null)
                          _Figures.small(it),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (asked != null)
            Padding(
              padding: under,
              child: button(
                Container(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  alignment: Alignment.centerLeft,
                  child: _Figures.small(aside!),
                ),
              ),
            ),
        ],
      );
    }
    final words = Row(
      children: [
        ...face,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _name(),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 1),
                _meta(lines: 1),
              ],
            ],
          ),
        ),
        if (asked == null) ...[const SizedBox(width: 12), figures],
      ],
    );
    const space = EdgeInsets.symmetric(vertical: 10);
    if (asked == null) return row(Padding(padding: space, child: words));
    return Row(
      children: [
        Expanded(
          child: row(Padding(padding: space, child: words)),
        ),
        button(
          Container(
            constraints: const BoxConstraints(
              minWidth: kMinInteractiveDimension,
              minHeight: kMinInteractiveDimension,
            ),
            padding: space.copyWith(left: 12),
            alignment: Alignment.centerRight,
            child: figures,
          ),
        ),
      ],
    );
  }

  Widget _meta({int? lines}) {
    Text says(String words) => Text(
      words,
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
      style: SpendWiseType.meta,
    );
    final turn = turning;
    if (turn == null) return says(meta);
    final (was, clock) = turn;
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        // The old goes up and out before the new comes from below.
        final out = (clock.value / .22).clamp(0.0, 1.0);
        final into = Motion.curve.transform(
          ((clock.value - .16) / .5).clamp(0.0, 1.0),
        );
        Widget at(String words, double seen, double by) => Opacity(
          opacity: seen,
          child: Transform.translate(offset: Offset(0, by), child: says(words)),
        );
        // As wide as the row, so that neither is cut to the other's length.
        return SizedBox(
          width: double.infinity,
          child: Stack(
            children: [
              at(meta, into, 9 * (1 - into)),
              if (out < 1) Positioned.fill(child: at(was, 1 - out, -7 * out)),
            ],
          ),
        );
      },
    );
  }

  Widget _name({int lines = 1}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: EntryPart(
          EntryPiece.name,
          child: Text(
            name,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: SpendWiseType.row,
          ),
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
  );
}

/// The figure on a row, and the small line under it when there is one.
///
/// Answering a charge turns one into the other: the charge goes down into the
/// small line as what it cost comes up in its place.
class _Figures extends StatefulWidget {
  const _Figures({
    required this.amount,
    required this.color,
    required this.aside,
    required this.stacked,
  });

  final String amount;
  final Color color;
  final RowAside? aside;

  /// Whether the small line is drawn elsewhere, and the figure has to fit.
  final bool stacked;

  static Widget small(RowAside aside) => Text(
    aside.text,
    style: aside.asks
        ? SpendWiseType.meta.copyWith(
            color: SpendWiseColors.warning,
            fontWeight: FontWeight.w600,
          )
        : SpendWiseType.meta,
  );

  @override
  State<_Figures> createState() => _FiguresState();
}

class _FiguresState extends State<_Figures>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(_Figures old) {
    super.didUpdateWidget(old);
    final charge = widget.aside?.text;
    if (charge == null || old.aside?.asks != true || widget.aside!.asks) return;
    if (!old.amount.endsWith(charge)) return;
    _turn
      ..duration = Motion.of(context, Motion.base)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final figure = EntryPart(
      EntryPiece.amount,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: widget.color),
        duration: Motion.of(context, Motion.base),
        builder: (context, color, _) => Text.rich(
          figureSpan(
            widget.amount,
            style: SpendWiseType.rowStrong.copyWith(color: color),
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
    if (widget.stacked) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: figure,
      );
    }
    final aside = widget.aside;
    if (aside == null) return figure;
    return AnimatedBuilder(
      animation: _turn,
      builder: (context, _) {
        final left = 1 - Motion.curve.transform(_turn.value);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Transform.translate(
              offset: Offset(0, 6 * left),
              child: Opacity(opacity: 1 - left, child: figure),
            ),
            const SizedBox(height: 1),
            Transform.translate(
              offset: Offset(0, -20 * left),
              child: Transform.scale(
                alignment: Alignment.centerRight,
                scale: 1 + .19 * left,
                child: _Figures.small(aside),
              ),
            ),
          ],
        );
      },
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
/// The sentence stands alone. A screen that is a picture of a thing puts that
/// thing over it, with nothing in it.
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
        Text(headline, style: SpendWiseType.statement),
        const SizedBox(height: 10),
        Text(detail, style: SpendWiseType.body),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}
