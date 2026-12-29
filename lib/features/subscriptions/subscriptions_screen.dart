import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/subscriptions.dart';
import '../../app/theme.dart';
import '../../domain/subscriptions/subscription.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart';
import '../transactions/entry_sheets.dart' show changeReceipt;
import 'renewal_tray.dart';
import 'renewals.dart';
import 'subscription_answers.dart';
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

  /// Guesses answered here, kept so that each can fold away.
  final _answered = <String, (Subscription, bool)>{};

  /// Late ones said here to be cancelled, for the same reason.
  final _left = <String>{};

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
    final home = widget.viewModel.homeCurrency;
    final found = subscriptionsOf(widget.viewModel);
    final all = [
      for (final item in found)
        switch (_answered[item.key]?.$2) {
          null => item,
          false => null,
          true => _sure(item),
        },
    ].nonNulls.toList();
    if (found.isEmpty && _answered.isEmpty) return const SubscriptionsEmpty();

    final faces = SubscriptionFaces(widget.viewModel);
    final kept = all.where(isKept).toList();
    final guesses = all.where((item) => !item.sure).toList();
    final asked = [...guesses, for (final (item, _) in _answered.values) item]
      ..sort((a, b) => '${a.nextAt}${a.key}'.compareTo('${b.nextAt}${b.key}'));
    final model = widget.viewModel;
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
        for (final item in all.where((item) => item.sure))
          Reveal(
            key: ValueKey('again ${item.key}'),
            child: switch (chargedAgain(model, item)) {
              null => null,
              final charge => _ChargedAgain(
                item: item,
                charge: charge,
                account: faces.account(item)?.name,
                face: faces.of(item),
                home: home,
                onKeep: () => keepSubscription(context, model, item),
                onCancelled: () => sayCancelled(context, model, item),
              ),
            },
          ),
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
          describe: (day) =>
              spoken(_describe(day, renewals, kept, today, home)),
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
        for (final item in all)
          if (isKept(item) || _left.contains(item.key))
            Reveal(
              key: ValueKey('kept ${item.key}'),
              child: isKept(item) ? _row(item, faces, today, home) : null,
            ),
        if (ended.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Eyebrow('Cancelled'),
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
    byHand: item.byHand,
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
      from: _answered[item.key]?.$2 == true || _left.contains(item.key) ? 0 : 1,
      child: SubscriptionRow(
        item: item,
        cancelled: widget.viewModel.subscriptionCancelledOn(item.key),
        // Unpaid is not cancelled: its page is the place to say so.
        onCancelled: item.state == SubscriptionState.late && !item.byHand
            ? () {
                _left.add(item.key);
                sayCancelled(context, widget.viewModel, item);
              }
            : null,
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

  void _answer(Subscription item, bool isOne) {
    final messenger = ScaffoldMessenger.of(context);
    final model = widget.viewModel;
    setState(() => _answered[item.key] = (item, isOne));
    answerFor(model, item.key, isOne);
    HapticFeedback.lightImpact();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      changeReceipt(
        isOne
            ? '${item.name} is a subscription.'
            : '${item.name} will not be asked about again.',
        onUndo: () {
          answerFor(model, item.key, isOne, undo: true);
          if (mounted) setState(() => _answered.remove(item.key));
        },
      ),
    );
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
        ' ${comesWords(due)}'
            '${perhaps.isEmpty ? '' : ', ${namesOf(perhaps)} may'}',
      ),
    };
    final month = costAMonth(kept, home);
    final cost = date == null ? month : costOf(due, home);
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
            several: month.length > 1,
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

/// A cost as the one big figure. Any other currency stands under it, smaller
/// and named, and is never added.
class CostFigure extends StatelessWidget {
  const CostFigure({
    super.key,
    required this.cost,
    required this.home,
    this.several = false,
    this.brisk = false,
  });

  final Cost cost;
  final String home;

  /// Whether there is more than one currency about. Each figure is then named,
  /// and the line of the others is kept even when it is empty: what is under
  /// it may be under a finger.
  final bool several;
  final bool brisk;

  @override
  Widget build(BuildContext context) {
    final travel = brisk ? Motion.quick : Motion.slow;
    final (:currency, :minor) = cost.first;
    final others = cost.skip(1);
    Widget named(({String currency, int minor}) it, TextStyle style) =>
        MoneyFigure(
          MoneyViewData(it.minor, currency: it.currency),
          key: ValueKey(it.currency),
          cents: showsCents(it.minor),
          travel: travel,
          style: style,
        );
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (several || currency != home)
            named(cost.first, SpendWiseType.figure)
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedMinor(
                minor,
                cents: showsCents(minor),
                duration: travel,
                style: SpendWiseType.figure,
              ),
            ),
          if (several) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 22,
              runSpacing: 4,
              children: [
                if (others.isEmpty)
                  const ExcludeSemantics(
                    child: Text(' ', style: SpendWiseType.amount),
                  ),
                for (final other in others) named(other, SpendWiseType.amount),
              ],
            ),
          ],
        ],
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
    this.cancelled,
    this.onCancelled,
  });

  /// The day the owner said it was cancelled.
  final DateTime? cancelled;

  /// Offered beside one that did not come when expected.
  final VoidCallback? onCancelled;

  final Subscription item;
  final Widget face;
  final DateTime today;
  final String home;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ended = item.state == SubscriptionState.ended;
    final price = amountWords(item.minor, item.currency, home);
    // The side has no room for words once they are large.
    final tight = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final took = switch (item.lastTook) {
      null => null,
      (:final minor, :final currency) => () {
        final words = 'last took ${amountWords(minor, currency, '')}';
        return Text(
          words,
          semanticsLabel: spoken(words),
          textAlign: tight ? TextAlign.start : TextAlign.end,
          style: SpendWiseType.meta,
        );
      }(),
    };
    final row = MergeSemantics(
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
                        standing(item, today, cancelled),
                        style: item.state == SubscriptionState.late
                            ? SpendWiseType.meta.copyWith(
                                color: SpendWiseColors.warning,
                              )
                            : SpendWiseType.meta,
                      ),
                      if (tight) ?took,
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
                        child: Text.rich(
                          figureSpan(
                            price,
                            style: SpendWiseType.rowStrong.copyWith(
                              color: ended
                                  ? SpendWiseColors.dim
                                  : SpendWiseColors.fg,
                            ),
                          ),
                          semanticsLabel: spoken(price),
                        ),
                      ),
                      // Said only where it is not what the reader assumes.
                      if (item.cycle != SubscriptionCycle.monthly) ...[
                        const SizedBox(height: 1),
                        Text('a ${item.cycle.unit}', style: SpendWiseType.meta),
                      ],
                      if (!tight && took != null) ...[
                        const SizedBox(height: 1),
                        took,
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
    if (onCancelled == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(left: 54, bottom: 8),
          child: TextButton(
            onPressed: onCancelled,
            style: _soft,
            child: Text(
              'Cancelled it?',
              semanticsLabel: 'I cancelled ${item.name}',
            ),
          ),
        ),
      ],
    );
  }
}

/// A small answer in a list.
ButtonStyle get _soft => TextButton.styleFrom(
  backgroundColor: SpendWiseColors.fg.withValues(alpha: .08),
  foregroundColor: SpendWiseColors.fg,
  minimumSize: const Size(56, 40),
);

/// Money taken after the owner said it was over: the one thing here worth
/// interrupting for, so it stands above everything else.
class _ChargedAgain extends StatelessWidget {
  const _ChargedAgain({
    required this.item,
    required this.charge,
    required this.account,
    required this.face,
    required this.home,
    required this.onKeep,
    required this.onCancelled,
  });

  final Subscription item;
  final SubscriptionCharge charge;
  final String? account;
  final Widget face;
  final String home;
  final VoidCallback onKeep, onCancelled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 26),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              face,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.name} ${chargedAgainWords(charge)}',
                      style: SpendWiseType.lead,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                            amountWords(charge.minor, charge.currency, home),
                            if (charge.took
                                case (:final minor, :final currency)?)
                              'took ${amountWords(minor, currency, '')}',
                          ].join(', ') +
                          (account == null ? '' : ' from $account'),
                      style: SpendWiseType.body,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: onCancelled,
                style: _soft,
                child: const Text('It is cancelled'),
              ),
              TextButton(
                onPressed: onKeep,
                style: TextButton.styleFrom(
                  foregroundColor: SpendWiseColors.dim,
                  minimumSize: const Size(48, 40),
                ),
                child: const Text('I still have it'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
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
          style: _soft,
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
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(
      top: 14,
      bottom: MediaQuery.viewPaddingOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SpendWiseTheme.gutter,
          ),
          // Nothing to read in it, so nothing answers a finger.
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: RenewalTray(
                today: renewalToday(),
                renewals: const {},
                face: (_, _) => const SizedBox.shrink(),
                held: null,
                onHold: (_) {},
                describe: (_) => '',
              ),
            ),
          ),
        ),
        const RestState(
          headline: 'No subscriptions found yet.',
          detail:
              'They are found from payments that come round at a steady '
              'price. A service that only sells subscriptions is asked about '
              'after its first payment. Anybody else takes two or three.',
        ),
      ],
    ),
  );
}
