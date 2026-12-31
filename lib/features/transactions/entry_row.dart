import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/choosing.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/entry_seat.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/waiting_line.dart';
import '../shell/spendwise_view_model.dart';
import 'cost_sheet.dart';
import 'entry_flight.dart';
import 'filing.dart' show whyNotFiled;
import 'filing_wheel.dart';

/// An entry as a row of a list, its money written the same way in all of them.
///
/// What the account moved by is the figure and what was charged is under it;
/// while nobody has said the first, the charge stands grey in its place over
/// the way to say it. Touching the row opens the entry. Touching the figures
/// opens the sheet that asks what it cost.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    required this.viewModel,
    required this.entry,
    this.marks,
    this.tone,
    this.name,
    required this.meta,
    this.account,
    this.quiet = false,
    this.onOpen,
    this.onHold,
    this.choosing,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;

  /// Its picture, where the list shows one, and the colour of its category.
  final EntryMarks? marks;
  final Color? tone;

  /// Instead of its own, in a list of payments to the same name.
  final String? name;
  final String meta;

  /// The account whose own page this is on, where a move between two of them
  /// has a direction.
  final AccountViewData? account;

  /// Whether the figures over the list leave this one out.
  final bool quiet;

  /// Told before the entry opens.
  final VoidCallback? onOpen;

  /// Holding it, where a list lets its category be changed that way.
  final VoidCallback? onHold;

  /// Where several can be chosen: while they are, touching it marks it.
  final Choosing? choosing;

  @override
  Widget build(BuildContext context) {
    final own = entry.kind == TransactionKind.transfer;
    final (:amount, :aside, :waiting) = _money(context);
    final face = marks?.of(
      entry,
      own ? SpendWiseColors.mine : tone ?? SpendWiseColors.dim,
    );
    final seat = _Refiled(
      entry: entry,
      meta: meta,
      tone: () => tone ?? viewModel.tonesFor(const []).of(entry.category),
      builder: (turning) => EntrySeat(
        id: entry.id,
        child: RegisterRow(
          turning: turning,
          name: name ?? entry.title,
          meta: meta,
          amount: amount,
          amountColor: waiting
              ? SpendWiseColors.dim
              : switch (entry.kind) {
                  TransactionKind.income => SpendWiseColors.keep,
                  TransactionKind.transfer => SpendWiseColors.mine,
                  TransactionKind.expense => SpendWiseColors.spend,
                },
          ownTransfer: own && !waiting,
          quiet: quiet,
          // One that is waiting already says so, and asks for more than a yes.
          pending: !entry.isReviewed && !waiting,
          aside: aside,
          mark: face == null || choosing == null
              ? face
              : Ticked(choosing: choosing!, id: entry.id, child: face),
          onTap: () => openEntry(context, viewModel, entry, before: onOpen),
          onHold: onHold,
        ),
      ),
    );
    final row = switch (onHold) {
      null => seat,
      final sheet => HoldToFile(
        viewModel: viewModel,
        entries: [entry],
        onSheet: sheet,
        child: seat,
      ),
    };
    return choosing == null
        ? row
        : Choosable(
            choosing: choosing!,
            id: entry.id,
            kind: entry.kind,
            why: whyNotFiled(entry),
            child: row,
          );
  }

  ({String amount, RowAside? aside, bool waiting}) _money(
    BuildContext context,
  ) {
    final money = viewModel.moneyOf(entry);
    final own = entry.kind == TransactionKind.transfer;
    final arriving = own && account != null && entry.toAccountId == account!.id;
    // Within one account even a move has a direction.
    final figure = account == null ? null : entry.figureIn(account!.currency);
    final MoneyViewData lead = figure == null
        ? money.lead
        : MoneyViewData(
            arriving || entry.kind == TransactionKind.income
                ? figure.minorUnits
                : -figure.minorUnits,
            currency: figure.currency,
          );
    final signed = figure != null || !own;
    void say() => askCost(context, viewModel, entry);

    if (money.state == CostState.waiting) {
      // The side of a move that is known has counted, and says so plainly on
      // the page of the account it is about.
      final words = own && figure != null
          ? viewModel.wordsFor(lead, signed: signed)
          : formatMoney(lead, signed: signed);
      return (
        amount: words,
        aside: (
          text: addWords(entry),
          says:
              '${spoken(formatMoney(lead.absolute))}, '
              '${own ? 'and what arrived is not known' : 'not counted yet'}. '
              '${addWords(entry)}',
          asks: true,
          onTap: say,
        ),
        waiting: true,
      );
    }
    final other = figure == null || figure.currency == money.lead.currency
        ? money.beside
        : money.lead.absolute;
    return (
      amount: viewModel.wordsFor(signed ? lead : lead.absolute, signed: signed),
      aside: switch (other) {
        null => null,
        final it when entry.between != null => (
          text: arriving ? formatMoney(it) : '→ ${formatMoney(it)}',
          says: spoken('${arriving ? 'from' : 'to'} ${formatMoney(it)}'),
          asks: false,
          onTap: null,
        ),
        final it => (
          text: formatMoney(it),
          says: spoken(
            '${formatMoney(lead.absolute)}, charged as ${formatMoney(it)}. '
            'Change the cost',
          ),
          asks: false,
          onTap: say,
        ),
      },
      waiting: false,
    );
  }
}

/// Shows an entry going to another category: its colour spreads over the row
/// from its face, and the words change over as it passes.
class _Refiled extends StatefulWidget {
  const _Refiled({
    required this.entry,
    required this.meta,
    required this.tone,
    required this.builder,
  });

  final TransactionViewData entry;
  final String meta;
  final Color Function() tone;
  final Widget Function((String, Animation<double>)? turning) builder;

  @override
  State<_Refiled> createState() => _RefiledState();
}

class _RefiledState extends State<_Refiled>
    with SingleTickerProviderStateMixin {
  AnimationController? _clock;
  String? _was;

  @override
  void didUpdateWidget(_Refiled old) {
    super.didUpdateWidget(old);
    if (old.entry.id != widget.entry.id) {
      _clock?.value = 1;
      _was = null;
    } else if (old.entry.category != widget.entry.category &&
        !Motion.reduced(context)) {
      _was = old.meta;
      (_clock ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      )).forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _was = null);
      });
    }
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _was == null ? null : _Wash(_clock!, widget.tone()),
    child: widget.builder(switch (_was) {
      final was? => (was, _clock!),
      null => null,
    }),
  );
}

class _Wash extends CustomPainter with GroundAware {
  _Wash(this.clock, this.tone) : super(repaint: clock);

  final Animation<double> clock;
  final Color tone;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final row = Rect.fromLTRB(-10, 1, size.width + 10, size.height - 1);
    final wash = tone.withValues(
      alpha: .26 * (1 - Curves.easeInQuad.transform(t)),
    );
    // Its edge is soft, as of something poured.
    final spread = Rect.fromCircle(
      center: Offset(20, size.height / 2),
      radius: 30 + 1.5 * row.width * Curves.easeOutCubic.transform(t),
    );
    canvas.drawRRect(
      SpendWiseRadius.control.toRRect(row),
      Paint()
        ..shader = RadialGradient(
          colors: [wash, wash, wash.withValues(alpha: 0)],
          stops: const [0, .55, 1],
        ).createShader(spread),
    );
  }

  @override
  bool shouldRepaint(_Wash old) =>
      groundMoved(old) || old.clock != clock || old.tone != tone;
}
