import 'package:spendwise/domain/subscriptions/subscription.dart';

/// Invented subscriptions, around one invented Wednesday.
final trayToday = DateTime(2026, 1, 7);

Subscription sub(
  String name,
  int minor,
  DateTime nextAt, {
  SubscriptionCycle cycle = SubscriptionCycle.monthly,
  SubscriptionState state = SubscriptionState.active,
  bool sure = true,
  int payments = 6,
  int? before,
  int rises = 1,
  String currency = 'PKR',
  String? accountId,
  String? chargeId,
}) => Subscription(
  key: name.toLowerCase(),
  name: name,
  cycle: cycle,
  state: state,
  nextAt: nextAt,
  sure: sure,
  charges: [
    for (var back = payments; back > 0; back--)
      SubscriptionCharge(
        id: back == 1 && chargeId != null ? chargeId : '$name $back',
        payee: name,
        at: switch (cycle) {
          SubscriptionCycle.weekly => nextAt.subtract(Duration(days: 7 * back)),
          SubscriptionCycle.monthly => DateTime(
            nextAt.year,
            nextAt.month - back,
            nextAt.day,
            9,
          ),
          SubscriptionCycle.yearly => DateTime(
            nextAt.year - back,
            nextAt.month,
            nextAt.day,
            9,
          ),
        },
        minor: before != null && back > rises ? before : minor,
        currency: currency,
        category: 'Subscriptions & digital services',
        accountId: accountId,
      ),
  ],
);

DateTime _jan(int day) => DateTime(2026, 1, day);

List<Subscription> twelve([String? account]) => [
  sub('Netflix', 110000, _jan(8), before: 80000, accountId: account),
  sub('Spotify', 34900, _jan(12), accountId: account),
  sub('YouTube Premium', 47900, _jan(12), accountId: account),
  sub('Claude.ai', 560000, _jan(15), accountId: account),
  sub('Google One', 60000, _jan(19)),
  sub('Notion', 280000, _jan(22)),
  sub('Figma', 420000, _jan(22), accountId: account),
  sub('GitHub', 112000, _jan(22)),
  sub('Riverside Gym', 450000, DateTime(2026, 2, 1), accountId: account),
  sub(
    'Adobe',
    1800000,
    DateTime(2026, 5, 14),
    cycle: SubscriptionCycle.yearly,
    payments: 2,
  ),
  sub(
    'Canva',
    150000,
    DateTime(2025, 12, 28),
    state: SubscriptionState.late,
    accountId: account,
  ),
  sub('Tapmad', 25000, DateTime(2025, 10, 3), state: SubscriptionState.ended),
];

List<Subscription> few() => [
  sub('Netflix', 110000, _jan(29)),
  sub('Spotify', 34900, _jan(31)),
];

/// Nothing for months.
List<Subscription> far() => [
  sub(
    'Adobe',
    1800000,
    DateTime(2026, 5, 14),
    cycle: SubscriptionCycle.yearly,
    payments: 2,
  ),
];

List<Subscription> asks() => [
  sub('Apple.com/bill', 90000, _jan(24), sure: false, payments: 1),
  sub('Orchard Meal Box', 180000, _jan(10), sure: false, payments: 2),
];

/// Two currencies, a weekly one, and five on one day.
List<Subscription> currencies() => [
  sub('Harbour Milk', 90000, _jan(9), cycle: SubscriptionCycle.weekly),
  sub('OpenAI', 2000, _jan(20), currency: 'USD'),
  sub('Cursor', 2000, _jan(20), currency: 'USD'),
  sub('Netflix', 110000, _jan(20)),
  sub('Spotify', 34900, _jan(20)),
  sub('Discord', 999, _jan(20), currency: 'USD'),
];
