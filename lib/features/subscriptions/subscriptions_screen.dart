import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../domain/subscriptions/subscription.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart';
import '../transactions/transaction_details_screen.dart' show changeReceipt;
import 'renewal_tray.dart';
import 'renewals.dart';
import 'subscription_face.dart';
import 'subscription_screen.dart';

/// What is paid for again and again: what it comes to in a month, and the
/// days it goes.
///
/// One figure answers whatever is being asked, as on Insights: the month, or
/// the day held on the tray.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  int? _held;

  /// Guesses answered here. They are only told to the ledger once the receipt
  /// has gone, so Undo leaves the question exactly as it was.
  final _answered = <String, bool>{};

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Subscriptions')),
    body: ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) => _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    final today = renewalToday();
    final home = homeCurrency(widget.viewModel);
    final found = subscriptionsOf(widget.viewModel);
    final all = [
      for (final item in found)
        switch (_answered[item.key]) {
          null => item,
          false => null,
          true => _sure(item),
        },
    ].nonNulls.toList();
    if (found.isEmpty) return const SubscriptionsEmpty();

    final faces = SubscriptionFaces(widget.viewModel);
    final kept = all.where(isKept).toList();
    final guesses = all.where((item) => !item.sure).toList();
    // An answered one stays while it folds away.
    final asked = found.where(
      (item) => !item.sure || _answered.containsKey(item.key),
    );
    final ended = all.where((item) => item.sure && !isKept(item)).toList();
    final days = RenewalTray.daysFrom(today);
    final renewals = renewalsAhead([...kept, ...guesses], today, days);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        14,
        SpendWiseTheme.gutter,
        32 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        _Answer(
          kept: kept,
          guesses: guesses.length,
          today: today,
          home: home,
          held: _held,
          onDay: renewals[_held] ?? const [],
        ),
        const SizedBox(height: 22),
        RenewalTray(
          today: today,
          renewals: renewals,
          face: (item, size) => faces.of(item, size: size),
          held: _held,
          onHold: (day) => setState(() => _held = day),
          describe: (day) => _describe(day, renewals, kept, today, home),
        ),
        const SizedBox(height: 22),
        Reveal(
          child: guesses.isEmpty
              ? null
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    guesses.length == 1
                        ? 'Is this a subscription?'
                        : 'Are these subscriptions?',
                    style: SpendWiseType.lead,
                  ),
                ),
        ),
        for (final item in asked)
          Reveal(
            key: ValueKey('ask ${item.key}'),
            child: _answered.containsKey(item.key)
                ? null
                : _Question(
                    item: item,
                    face: faces.withBank(item),
                    today: today,
                    home: home,
                    onAnswer: (isOne) => _answer(item, isOne),
                  ),
          ),
        Reveal(
          child: guesses.isEmpty
              ? null
              : const SizedBox(height: 18, width: double.infinity),
        ),
        for (final item in kept) _row(item, faces, today, home),
        if (ended.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Eyebrow('No longer being paid'),
          const SizedBox(height: 4),
          for (final item in ended) _row(item, faces, today, home),
        ],
        if (kept.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(_footnote(kept), style: SpendWiseType.meta),
        ],
      ],
    );
  }

  static Subscription _sure(Subscription item) => Subscription(
    key: item.key,
    name: item.name,
    cycle: item.cycle,
    state: item.state,
    charges: item.charges,
    nextAt: item.nextAt,
    sure: true,
  );

  static String _footnote(List<Subscription> kept) {
    final cycles = {for (final item in kept) item.cycle};
    return [
      'Days and prices are what the last payments point to.',
      if (cycles.contains(SubscriptionCycle.yearly))
        'A yearly one counts as a twelfth of its price each month.',
      if (cycles.contains(SubscriptionCycle.weekly))
        'A weekly one counts as 52 weeks spread over the year.',
    ].join(' ');
  }

  static String _describe(
    int? day,
    Map<int, List<Subscription>> renewals,
    List<Subscription> kept,
    DateTime today,
    String home,
  ) {
    if (day == null) {
      return '${costWords(costAMonth(kept, home), home)} a month, '
          '${renewals.values.where((items) => items.any((i) => i.sure)).length}'
          ' days with a renewal';
    }
    final date = DateTime(today.year, today.month, today.day + day);
    final items = renewals[day] ?? const [];
    return [
      whenWords(date, today),
      if (items.isEmpty)
        'nothing renews'
      else ...[
        for (final item in items)
          item.sure ? item.name : 'perhaps ${item.name}',
        if (items.any((item) => item.sure))
          costWords(costOf(items.where((item) => item.sure), home), home),
      ],
    ].join(', ');
  }

  Widget _row(
    Subscription item,
    SubscriptionFaces faces,
    DateTime today,
    String home,
  ) => Builder(
    key: ValueKey(item.key),
    builder: (row) => _Arriving(
      // One just said yes to opens its place in the list.
      from: _answered[item.key] == true ? 0 : 1,
      child: SubscriptionRow(
        item: item,
        face: faces.withBank(item),
        today: today,
        home: home,
        onTap: () => Navigator.push(
          row,
          growRoute<void>(
            row,
            (_) => SubscriptionScreen(viewModel: widget.viewModel, item: item),
          ),
        ),
      ),
    ),
  );

  Future<void> _answer(Subscription item, bool isOne) async {
    final messenger = ScaffoldMessenger.of(context);
    final model = widget.viewModel;
    setState(() => _answered[item.key] = isOne);
    HapticFeedback.lightImpact();
    messenger.hideCurrentSnackBar();
    var undone = false;
    final receipt = messenger.showSnackBar(
      changeReceipt(
        isOne
            ? '${item.name} is a subscription.'
            : '${item.name} will not be asked about again.',
        onUndo: () {
          undone = true;
          if (mounted) setState(() => _answered.remove(item.key));
        },
      ),
    );
    await receipt.closed;
    if (!undone) answerFor(model, item.key, isOne);
  }
}

/// The month, or the day being held.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.kept,
    required this.guesses,
    required this.today,
    required this.home,
    required this.held,
    required this.onDay,
  });

  final List<Subscription> kept;
  final int guesses;
  final DateTime today;
  final String home;
  final int? held;
  final List<Subscription> onDay;

  @override
  Widget build(BuildContext context) {
    final next = nextRenewal(kept, today);
    final date = held == null
        ? null
        : DateTime(today.year, today.month, today.day + held!);
    final due = onDay.where((item) => item.sure).toList();
    final perhaps = onDay.where((item) => !item.sure).toList();
    final (who, tail) = switch ((date, next)) {
      (null, null) => (
        '',
        kept.isEmpty && guesses > 0 ? 'None confirmed yet' : 'Nothing is due',
      ),
      (null, (final at, final items)?) => (
        namesOf(items),
        ' ${renewsWhen(items, at, today)}',
      ),
      _ when due.isEmpty && perhaps.isEmpty => ('', 'Nothing renews'),
      _ when due.isEmpty => (namesOf(perhaps), ' may renew'),
      _ => (
        namesOf(due),
        '${due.length == 1 ? ' renews' : ' renew'}'
            '${perhaps.isEmpty ? '' : ', ${namesOf(perhaps)} may'}',
      ),
    };
    final cost = date == null ? costAMonth(kept, home) : costOf(due, home);
    return ExcludeSemantics(
      excluding: held != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(
            date == null
                ? 'A month'
                : held! < 2
                ? '${toBeginningOfSentenceCase(whenWords(date, today))}, '
                      '${DateFormat('EEE d MMM').format(date)}'
                : whenWords(date, today),
          ),
          const SizedBox(height: 4),
          CostFigure(
            cost: cost.isEmpty ? [(currency: home, minor: 0)] : cost,
            home: home,
            brisk: held != null,
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: who,
                  style: SpendWiseType.rowStrong.copyWith(
                    color: SpendWiseColors.fg,
                  ),
                ),
                TextSpan(text: tail),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: SpendWiseType.body,
          ),
        ],
      ),
    );
  }
}

/// A cost as the one big figure. Several currencies stand side by side, each
/// with its name, and are never added.
class CostFigure extends StatelessWidget {
  const CostFigure({
    super.key,
    required this.cost,
    required this.home,
    this.brisk = false,
  });

  final Cost cost;
  final String home;
  final bool brisk;

  @override
  Widget build(BuildContext context) {
    final several = cost.length > 1;
    final small = SpendWiseType.lead.copyWith(color: SpendWiseColors.dim);
    return SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (final (i, (:currency, :minor)) in cost.indexed) ...[
              if (i > 0) Text('  and  ', style: small),
              AnimatedMinor(
                minor,
                key: ValueKey(i),
                cents: showsCents(minor),
                duration: brisk ? Motion.quick : Motion.slow,
                style: SpendWiseType.figure,
              ),
              if (several || currency != home) Text(' $currency', style: small),
            ],
          ],
        ),
      ),
    );
  }
}

/// One subscription in the list.
class SubscriptionRow extends StatelessWidget {
  const SubscriptionRow({
    super.key,
    required this.item,
    required this.face,
    required this.today,
    required this.home,
    required this.onTap,
  });

  final Subscription item;
  final Widget face;
  final DateTime today;
  final String home;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ended = item.state == SubscriptionState.ended;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Pressable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Opacity(opacity: ended ? .55 : 1, child: face),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SpendWiseType.row,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        standing(item, today),
                        style: item.state == SubscriptionState.late
                            ? SpendWiseType.meta.copyWith(
                                color: SpendWiseColors.warning,
                              )
                            : SpendWiseType.meta,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  // Never more of the row than the name has.
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .38,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          amountWords(item.minor, item.currency, home),
                          style: SpendWiseType.rowStrong.copyWith(
                            color: ended ? SpendWiseColors.dim : null,
                          ),
                        ),
                      ),
                      // Said only where it is not what the reader assumes.
                      if (item.cycle != SubscriptionCycle.monthly) ...[
                        const SizedBox(height: 1),
                        Text('a ${item.cycle.unit}', style: SpendWiseType.meta),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A guess, and the two things to say to it.
class _Question extends StatelessWidget {
  const _Question({
    required this.item,
    required this.face,
    required this.today,
    required this.home,
    required this.onAnswer,
  });

  final Subscription item;
  final Widget face;
  final DateTime today;
  final String home;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final tight = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: SpendWiseType.row,
        ),
        const SizedBox(height: 1),
        Text(
          '${amountWords(item.minor, item.currency, home)} on '
          '${DateFormat('d MMM').format(item.charges.last.at)}',
          style: SpendWiseType.meta,
        ),
        if (item.state == SubscriptionState.active)
          Text(
            'Likely again ${whenWords(item.nextAt, today)}',
            style: SpendWiseType.meta,
          ),
      ],
    );
    final answers = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => onAnswer(false),
          style: TextButton.styleFrom(
            foregroundColor: SpendWiseColors.dim,
            minimumSize: const Size(48, 48),
          ),
          child: Text('No', semanticsLabel: 'No, ${item.name} is not one'),
        ),
        TextButton(
          onPressed: () => onAnswer(true),
          style: TextButton.styleFrom(
            backgroundColor: SpendWiseColors.fg.withValues(alpha: .08),
            foregroundColor: SpendWiseColors.fg,
            minimumSize: const Size(56, 40),
          ),
          child: Text('Yes', semanticsLabel: 'Yes, ${item.name} is one'),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: tight
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          face,
          const SizedBox(width: 14),
          Expanded(
            child: tight
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [words, answers],
                  )
                : words,
          ),
          if (!tight) ...[const SizedBox(width: 8), answers],
        ],
      ),
    );
  }
}

/// Opens to its full height, once.
class _Arriving extends StatelessWidget {
  const _Arriving({required this.from, required this.child});

  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: from, end: 1),
    duration: Motion.of(context, Motion.slow),
    curve: Motion.curve,
    builder: (context, open, child) => ClipRect(
      clipper: open == 1 ? const _NoClip() : null,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: open,
        child: Opacity(opacity: open, child: child),
      ),
    ),
    child: child,
  );
}

class _NoClip extends CustomClipper<Rect> {
  const _NoClip();

  @override
  Rect getClip(Size size) => Rect.largest;

  @override
  bool shouldReclip(_NoClip oldClipper) => false;
}

class SubscriptionsEmpty extends StatelessWidget {
  const SubscriptionsEmpty({super.key});

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    child: RestState(
      headline: 'No subscriptions found yet.',
      detail:
          'They are found from payments that come round at a steady price. '
          'A service that only sells subscriptions is asked about after its '
          'first payment. Anybody else takes two or three.',
    ),
  );
}
