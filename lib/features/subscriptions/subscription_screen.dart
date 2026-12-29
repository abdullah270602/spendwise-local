import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/subscriptions.dart';
import '../../app/theme.dart';
import '../../domain/subscriptions/subscription.dart';
import '../../platform/reminder_bridge.dart';
import '../../widgets/currency_kit.dart' show typeStacks;
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart' show Reveal;
import '../transactions/entry_row.dart';
import '../transactions/entry_sheets.dart' show changeReceipt;
import '../transactions/transaction_details_screen.dart';
import 'renewals.dart';
import 'subscription_answers.dart';
import 'subscription_face.dart';
import 'subscriptions_screen.dart';

/// One subscription: when it renews, what it costs, and every payment behind
/// both.
class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({
    super.key,
    required this.viewModel,
    required this.item,
  });

  final SpendWiseViewModel viewModel;

  /// As it was when opened. The ledger is asked again for how it stands.
  final Subscription item;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => _page(
        context,
        subscriptionsOf(viewModel)
                .where((other) => other.key == item.key)
                .firstOrNull ??
            item,
      ),
    ),
  );

  Widget _page(BuildContext context, Subscription item) {
    final today = renewalToday();
    final home = viewModel.homeCurrency;
    final faces = SubscriptionFaces(viewModel);
    final entries = {
      for (final entry in viewModel.transactions) entry.id: entry,
    };
    final charges = item.charges.reversed.toList();
    final price = _priceChange(item, home);
    final account = faces.account(item);
    final ended = item.state == SubscriptionState.ended;
    final cancelled = viewModel.subscriptionCancelledOn(item.key);
    final again = chargedAgain(viewModel, item);
    String day(SubscriptionCharge charge) =>
        DateFormat(charge.at.year == today.year ? 'EEE d MMM' : 'd MMM yyyy')
            .format(charge.at);
    final since = item.charges.first.at;
    final waiting = {
      for (final charge in charges)
        if (entries[charge.id]?.uncounted ?? false) charge.id,
    };
    final paid = _total(item, waiting);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        6,
        SpendWiseTheme.gutter,
        32 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            faces.of(item, size: 52),
            const SizedBox(width: 16),
            Expanded(child: Text(item.name, style: SpendWiseType.title)),
          ],
        ),
        const SizedBox(height: 22),
        Eyebrow('A ${item.cycle.unit}'),
        const SizedBox(height: 4),
        CostFigure(
          cost: [(currency: item.currency, minor: item.minor)],
          home: home,
        ),
        const SizedBox(height: 6),
        Text(
          switch (item.state) {
            SubscriptionState.active => _ahead(item, today),
            _ => standing(item, today, cancelled),
          },
          style: SpendWiseType.lead.copyWith(
            color: item.state == SubscriptionState.late
                ? SpendWiseColors.warning
                : null,
          ),
        ),
        if (again != null) ...[
          const SizedBox(height: 2),
          Text(
            toBeginningOfSentenceCase(chargedAgainWords(again)),
            style: SpendWiseType.row.copyWith(color: SpendWiseColors.warning),
          ),
        ],
        if (item.lastTook case (:final minor, :final currency)?) ...[
          const SizedBox(height: 2),
          _took(minor, currency, account?.name),
        ],
        if (price != null) ...[
          const SizedBox(height: 2),
          Text(price, style: SpendWiseType.body),
        ],
        const SizedBox(height: 22),
        _Fact(
          'Paid so far',
          // Named wherever it is not the currency of the price above it.
          paid.isEmpty
              ? 'Not counted yet'
              : costWords(paid, item.currency == home ? home : ''),
          [
            'since ${DateFormat('MMM yyyy').format(since)}',
            if (paid.isNotEmpty && waiting.isNotEmpty)
              '${waiting.length} not counted yet',
          ].join(', '),
        ),
        if (!ended && item.cycle != SubscriptionCycle.yearly)
          _Fact(
            'A year, at this price',
            amountWords(perYear(item), item.currency, home),
          ),
        if (account != null) _Fact('Paid from', account.name),
        if (item.usualDays case (final first, final last)?)
          _Fact('Usual days', '$first to $last'),
        if (!ended) _HowPaid(item, viewModel),
        Reveal(
          child: !ended && item.byHand
              ? _TellMe(key: ValueKey(item.key), item, viewModel)
              : null,
        ),
        const SizedBox(height: 26),
        Eyebrow(
          charges.length == 1 ? '1 payment' : '${charges.length} payments',
        ),
        const SizedBox(height: 4),
        for (final charge in charges)
          if (entries[charge.id] case final entry?
              when charge.took != null || charge.currency != home)
            EntryRow(
              key: ValueKey(charge.id),
              viewModel: viewModel,
              entry: entry,
              name: day(charge),
              meta: '',
            )
          else
            Builder(
              key: ValueKey(charge.id),
              builder: (row) => RegisterRow(
                name: day(charge),
                meta: '',
                amount: amountWords(charge.minor, charge.currency, home),
                amountColor: SpendWiseColors.spend,
                onTap: switch (entries[charge.id]) {
                  null => null,
                  final entry => () => Navigator.push(
                    row,
                    growRoute<void>(
                      row,
                      (_) => TransactionDetailsScreen(
                        viewModel: viewModel,
                        transaction: entry,
                      ),
                    ),
                  ),
                },
              ),
            ),
        const SizedBox(height: 18),
        if (cancelled == null || again != null)
          _action(
            'I cancelled this',
            () => sayCancelled(context, viewModel, item),
          ),
        if (cancelled != null)
          _action(
            'I still have this',
            () => keepSubscription(context, viewModel, item),
          ),
        _action('Not a subscription', () => _refuse(context, item)),
      ],
    );
  }

  Widget _action(String label, VoidCallback onPressed) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: SpendWiseColors.dim,
        padding: EdgeInsets.zero,
        minimumSize: const Size(48, 48),
      ),
      child: Text(label),
    ),
  );

  /// "Renews Fri 9 Jan, in 15 days".
  static String _ahead(Subscription item, DateTime today) {
    final days = daysUntil(item.nextAt, today);
    return days < 2
        ? standing(item, today)
        : '${standing(item, today)}, in $days days';
  }

  /// What has gone from the accounts, which is not what was charged where the
  /// two are in different currencies. Nobody knows it yet for [waiting].
  static Cost _total(Subscription item, Set<String> waiting) {
    final sums = <String, int>{};
    for (final charge in item.charges) {
      if (waiting.contains(charge.id)) continue;
      final (:minor, :currency) =
          charge.took ?? (minor: charge.minor, currency: charge.currency);
      sums[currency] = (sums[currency] ?? 0) + minor;
    }
    return [
      for (final MapEntry(:key, :value) in sums.entries)
        (currency: key, minor: value),
    ];
  }

  Widget _took(int minor, String currency, String? account) {
    final words =
        'Last took ${amountWords(minor, currency, '')}'
        '${account == null ? '' : ' from $account'}';
    return Text(
      words,
      semanticsLabel: spoken(words),
      style: SpendWiseType.body,
    );
  }

  /// The last time its price moved: which way, from what, and when.
  static String? _priceChange(Subscription item, String home) {
    final charges = item.charges;
    for (var i = charges.length - 1; i > 0; i--) {
      final now = charges[i], before = charges[i - 1];
      if (now.currency != before.currency) return null;
      if (now.minor == before.minor) continue;
      return '${now.minor > before.minor ? 'Up' : 'Down'} from '
          '${amountWords(before.minor, before.currency, home)} '
          'on ${DateFormat('d MMM yyyy').format(now.at)}';
    }
    return null;
  }

  void _refuse(BuildContext context, Subscription item) {
    final messenger = ScaffoldMessenger.of(context);
    final model = viewModel;
    answerFor(model, item.key, false);
    Navigator.pop(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        changeReceipt(
          '${item.name} is no longer counted as a subscription.',
          onUndo: () => answerFor(model, item.key, true),
        ),
      );
  }
}

/// Whether it takes its money or waits to be paid, and the way to say which.
class _HowPaid extends StatelessWidget {
  const _HowPaid(this.item, this.viewModel);

  final Subscription item;
  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final stacked = typeStacks(context);
    final label = Text('Payment', style: SpendWiseType.body);
    final toggle = ViewToggle(
      options: const ['Automatic', 'Manual'],
      spoken: const ['Paid automatically', 'Paid manually, by you'],
      selected: item.byHand ? 1 : 0,
      onSelected: (i) => viewModel.paySubscriptionByHand(item.key, i == 1),
      wide: stacked,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (stacked) ...[
            label,
            toggle,
          ] else
            Row(
              children: [
                Expanded(child: label),
                toggle,
              ],
            ),
          Text(
            item.byHand
                ? 'You pay it. Home says when it is due or unpaid.'
                : 'It takes the money itself.',
            style: SpendWiseType.meta,
          ),
        ],
      ),
    );
  }
}

/// The one notification the app sends, for one payment, if it is wanted.
class _TellMe extends StatefulWidget {
  const _TellMe(this.item, this.viewModel, {super.key});

  final Subscription item;
  final SpendWiseViewModel viewModel;

  @override
  State<_TellMe> createState() => _TellMeState();
}

class _TellMeState extends State<_TellMe> with WidgetsBindingObserver {
  static const _bridge = ReminderBridge();

  /// Android will not show it: refused just now, or turned off since.
  bool _blocked = false;

  bool get _on => widget.viewModel.remindsOf(widget.item.key);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_on) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the settings, perhaps with a different answer.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && (_on || _blocked)) _check();
  }

  Future<void> _check() async {
    final allowed = await _bridge.allowed();
    if (mounted) setState(() => _blocked = !allowed);
  }

  Future<void> _set(bool on) async {
    final model = widget.viewModel;
    model.remindOfSubscription(widget.item.key, on);
    if (!on) {
      setState(() => _blocked = false);
      return;
    }
    final allowed = await _bridge.ask();
    if (!allowed) model.remindOfSubscription(widget.item.key, false);
    if (mounted) setState(() => _blocked = !allowed);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SwitchListTile(
        value: _on,
        onChanged: _set,
        contentPadding: EdgeInsets.zero,
        title: Text('Tell me on the day', style: SpendWiseType.body),
        subtitle: Text('Once, at 9 in the morning', style: SpendWiseType.meta),
      ),
      Reveal(
        child: _blocked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notifications are off for SpendWise, so it cannot tell '
                    'you.',
                    style: SpendWiseType.meta.copyWith(
                      color: SpendWiseColors.warning,
                    ),
                  ),
                  TextButton(
                    onPressed: _bridge.openSettings,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('Turn them on in settings'),
                  ),
                ],
              )
            : null,
      ),
    ],
  );
}

/// A name for a fact and the fact, with when it was under it.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, [this.note]);

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    // A figure that names its currency is too long for half a line of large
    // text, and is never broken in two.
    final under =
        value.contains('\u00A0') &&
        MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final align = under ? TextAlign.start : TextAlign.end;
    final name = Text(label, style: SpendWiseType.body);
    final fact = Column(
      crossAxisAlignment: under
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text.rich(
          figureSpan(
            value,
            style: SpendWiseType.rowStrong.copyWith(color: SpendWiseColors.fg),
          ),
          semanticsLabel: spoken(value),
          textAlign: align,
        ),
        if (note case final note?)
          Text(note, textAlign: align, style: SpendWiseType.meta),
      ],
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: under
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, fact],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: name),
                  const SizedBox(width: 16),
                  Expanded(child: fact),
                ],
              ),
      ),
    );
  }
}
