import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// The line over each day: which day, in the words somebody would use, and
/// what went out on it.
void main() {
  setUpAll(loadLetters);

  final noon = DateTime(2026, 11, 18, 12);
  DateTime at(int day, [int hour = 9]) => DateTime(2026, 11, day, hour);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    DateTime Function()? now,
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => ListenableBuilder(
      listenable: model,
      builder: (_, _) => LedgerScreen(viewModel: model, now: now ?? () => noon),
    ),
    text: text,
    height: 1200,
  );

  String over(WidgetTester tester, String day) => tester
      .widget<RegisterDay>(
        find.ancestor(of: find.text(day), matching: find.byType(RegisterDay)),
      )
      .total;

  testWidgets('it says what went out, and nothing else', (tester) async {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    final savings = ledger.addAccount(
      name: 'Put by',
      type: AccountType.savings,
      openingBalanceMinor: 0,
    );
    void rupees(int minor, int day, {bool came = false, String? to}) => charge(
      ledger,
      bank,
      minor,
      currency: 'PKR',
      at: at(day),
      to: to,
      kind: came ? TransactionKind.income : TransactionKind.expense,
    );
    // Today: a salary, two payments, a move, and money in dollars.
    rupees(9000000, 18, came: true);
    rupees(150000, 18);
    rupees(24000, 18);
    rupees(500000, 18, to: savings);
    charge(ledger, bank, 2000, at: at(18), name: 'Waiting');
    charge(ledger, wallet!, 1500, at: at(18));
    // Yesterday only money came, twice.
    rupees(100000, 17, came: true);
    rupees(200000, 17, came: true);
    // One entry, which says it itself.
    rupees(70000, 16);
    // A salary and one payment.
    rupees(300000, 15, came: true);
    rupees(12500, 15);

    await open(tester, ledger);
    expect(over(tester, 'Today'), '−1,740');
    expect(over(tester, 'Yesterday'), '');
    expect(over(tester, 'Mon 16'), '');
    expect(over(tester, 'Sun 15'), '−125');
    // The same rule as the figure at the top.
    expect(find.text('2,565'), findsOneWidget);
  });

  testWidgets('today turns into yesterday at midnight, while it is open', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 1000, currency: 'PKR', at: at(18));
    var now = DateTime(2026, 11, 18, 23, 59, 30);
    await open(tester, ledger, now: () => now);
    expect(find.text('Today'), findsOneWidget);
    now = DateTime(2026, 11, 19);
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('Today'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Today'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);
    // And again the night after.
    now = DateTime(2026, 11, 20);
    await tester.pump(const Duration(days: 1));
    expect(find.text('Wed 18'), findsOneWidget);
  });

  testWidgets('it fits at twice the size', (tester) async {
    final (:ledger, :bank, wallet: _) = purse();
    for (final day in [17, 18]) {
      charge(ledger, bank, 1234567800, currency: 'PKR', at: at(day));
      charge(ledger, bank, 1234567800, currency: 'PKR', at: at(day));
    }
    await open(tester, ledger, text: 2);
    expect(tester.takeException(), isNull);
    expect(over(tester, 'Yesterday'), '−24,691,356');
  });

  group('a search', () {
    LocalLedger year() {
      final (:ledger, :bank, :wallet) = purse(wallet: true);
      void pay(
        String name,
        int minor,
        DateTime when, {
        String currency = 'PKR',
        bool came = false,
      }) => charge(
        ledger,
        currency == 'PKR' ? bank : wallet!,
        minor,
        currency: currency,
        name: name,
        at: when,
        kind: came ? TransactionKind.income : TransactionKind.expense,
      );
      pay('Corner Bakery', 540000, at(18));
      pay('Corner Bakery', 120050, at(4));
      pay('Corner Bakery', 80000, DateTime(2026, 10, 9));
      pay('Corner Bakery', 30000, DateTime(2026, 10, 9), came: true);
      pay('Corner Bakery', 54000, DateTime(2025, 10, 2));
      pay('Corner Bakery', 1500, DateTime(2026, 9, 3), currency: 'USD');
      pay('Harbour Books', 154000, at(2));
      return ledger;
    }

    Future<void> look(WidgetTester tester, String words) async {
      if (find.byType(TextField).evaluate().isEmpty) {
        await tester.tap(find.byTooltip('Search the ledger'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), words);
      await tester.pumpAndSettle();
    }

    int found(WidgetTester tester) =>
        find.byType(RegisterRow).evaluate().length;

    testWidgets('finds an amount by how it begins', (tester) async {
      await open(tester, year());
      for (final (words, count) in [
        ('5,400', 1),
        ('5400', 1),
        ('5400.00', 1),
        ('540', 2),
        ('PKR 540', 2),
        ('usd 15.00', 1),
        ('pkr 15.00', 0),
        ('1200.5', 1),
        ('1,200.50', 1),
        // Not from the middle, and not from two digits.
        ('400', 0),
        ('54', 0),
        ('5400.01', 0),
        // Punctuation on its own is not an amount.
        (',,,', 0),
        ('.', 0),
      ]) {
        await look(tester, words);
        expect(found(tester), count, reason: words);
      }
    });

    testWidgets('totals each month, one currency at a time', (tester) async {
      await open(tester, year());
      await look(tester, 'corner');
      expect(find.text('November'), findsOneWidget);
      expect(find.text('−6,600.50'), findsOneWidget);
      // What came in is no part of it.
      expect(find.text('October'), findsOneWidget);
      expect(find.text('−800'), findsNWidgets(3), reason: 'row, day, month');
      expect(find.text('October 2025'), findsOneWidget);
      expect(find.text('Wed 4'), findsOneWidget);
      expect(find.text('Fri 9'), findsOneWidget);
      // The dollars are named on their row and in no total in rupees.
      expect(find.text('September'), findsOneWidget);
      expect(find.text(joined('−USD 15')), findsOneWidget);
      await tester.tap(find.text('USD'));
      await tester.pumpAndSettle();
      expect(find.text(joined('−USD 15')), findsNWidgets(2));
      expect(find.text('−6,600.50'), findsNothing);
    });

    testWidgets('fits at twice the size', (tester) async {
      await open(tester, year(), text: 2);
      await look(tester, 'corner');
      await tester.scrollUntilVisible(
        find.text('October 2025'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaves the totals still while it is typed', (tester) async {
      await open(tester, year());
      await look(tester, 'c');
      String out() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byWidgetPredicate(
                (it) =>
                    it is Semantics &&
                    (it.properties.label ?? '').startsWith('Out, ') &&
                    it.excludeSemantics,
              ),
              matching: find.byType(Text),
            ),
          )
          .last
          .textSpan!
          .toPlainText();
      expect(out(), '9,480.50');
      await tester.enterText(find.byType(TextField), 'co');
      await tester.enterText(find.byType(TextField), 'har');
      await tester.pump();
      expect(out(), '1,540', reason: 'at once');
      // Leaving the search counts back to the month.
      await tester.tap(find.byTooltip('Close search'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(out(), isNot(anyOf('1,540', '8,140.50')));
      await tester.pumpAndSettle();
      expect(out(), '8,140.50');
    });
  });
}
