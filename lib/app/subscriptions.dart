import 'dart:convert';

import '../domain/subscriptions/subscription.dart';
import '../domain/subscriptions/subscription_finder.dart';
import '../features/shell/spendwise_view_model.dart';

const _answersKey = 'subscription_answers';
const _cancelledKey = 'subscription_cancelled';
const _byHandKey = 'subscription_by_hand';
const _remindKey = 'subscription_reminders';

typedef _Found = ({
  List<TransactionViewData> from,
  String? answers,
  String? cancelled,
  String? byHand,
  DateTime day,
  List<Subscription> list,
});

final _found = Expando<_Found>();

extension SubscriptionsFor on SpendWiseViewModel {
  /// Soonest renewal first, then those running late, then the ended.
  ///
  /// Worked out again only when the entries, an answer or the date changes.
  List<Subscription> get subscriptions {
    final from = transactions;
    final answers = uiViewPreference(_answersKey);
    final cancelled = uiViewPreference(_cancelledKey);
    final byHand = uiViewPreference(_byHandKey);
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final known = _found[this];
    if (known != null &&
        identical(known.from, from) &&
        known.answers == answers &&
        known.cancelled == cancelled &&
        known.byHand == byHand &&
        known.day == day) {
      return known.list;
    }
    final charges = [
      for (final item in from)
        if (item.kind == TransactionKind.expense &&
            !item.isLoanMovement &&
            item.category != 'Balance adjustment')
          SubscriptionCharge(
            id: item.id,
            payee: item.title,
            hint: _merchantOf(item),
            at: item.occurredAt,
            // The price is what was charged. What it cost drifts with the
            // rate, and a steady $20 would read as a price that never settles.
            minor: (item.other ?? item.amount).minorUnits.abs(),
            currency: (item.other ?? item.amount).currency,
            took: item.other == null
                ? null
                : (
                    minor: item.amount.minorUnits.abs(),
                    currency: item.amount.currency,
                  ),
            category: item.category,
            accountId: item.accountId,
            sent: item.evidence.any((said) => sentByOwner(said.body)),
          ),
    ];
    final list = List<Subscription>.unmodifiable(
      _withCancelled(
        findSubscriptions(
          charges,
          now: now,
          answers: _decode(answers),
          byHand: _decode(byHand),
        ),
        _decodeDays(cancelled),
        charges,
        day,
      ),
    );
    _found[this] = (
      from: from,
      answers: answers,
      cancelled: cancelled,
      byHand: byHand,
      day: day,
      list: list,
    );
    return list;
  }

  /// Remembers whether [key] is a subscription. [undo] forgets the answer.
  void answerSubscription(String key, bool isOne, {bool undo = false}) {
    final answers = {..._decode(uiViewPreference(_answersKey)), key: isOne};
    if (undo) answers.remove(key);
    uiSetViewPreference(_answersKey, jsonEncode(answers));
  }

  /// Remembers whether the owner pays [key] themselves.
  void paySubscriptionByHand(String key, bool byHand) {
    // As with a cancelled one, the finder only holds on to a key it has an
    // answer for.
    answerSubscription(key, true);
    uiSetViewPreference(
      _byHandKey,
      jsonEncode({..._decode(uiViewPreference(_byHandKey)), key: byHand}),
    );
    // It pays itself now, so there is nothing left to be told.
    if (!byHand && remindsOf(key)) remindOfSubscription(key, false);
  }

  /// Whether the owner asked to be told on the day [key] is due.
  bool remindsOf(String key) =>
      _decode(uiViewPreference(_remindKey))[key] ?? false;

  bool get remindsOfAny =>
      _decode(uiViewPreference(_remindKey)).containsValue(true);

  void remindOfSubscription(String key, bool on) {
    final all = {..._decode(uiViewPreference(_remindKey))};
    on ? all[key] = true : all.remove(key);
    uiSetViewPreference(_remindKey, jsonEncode(all));
  }

  /// Remembers that [key] was cancelled today. A payment after today brings
  /// it back. [undo] takes back the last time it was said.
  void cancelSubscription(String key, {bool undo = false}) {
    // The finder only holds on to a key it has an answer for, and what was
    // cancelled was certainly one.
    if (!undo) answerSubscription(key, true);
    final all = _decodeDays(uiViewPreference(_cancelledKey));
    final now = DateTime.now();
    final days = [...?all[key]];
    if (!undo) {
      days.add(DateTime(now.year, now.month, now.day));
    } else if (days.isNotEmpty) {
      days.removeLast();
    }
    all[key] = days;
    uiSetViewPreference(
      _cancelledKey,
      jsonEncode({
        for (final MapEntry(:key, :value) in all.entries)
          if (value.isNotEmpty)
            key: [
              for (final day in value) day.toIso8601String().substring(0, 10),
            ],
      }),
    );
  }

  /// The day the owner last said it was cancelled.
  DateTime? subscriptionCancelledOn(String key) =>
      _decodeDays(uiViewPreference(_cancelledKey))[key]?.last;

  /// What [item] would be filed under as a subscription, or an empty string
  /// when nobody can tell who was paid.
  String subscriptionKeyOf(TransactionViewData item) {
    final own = subscriptionKeyFor(item.title);
    return own.isEmpty ? subscriptionKeyFor(_merchantOf(item)) : own;
  }
}

/// The first payment taken after [cancelled], the day it was said to be over.
/// One on that day was already on its way.
SubscriptionCharge? chargedSince(
  Iterable<SubscriptionCharge> charges,
  DateTime cancelled,
) => charges
    .where(
      (charge) => DateTime(
        charge.at.year,
        charge.at.month,
        charge.at.day,
      ).isAfter(cancelled),
    )
    .firstOrNull;

/// What the owner cancelled is over from the day they said so, whatever its
/// dates suggest, unless it has taken money since.
List<Subscription> _withCancelled(
  List<Subscription> found,
  Map<String, List<DateTime>> cancelled,
  List<SubscriptionCharge> charges,
  DateTime today,
) {
  if (cancelled.isEmpty) return found;
  Subscription read(Subscription item) {
    final day = cancelled[item.key]?.last;
    if (day == null || chargedSince(item.charges, day) != null) return item;
    // After a long gap the finder no longer ties a payment to what came
    // before. Here that payment is the very thing being watched for.
    final own = {for (final charge in item.charges) charge.id};
    final again = [
      for (final charge in charges)
        if (!own.contains(charge.id) &&
            charge.currency == item.currency &&
            (charge.minor - item.minor).abs() * 2 <= item.minor &&
            (subscriptionKeyFor(charge.payee) == item.key ||
                subscriptionKeyFor(charge.hint) == item.key) &&
            chargedSince([charge], day) != null)
          charge,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final last = again.lastOrNull?.at;
    final next = last == null
        ? item.nextAt
        : switch (item.cycle) {
            SubscriptionCycle.weekly => DateTime(
              last.year,
              last.month,
              last.day + 7,
            ),
            SubscriptionCycle.monthly => _monthOn(last, 1),
            SubscriptionCycle.yearly => _monthOn(last, 12),
          };
    return Subscription(
      key: item.key,
      name: item.name,
      cycle: item.cycle,
      state: last == null
          ? SubscriptionState.ended
          : next.isBefore(today)
          ? SubscriptionState.late
          : SubscriptionState.active,
      charges: List.unmodifiable([...item.charges, ...again]),
      nextAt: next,
      sure: true,
      byHand: item.byHand,
    );
  }

  return [for (final item in found) read(item)]..sort((a, b) {
    final byState = a.state.index.compareTo(b.state.index);
    if (byState != 0) return byState;
    final byDay = a.nextAt.compareTo(b.nextAt);
    return byDay != 0 ? byDay : a.key.compareTo(b.key);
  });
}

DateTime _monthOn(DateTime day, int months) {
  final last = DateTime(day.year, day.month + months + 1, 0);
  return day.day > last.day
      ? last
      : DateTime(day.year, day.month + months, day.day);
}

Map<String, List<DateTime>> _decodeDays(String? stored) {
  if (stored == null) return {};
  try {
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(stored) as Map<String, dynamic>).entries)
        if (value is List && value.isNotEmpty)
          key: [for (final day in value) DateTime.parse(day as String)],
    };
  } on Object {
    return {};
  }
}

Map<String, bool> _decode(String? stored) {
  if (stored == null) return const {};
  try {
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(stored) as Map<String, dynamic>).entries)
        if (value is bool) key: value,
    };
  } on Object {
    return const {};
  }
}

/// Whether an alert is of money its owner sent. A company taking its own is a
/// card payment or a debit, and never worded like this.
bool sentByOwner(String alert) => _sent.hasMatch(alert);

final _sent = RegExp(
  r'\bsent to\b|\btransferred to\b|\braast\b',
  caseSensitive: false,
);

/// "You spent Rs. 100 online at MERCHANT +1555... Us."
final _merchant = RegExp(
  r'\bat\s+([A-Za-z].*?)(?=\s+\+?\d{5,}|\s{3,}|[.,]\s|\.?$|\s+(?:as|on|from|via)\s)',
  caseSensitive: false,
  multiLine: true,
);

String _merchantOf(TransactionViewData item) =>
    item.evidence
        .map(
          (evidence) => _merchant.firstMatch(evidence.body)?.group(1)?.trim(),
        )
        .firstWhere((said) => said != null, orElse: () => null) ??
    '';
