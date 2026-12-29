import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/subscriptions.dart';
import '../../domain/subscriptions/subscription.dart';
import '../shell/spendwise_view_model.dart';
import 'renewals.dart';

/// How many of its days each one is given ahead of time. The app may not be
/// opened between one and the next, and a reminder that stops by itself is
/// worse than none.
const _ahead = 3;

/// What Android is handed for the mornings to come: only what is asked for,
/// and only while it is still the owner's to pay.
List<Map<String, Object>> remindersFor(SpendWiseViewModel model) {
  if (!model.remindsOfAny) return const [];
  final home = model.homeCurrency;
  final today = renewalToday();
  return [
    for (final item in subscriptionsOf(model))
      if (item.byHand &&
          item.state != SubscriptionState.ended &&
          model.remindsOf(item.key))
        {
          'key': item.key,
          'title': '${item.name} is yours to pay today',
          'text':
              'Last time '
              '${amountWords(item.charges.last.minor, item.charges.last.currency, home)}'
              ', on ${DateFormat('d MMM').format(item.charges.last.at)}',
          'days': [
            for (final day in _days(item, today))
              DateFormat('yyyy-MM-dd').format(day),
          ],
        },
  ];
}

Iterable<DateTime> _days(Subscription item, DateTime today) sync* {
  var at = item.nextAt;
  for (var found = 0; found < _ahead; at = renewalAfter(item, at)) {
    if (daysUntil(at, today) < 0) continue;
    found++;
    yield at;
  }
}
