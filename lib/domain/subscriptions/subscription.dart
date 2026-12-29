/// How often a subscription takes its money.
enum SubscriptionCycle {
  weekly('week'),
  monthly('month'),
  yearly('year');

  const SubscriptionCycle(this.unit);

  final String unit;
}

/// Whether it is still being paid, as far as the payments show.
enum SubscriptionState {
  /// Paid when expected, and the next payment is ahead.
  active,

  /// The day it usually renews has passed by more than a few days and nothing
  /// has come.
  late,

  /// A whole renewal was missed. It has probably been cancelled.
  ended,
}

/// One payment, as the finder reads it.
class SubscriptionCharge {
  const SubscriptionCharge({
    required this.id,
    required this.payee,
    required this.at,
    required this.minor,
    required this.currency,
    this.category = '',
    this.accountId,
    this.hint = '',
    this.took,
    this.sent = false,
  });

  final String id;
  final String payee;

  /// In local time.
  final DateTime at;

  /// Always positive.
  final int minor;
  final String currency;
  final String category;
  final String? accountId;

  /// The merchant as the alert printed it, which can say more than [payee]:
  /// "Company *Product Subscr" is filed as the company alone.
  final String hint;

  /// What it took from the account, where that was in another currency and is
  /// known.
  final ({int minor, String currency})? took;

  /// Sent from the account by its owner, as a transfer is, not taken by the
  /// company.
  final bool sent;
}

/// Something paid for again and again.
class Subscription {
  const Subscription({
    required this.key,
    required this.name,
    required this.cycle,
    required this.state,
    required this.charges,
    required this.nextAt,
    required this.sure,
    this.byHand = false,
  });

  /// Stays the same as more payments arrive, so an answer about it is kept.
  final String key;
  final String name;
  final SubscriptionCycle cycle;
  final SubscriptionState state;

  /// Oldest first, never empty.
  final List<SubscriptionCharge> charges;

  /// The day it is next expected, date only. Behind today when it is late.
  final DateTime nextAt;

  /// Seen to repeat, or confirmed by the owner. Otherwise it is a guess, and
  /// the screen asks.
  final bool sure;

  /// The owner pays it each time. Nothing is taken unless they do, so a day
  /// gone by without a payment is one they have yet to make.
  final bool byHand;

  /// The first and last day of the month it has come on, when it does not keep
  /// to one. A date given exactly would be a promise nobody made.
  (int, int)? get usualDays {
    if (cycle != SubscriptionCycle.monthly || charges.length < 3) return null;
    final days = [for (final charge in charges) charge.at.toLocal().day]
      ..sort();
    final spread = days.last - days.first;
    // Further apart than this it has gone round the end of a month.
    return spread < 2 || spread > 8 ? null : (days.first, days.last);
  }

  /// What it last took from the account, where that was in another currency.
  ({int minor, String currency})? get lastTook => charges.last.took;

  /// What it last charged.
  int get minor => charges.last.minor;
  String get currency => charges.last.currency;
}
