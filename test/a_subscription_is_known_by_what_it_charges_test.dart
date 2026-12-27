import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/subscriptions/subscription_screen.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';
import 'package:spendwise/features/transactions/cost_sheet.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// Something charged in dollars and paid in rupees: twenty dollars is its
/// price, and what that took is said beside it.
void main() {
  setUpAll(loadLetters);

  final today = DateTime.now();
  DateTime back(int months) =>
      DateTime(today.year, today.month - months, today.day.clamp(1, 28));

  /// Three payments of 20 dollars at three rates, and one plain rupee one
  /// each month. The last cost is left unsaid when [waiting].
  LocalLedger ledger({bool waiting = false, int scale = 1}) {
    final (:ledger, :bank, wallet: _) = purse();
    for (final (months, cost) in [(3, 558400), (2, 558800), (1, 560000)]) {
      final id = charge(
        ledger,
        bank,
        2000 * scale,
        name: 'OpenAI',
        at: back(months),
      );
      charge(
        ledger,
        bank,
        34900,
        currency: 'PKR',
        name: 'Spotify',
        at: back(months),
      );
      if (waiting && months == 1) continue;
      ledger.priceTransaction(id, Money(minorUnits: cost * scale));
    }
    return ledger;
  }

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    bool page = false,
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => page
        ? SubscriptionScreen(
            viewModel: model,
            item: model.subscriptions.firstWhere((it) => it.currency == 'USD'),
          )
        : SubscriptionsScreen(viewModel: model),
    text: text,
    height: 2000,
  );

  testWidgets('a month is one figure for each currency', (tester) async {
    await open(tester, ledger());
    expect(find.text(joined('PKR 349')), findsOneWidget);
    // The month's, and the row's.
    expect(find.text(joined('USD 20')), findsNWidgets(2));
    expect(find.text(joined('last took PKR 5,600')), findsOneWidget);
    expect(find.text('349'), findsOneWidget, reason: 'a row in the home one');
  });

  testWidgets('its page keeps the price and the cost apart', (tester) async {
    await open(tester, ledger(), page: true);
    expect(
      find.text(joined('Last took PKR 5,600 from Everyday Bank')),
      findsOneWidget,
    );
    expect(find.text(joined('PKR 16,772')), findsOneWidget);
    expect(find.text(joined('USD 240')), findsOneWidget);
    expect(find.text('−5,584'), findsOneWidget);
    // Three rates and one price.
    expect(find.textContaining('Up from'), findsNothing);
    expect(find.textContaining('Down from'), findsNothing);
  });

  testWidgets('a payment nobody knows the cost of can be answered there', (
    tester,
  ) async {
    await open(tester, ledger(waiting: true), page: true);
    expect(find.text(joined('PKR 11,172')), findsOneWidget);
    expect(find.textContaining('1 not counted yet'), findsOneWidget);
    await tester.touch(find.text('Add cost'));
    expect(find.byType(CostSheet), findsOneWidget);
  });

  testWidgets('both fit at any size of text, with long amounts', (
    tester,
  ) async {
    for (final text in [1.0, 1.3, 2.0]) {
      for (final page in [true, false]) {
        await open(tester, ledger(scale: 9999), page: page, text: text);
        expect(tester.takeException(), isNull, reason: 'at $text');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
