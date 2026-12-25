import 'dart:convert';

import '../domain/subscriptions/subscription.dart';
import '../domain/subscriptions/subscription_finder.dart';
import '../features/shell/spendwise_view_model.dart';

const _answersKey = 'subscription_answers';

typedef _Found = ({
  List<TransactionViewData> from,
  String? answers,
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
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final known = _found[this];
    if (known != null &&
        identical(known.from, from) &&
        known.answers == answers &&
        known.day == day) {
      return known.list;
    }
    final list = List<Subscription>.unmodifiable(
      findSubscriptions(
        [
          for (final item in from)
            if (item.kind == TransactionKind.expense &&
                !item.isLoanMovement &&
                item.category != 'Balance adjustment')
              SubscriptionCharge(
                id: item.id,
                payee: item.title,
                hint: _merchantOf(item),
                at: item.occurredAt,
                minor: item.amount.minorUnits.abs(),
                currency: item.amount.currency,
                category: item.category,
                accountId: item.accountId,
              ),
        ],
        now: now,
        answers: _decode(answers),
      ),
    );
    _found[this] = (from: from, answers: answers, day: day, list: list);
    return list;
  }

  /// Remembers whether [key] is a subscription.
  void answerSubscription(String key, bool isOne) => uiSetViewPreference(
    _answersKey,
    jsonEncode({..._decode(uiViewPreference(_answersKey)), key: isOne}),
  );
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
