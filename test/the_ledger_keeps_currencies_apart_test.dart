import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    show MoneyViewData;
import 'package:spendwise/features/transactions/cost_sheet.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/widgets/currency_kit.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';
import 'support/money.dart';

/// The Ledger with something in another currency in it: what each row says,
/// what is and is not in its sums, and how to see everything still waiting.
void main() {
  setUpAll(loadLetters);
  tearDown(() => ledgerWaitingRequest.value = null);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    double text = 1,
    double height = 800,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => ListenableBuilder(
      listenable: model,
      builder: (_, _) => LedgerScreen(viewModel: model),
    ),
    text: text,
    height: height,
  );

  Finder says(String words) => find.textContaining(joined(words));

  /// Sums are of the month being looked at, so everything is in this minute.
  DateTime now(int back) => DateTime.now().subtract(Duration(seconds: back));

  testWidgets('one charge changes its own row and nothing above it', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 145000, currency: 'PKR', at: now(3));
    charge(ledger, bank, 170000, currency: 'PKR', at: now(2));
    charge(ledger, bank, 2000, at: now(1));
    final model = await open(tester, ledger);
    expect(says('PKR'), findsNothing, reason: 'every account is in rupees');
    expect(find.text('Out'), findsOneWidget);
    expect(find.text('3,150'), findsOneWidget);
    expect(find.text('−3,150'), findsOneWidget, reason: 'the day');
    expect(find.text(joined('−USD 20')), findsOneWidget);
    expect(find.text('Add cost'), findsOneWidget);

    await tester.tap(find.text('Add cost'));
    await tester.pumpAndSettle();
    expect(find.byType(CostSheet), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5600');
    await tester.pumpAndSettle();
    await tester.touch(says('Count PKR 5,600'));
    expect(find.text('−5,600'), findsOneWidget);
    expect(find.text(joined('USD 20')), findsOneWidget);
    expect(find.text('8,750'), findsOneWidget);
    expect(find.text('−8,750'), findsOneWidget);
    expect(find.text('Add cost'), findsNothing);
    expect(model.accounts.first.balance.minorUnits, 8975000);
  });

  testWidgets('the row and its figures are two buttons, each large enough', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (:ledger, :bank, wallet: _) = purse();
    charge(ledger, bank, 2000, name: 'WAITING SHOP');
    final priced = charge(ledger, bank, 1500, name: 'ANSWERED SHOP');
    ledger.priceTransaction(priced, const Money(minorUnits: 420000));
    await open(tester, ledger);
    for (final said in [
      '20 US dollars, not counted yet. Add cost',
      '4,200 Pakistani rupees, charged as 15 US dollars. Change the cost',
    ]) {
      final button = find.bySemanticsLabel(said);
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(CostSheet), findsOneWidget, reason: said);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('WAITING SHOP'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
    handle.dispose();
  });

  /// Two rupee payments, three things in dollars and two exchanges, today.
  LocalLedger both() {
    final (:ledger, :bank, :wallet) = purse(wallet: true);
    charge(ledger, bank, 800000, currency: 'PKR', at: now(7));
    charge(ledger, bank, 50000, currency: 'PKR', name: 'A SHOP', at: now(6));
    charge(ledger, wallet!, 120000, kind: TransactionKind.income, at: now(5));
    charge(ledger, wallet, 1500, at: now(4));
    final swapped = charge(ledger, bank, 10000, to: wallet, at: now(3));
    ledger.priceTransaction(swapped, const Money(minorUnits: 2800000));
    charge(ledger, wallet, 50000, to: bank, at: now(2));
    return ledger;
  }

  Color? ink(WidgetTester tester, String figure) => tester
      .widget<Text>(
        find.descendant(
          of: find.byType(RegisterRow),
          matching: find.text(joined(figure)),
        ),
      )
      .textSpan!
      .style!
      .color;

  Future<void> read(WidgetTester tester, String code) async {
    await tester.tap(
      find.descendant(
        of: find.byType(CurrencyToggle),
        matching: find.text(code),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The Ledger is about what moved. What there is to spend is the answer on
  // Home and Accounts, where money held for somebody else comes off it, and is
  // not said a third time here.
  testWidgets('the figures and the days are in one currency at a time', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, both(), height: 900);
    expect(find.text('Balance now'), findsNothing);
    expect(find.bySemanticsLabel('In, 0 Pakistani rupees'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Out, 8,500 Pakistani rupees'),
      findsOneWidget,
      reason: 'an exchange is neither in nor out',
    );
    expect(find.text('8,500'), findsOneWidget);
    expect(find.text('−8,500'), findsOneWidget, reason: 'the day');
    // What is grey in the list is no part of them.
    expect(ink(tester, '−8,000'), SpendWiseColors.fg);
    expect(ink(tester, '−USD 15'), SpendWiseColors.dim);
    final rows = find.byType(RegisterRow).evaluate().length;
    expect(rows, 6);

    await read(tester, 'USD');
    expect(find.bySemanticsLabel('In, 1,200 US dollars'), findsOneWidget);
    expect(find.bySemanticsLabel('Out, 15 US dollars'), findsOneWidget);
    expect(
      find.text(joined('−USD 15')),
      findsNWidgets(2),
      reason: 'the row, and the day: what went out, not what came in',
    );
    expect(find.text('−8,500'), findsNothing);
    expect(ink(tester, '−8,000'), SpendWiseColors.dim);
    expect(ink(tester, '−USD 15'), SpendWiseColors.fg);
    expect(ink(tester, '+USD 1,200'), SpendWiseColors.keep);
    expect(
      find.byType(RegisterRow),
      findsNWidgets(rows),
      reason: 'turning changes what is added up, never what is listed',
    );
    // A grey row still says which way its money went.
    expect(find.bySemanticsLabel(RegExp('A SHOP. 500 out')), findsOneWidget);

    expect(find.text('Exchange'), findsNWidgets(2));
    expect(find.text('28,000'), findsOneWidget);
    expect(find.text(joined('→ USD 100')), findsOneWidget);
    expect(find.text(joined('USD 500')), findsOneWidget);
    expect(find.text('Add amount'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('it offers only what moved, and a month or search can differ', (
    tester,
  ) async {
    final ledger = both();
    await open(tester, ledger, height: 900);
    await read(tester, 'USD');

    // One currency among the matches: nothing to choose, and its own figures.
    await tester.tap(find.byTooltip('Search the ledger'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a shop');
    await tester.pumpAndSettle();
    expect(find.byType(CurrencyToggle), findsNothing);
    expect(find.text('500'), findsOneWidget);
    expect(ink(tester, '−500'), SpendWiseColors.fg);
    await tester.enterText(find.byType(TextField), 'nothing like it');
    await tester.pumpAndSettle();
    expect(find.text('Out'), findsNothing);

    // A month with nothing in it has no figures, and coming back is still in
    // the currency asked for.
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Out'), findsNothing);
    expect(find.byType(CurrencyToggle), findsNothing);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text(joined('−USD 15')), findsNWidgets(2));
  });

  testWidgets('with less motion it turns at once', (tester) async {
    await pumpScreen(
      tester,
      both(),
      (model) => LedgerScreen(viewModel: model),
      still: true,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(CurrencyToggle),
        matching: find.text('USD'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(ink(tester, '−USD 15'), SpendWiseColors.fg);
    expect(find.text('8,500'), findsNothing);
  });

  testWidgets('everything waiting can be seen together, and searched for', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    await open(tester, ledger);
    await tester.tap(find.byTooltip('Filter the ledger'));
    await tester.pumpAndSettle();
    expect(find.text('Not counted yet'), findsNothing, reason: 'none are');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    charge(ledger, bank, 90000, currency: 'PKR', name: 'A RUPEE SHOP');
    charge(ledger, bank, 2000, name: 'A SHOP ABROAD');
    // Long ago: the question is about the whole ledger, not one month.
    charge(ledger, bank, 900, name: 'AN OLD ONE', at: DateTime(2025, 2, 3));
    final model = await open(tester, ledger);
    await tester.tap(find.byTooltip('Filter the ledger'));
    await tester.pumpAndSettle();
    await tester.touch(find.text('Not counted yet'));
    await tester.touch(find.text('Show 2 entries'));
    expect(find.text('A SHOP ABROAD'), findsOneWidget);
    expect(find.text('AN OLD ONE'), findsOneWidget);
    expect(find.text('A RUPEE SHOP'), findsNothing);

    // Answering them empties it, and it says so.
    for (final it in model.waitingEntries()) {
      await model.priceTransaction(it.id, const MoneyViewData(100000));
    }
    await tester.pumpAndSettle();
    expect(find.text('Everything is counted.'), findsOneWidget);

    await tester.tap(find.byTooltip('Search the ledger'));
    await tester.pumpAndSettle();
    await tester.touch(find.bySemanticsLabel(RegExp('Filter: Not counted')));
    await tester.enterText(find.byType(TextField), 'usd');
    await tester.pumpAndSettle();
    expect(find.text('A SHOP ABROAD'), findsOneWidget);
    expect(find.text('A RUPEE SHOP'), findsNothing);
  });

  testWidgets('several waiting are opened together from anywhere', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = purse();
    ledger
      ..completeOnboarding()
      ..setViewPreference('tour_seen', 'true');
    charge(ledger, bank, 2000, name: 'A SHOP ABROAD');
    charge(ledger, bank, 900, name: 'ANOTHER ONE');
    charge(ledger, bank, 90000, currency: 'PKR', name: 'A RUPEE SHOP');
    final model = await pumpScreen(
      tester,
      ledger,
      (model) => SpendWiseShell(viewModel: model),
    );
    final home = tester.element(find.byType(SpendWiseShell));
    Navigator.push(
      home,
      MaterialPageRoute<void>(builder: (_) => const Text('over it')),
    );
    await tester.pumpAndSettle();
    openWaiting(home, model, model.waitingEntries());
    await tester.pumpAndSettle();
    expect(find.text('over it'), findsNothing);
    expect(find.text('A SHOP ABROAD'), findsOneWidget);
    expect(find.text('ANOTHER ONE'), findsOneWidget);
    expect(find.text('A RUPEE SHOP'), findsNothing);
  });

  testWidgets('it fits at any size of text, with long amounts', (tester) async {
    for (final text in [1.0, 1.3, 2.0]) {
      final (:ledger, :bank, :wallet) = purse(wallet: true);
      ledger.addAccount(
        name: 'Sample Riyal Bank',
        type: AccountType.bank,
        currency: 'SAR',
        openingBalanceMinor: 1234500,
      );
      charge(ledger, bank, 1234567800, currency: 'PKR', at: now(6));
      charge(ledger, bank, 1234550, at: now(5));
      charge(ledger, wallet!, 1234550, at: now(4));
      final id = charge(ledger, bank, 1234550, at: now(3));
      ledger.priceTransaction(id, const Money(minorUnits: 1234567800));
      final move = charge(ledger, bank, 1234550, to: wallet, at: now(2));
      ledger.priceTransaction(move, const Money(minorUnits: 1234567800));
      charge(ledger, wallet, 1234550, to: bank, at: now(1));
      await open(tester, ledger, text: text, height: 2400);
      expect(tester.takeException(), isNull, reason: 'at $text');
      expect(find.byType(RegisterRow), findsNWidgets(6));
      await read(tester, 'USD');
      expect(tester.takeException(), isNull, reason: 'dollars at $text');
      await tester.pumpWidget(const SizedBox());
    }
  });
}
