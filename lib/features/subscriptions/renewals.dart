import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:intl/intl.dart';

import '../../app/money_words.dart';
import '../../app/subscriptions.dart';
import '../../domain/subscriptions/subscription.dart';
import '../shell/spendwise_view_model.dart';

/// Invented subscriptions, answers and a fixed day, for tests and pictures.
@visibleForTesting
List<Subscription> Function()? debugSubscriptions;
@visibleForTesting
void Function(String key, bool isOne, {bool undo})? debugAnswer;
@visibleForTesting
DateTime? debugToday;

List<Subscription> subscriptionsOf(SpendWiseViewModel model) =>
    debugSubscriptions?.call() ?? model.subscriptions;

void answerFor(
  SpendWiseViewModel model,
  String key,
  bool isOne, {
  bool undo = false,
}) => (debugAnswer ?? model.answerSubscription)(key, isOne, undo: undo);

/// A payment taken after the owner said it was cancelled.
SubscriptionCharge? chargedAgain(SpendWiseViewModel model, Subscription item) =>
    switch (model.subscriptionCancelledOn(item.key)) {
      final day? when item.state != SubscriptionState.ended => chargedSince(
        item.charges,
        day,
      ),
      _ => null,
    };

/// "Netflix charged again on 10 Jan, after you cancelled", without the name.
String chargedAgainWords(SubscriptionCharge charge) =>
    'charged again on ${DateFormat('d MMM').format(charge.at)}, '
    'after you cancelled';

DateTime renewalToday() => debugToday ?? DateUtils.dateOnly(DateTime.now());

/// Known to be one, and still being paid as far as anybody can tell.
bool isKept(Subscription item) =>
    item.sure && item.state != SubscriptionState.ended;

/// Known to be one, with its next payment ahead.
bool isAhead(Subscription item) =>
    item.sure && item.state == SubscriptionState.active;

/// Whole days, whatever the clocks did in between.
int daysUntil(DateTime day, DateTime today) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

/// The renewal after [at].
DateTime renewalAfter(Subscription item, DateTime at) {
  if (item.cycle == SubscriptionCycle.weekly) {
    return DateTime(at.year, at.month, at.day + 7);
  }
  final months = item.cycle == SubscriptionCycle.monthly ? 1 : 12;
  // One taken on the 31st comes on the 28th in February and goes back after.
  final last = DateUtils.getDaysInMonth(at.year, at.month) == at.day;
  final usual = item.charges.last.at.day;
  final day = last && usual > at.day ? usual : at.day;
  final to = DateTime(at.year, at.month + months);
  final most = DateUtils.getDaysInMonth(to.year, to.month);
  return DateTime(to.year, to.month, day < most ? day : most);
}

/// What renews on each of the next [days] days, by how far off the day is.
/// A guess is given its likely day too; it is for the caller to tell it apart.
Map<int, List<Subscription>> renewalsAhead(
  Iterable<Subscription> items,
  DateTime today,
  int days,
) {
  final found = <int, List<Subscription>>{};
  for (final item in items.where(
    (item) => item.state == SubscriptionState.active,
  )) {
    var at = item.nextAt;
    while (daysUntil(at, today) < days) {
      final day = daysUntil(at, today);
      // Still inside its few days' grace: it is expected from today on.
      (found[day < 0 ? 0 : day] ??= []).add(item);
      at = renewalAfter(item, at);
    }
  }
  return found;
}

int perYear(Subscription item) =>
    item.minor *
    switch (item.cycle) {
      SubscriptionCycle.weekly => 52,
      SubscriptionCycle.monthly => 12,
      SubscriptionCycle.yearly => 1,
    };

/// Added up by currency, never across them. The one the accounts are kept in
/// comes first.
typedef Cost = List<({String currency, int minor})>;

Cost _add(
  Iterable<Subscription> items,
  String home,
  int Function(Subscription) of,
) {
  final sums = <String, int>{};
  for (final item in items) {
    sums.update(item.currency, (v) => v + of(item), ifAbsent: () => of(item));
  }
  return [
    if (sums.remove(home) case final minor?) (currency: home, minor: minor),
    for (final MapEntry(:key, :value) in sums.entries)
      (currency: key, minor: value),
  ];
}

/// What [items] take in a month: a yearly one is a twelfth of its price, a
/// weekly one 52 weeks over twelve months.
Cost costAMonth(Iterable<Subscription> items, String home) => [
  for (final (:currency, :minor) in _add(items, home, perYear))
    (currency: currency, minor: (minor / 12).round()),
];

Cost costOf(Iterable<Subscription> items, String home) =>
    _add(items, home, (item) => item.minor);

/// Small sums keep their cents; "19" for 19.99 would be a lie.
bool showsCents(int minor) => minor < 100000;

/// A price, naming its currency unless it is the home one.
String amountWords(int minor, String currency, String home) =>
    (currency == home ? formatAmount : formatMoney)(
      MoneyViewData(minor, currency: currency),
      cents: showsCents(minor),
    );

/// A home of '' names them all.
String costWords(Cost cost, String home) => [
  for (final (:currency, :minor) in cost)
    amountWords(minor, currency, cost.length > 1 ? '' : home),
].join(' and ');

/// "today", "tomorrow", "Fri 9 Jan", and the year once it could be mistaken.
String whenWords(DateTime day, DateTime today) =>
    switch (daysUntil(day, today)) {
      0 => 'today',
      1 => 'tomorrow',
      final days when days.abs() > 300 => DateFormat('d MMM yyyy').format(day),
      _ => DateFormat('EEE d MMM').format(day),
    };

/// "Netflix", "Netflix and Spotify", "Netflix and 2 more".
String namesOf(List<Subscription> items) => switch (items) {
  [final only] => only.name,
  [final first, final second] => '${first.name} and ${second.name}',
  _ => '${items.first.name} and ${items.length - 1} more',
};

/// Where it stands, in one line. [cancelled] is the day the owner said so.
String standing(
  Subscription item,
  DateTime today, [
  DateTime? cancelled,
]) => switch (item.state) {
  SubscriptionState.active when item.byHand =>
    'You pay ${whenWords(item.nextAt, today)}',
  SubscriptionState.late when item.byHand => toBeginningOfSentenceCase(
    unpaidWords(item),
  ),
  SubscriptionState.active =>
    daysUntil(item.nextAt, today) < 0
        ? 'Due ${whenWords(item.nextAt, today)}'
        : item.usualDays != null && daysUntil(item.nextAt, today) > 1
        ? 'Renews around ${whenWords(item.nextAt, today)}'
        : 'Renews ${whenWords(item.nextAt, today)}',
  SubscriptionState.late =>
    'Expected ${DateFormat('d MMM').format(item.nextAt)}, not seen',
  SubscriptionState.ended =>
    cancelled == null
        ? 'Looks cancelled'
        : 'Cancelled ${DateFormat(cancelled.year == today.year ? 'd MMM' : 'd MMM yyyy').format(cancelled)}',
};

/// "was due 3 Jan, not paid yet", of one the owner pays themselves.
String unpaidWords(Subscription item) =>
    'was due ${DateFormat('d MMM').format(item.nextAt)}, not paid yet';

/// "renews", or that somebody has to do something about it.
String comesWords(List<Subscription> items) {
  final one = items.length == 1;
  if (items.every((item) => item.byHand)) {
    return one ? 'is yours to pay' : 'are yours to pay';
  }
  if (items.any((item) => item.byHand)) return 'are due';
  return one ? 'renews' : 'renew';
}

/// The next day anything renews, and what does. One a few days behind is
/// expected from today on, which is where the tray puts it.
(DateTime, List<Subscription>)? nextRenewal(
  Iterable<Subscription> items,
  DateTime today,
) {
  DateTime day(Subscription item) =>
      item.nextAt.isBefore(today) ? today : item.nextAt;
  final ahead = items.where(isAhead).toList()
    ..sort((a, b) => a.nextAt.compareTo(b.nextAt));
  if (ahead.isEmpty) return null;
  final at = day(ahead.first);
  return (at, [...ahead.where((item) => day(item) == at)]);
}

/// "renews tomorrow", or "are due now" once a usual day has gone by.
String renewsWhen(List<Subscription> items, DateTime at, DateTime today) {
  final one = items.length == 1;
  return items.any((item) => item.nextAt.isBefore(today))
      ? '${one ? 'is' : 'are'} due now'
      : '${comesWords(items)} ${whenWords(at, today)}';
}
