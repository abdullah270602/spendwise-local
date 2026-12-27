import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/money_words.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' hide TransactionKind;
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/accounts_shared.dart';
import 'package:spendwise/features/dashboard/currency_strip.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/review/review_rules.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/fonts.dart';
import 'support/money.dart';
import 'support/three_currencies.dart';

/// Home, with accounts in more than one currency: one of them at a time, and
/// the strip of what there is in each is how to turn to another.
void main() {
  setUpAll(loadGlaze);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    double text = 1,
    bool still = false,
  }) async {
    // Tall enough at twice the type for all of it to be laid out at once.
    tester.view.physicalSize = Size(360, 740 * text * text);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(ledger.close);
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => DashboardScreen(
              viewModel: model,
              onSeeLedger: () {},
              onOpenAccounts: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  Finder segment(String words) =>
      find.bySemanticsLabel(RegExp('Shows $words on Home'));

  Future<void> turnTo(WidgetTester tester, String words) async {
    await tester.ensureVisible(segment(words));
    await tester.pumpAndSettle();
    await tester.tap(segment(words));
    await tester.pumpAndSettle();
  }

  String id(LocalLedger ledger, String name) =>
      ledger.snapshot().accounts.firstWhere((item) => item.name == name).id;

  /// Rupees into dollars twice, and once more with nobody saying what arrived.
  LocalLedger exchanged() {
    final ledger = threeCurrencies();
    final now = DateTime.now();
    for (final (out, arrived) in [(2800000, 10000), (560000, 2000), (900, 0)]) {
      final entry = ledger.addManualTransaction(
        kind: domain.TransactionKind.transfer,
        amountMinor: out,
        occurredAt: DateTime(now.year, now.month, 1, 1),
        fromAccountId: id(ledger, 'PKR Bank'),
        toAccountId: id(ledger, 'USD Bank'),
      );
      if (arrived == 0) continue;
      ledger.priceTransaction(
        entry,
        Money(minorUnits: arrived, currency: 'USD'),
      );
    }
    return ledger;
  }

  void waits(LocalLedger ledger, DateTime at) => ledger.addManualTransaction(
    kind: domain.TransactionKind.expense,
    amountMinor: 2000,
    currency: 'USD',
    occurredAt: at,
    accountId: id(ledger, 'PKR Bank'),
  );

  for (final (text, still) in [(1.0, false), (2.0, false), (1.0, true)]) {
    testWidgets('every figure turns to the currency tapped, at $text'
        '${still ? ', still' : ''}', (tester) async {
      final handle = tester.ensureSemantics();
      final model = await open(
        tester,
        threeCurrencies(),
        text: text,
        still: still,
      );
      for (final (code, words) in [
        ('PKR', 'rupees'),
        ('USD', 'dollars'),
        ('SAR', 'riyals'),
      ]) {
        if (code != 'PKR') await turnTo(tester, words);
        final figures = homeFigures(model, currency: code);
        final left = MoneyViewData(
          figures.kept - figures.saved,
          currency: code,
        );
        expect(
          find.text(
            joined(formatMoney(left, cents: false)),
            skipOffstage: false,
          ),
          findsWidgets,
          reason: code,
        );
        expect(tester.takeException(), isNull);
        // What is in the strip is what Accounts says, whoever is chosen.
        for (final currency in ['PKR', 'USD', 'SAR']) {
          final there = AccountsFigures(model, currency: currency).available;
          expect(model.balanceIn(currency).available, there);
          expect(
            find.descendant(
              of: find.byType(CurrencyStrip, skipOffstage: false),
              matching: find.text(
                joined(
                  formatMoney(
                    MoneyViewData(there, currency: currency),
                    cents: false,
                  ),
                ),
                skipOffstage: false,
              ),
              skipOffstage: false,
            ),
            findsOneWidget,
          );
        }
      }
      expect(
        tester.getSize(segment('riyals')).height,
        greaterThanOrEqualTo(48),
      );
      if (still) expect(tester.hasRunningAnimations, isFalse);
      handle.dispose();
    });
  }

  testWidgets('taps before the last has settled end on the last of them', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, threeCurrencies());
    await tester.ensureVisible(segment('dollars'));
    await tester.pumpAndSettle();
    for (final words in ['dollars', 'riyals', 'rupees', 'dollars', 'riyals']) {
      await tester.tap(segment(words), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(segment('riyals')),
      isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true),
    );
    expect(
      tester.getSemantics(segment('dollars')),
      isSemantics(isSelected: false),
    );
    handle.dispose();
  });

  // Home once had a line for each of these. The owner found it cluttered: the
  // coins already show what was exchanged, a move changes nothing that is his,
  // and what waits is asked about in Review.
  testWidgets('what moved or waits has no line, and what is owed keeps its', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final ledger = exchanged();
    final now = DateTime.now();
    waits(ledger, DateTime(now.year, now.month, 1, 1));
    final model = await open(tester, ledger);
    Finder says(String words) =>
        find.textContaining(joined(words), skipOffstage: false);
    void quiet() {
      expect(says('not counted yet'), findsNothing);
      expect(says('Add '), findsNothing);
      expect(says('exchanged for'), findsNothing);
      expect(says('exchanged from'), findsNothing);
      expect(says('between your own accounts'), findsNothing);
      expect(says('out on loan'), findsOneWidget);
      expect(says('you owe'), findsOneWidget);
      expect(says('held for someone else'), findsOneWidget);
    }

    quiet();
    await turnTo(tester, 'dollars');
    quiet();
    final came = homeFigures(model, currency: 'USD').received;
    final line = formatMoney(
      MoneyViewData(came, currency: 'USD'),
      cents: false,
    );
    expect(says('$line came in, USD 120 exchanged'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('what waits is in the count that leads to Review', (
    tester,
  ) async {
    final ledger = threeCurrencies()
      ..completeOnboarding()
      ..setViewPreference('tour_seen', 'true');
    addTearDown(ledger.close);
    final now = DateTime.now();
    waits(ledger, DateTime(now.year, now.month, 1, 1));
    // Last month's too: the question does not go away with the month.
    waits(ledger, DateTime(now.year, now.month - 1, 1, 1));
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: model),
      ),
    );
    await tester.pumpAndSettle();
    expect(model.waitingReviews, hasLength(2));
    expect(find.textContaining('not counted yet'), findsNothing);
    final asked = reviewRulesFor(model).length;
    await tester.tap(find.text('$asked to review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('What did this'), findsOneWidget);
    for (final waiting in model.waitingEntries()) {
      model.leaveUncounted(waiting.id);
    }
    expect(reviewRulesFor(model).length, lessThan(asked));
  });

  testWidgets('with only the leading currency asked for, nothing turns', (
    tester,
  ) async {
    final ledger = threeCurrencies()
      ..setViewPreference('home_currencies', 'home');
    final model = await open(tester, ledger);
    expect(model.homeShowsAllCurrencies, isFalse);
    expect(find.byType(CurrencyStrip, skipOffstage: false), findsNothing);
    expect(find.text('Available'), findsOneWidget);
  });

  testWidgets('a currency nothing has moved in still leads back out', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final ledger = threeCurrencies(only: ['PKR'])
      ..addAccount(
        name: 'Sample Wallet',
        type: AccountType.cash,
        currency: 'SAR',
        openingBalanceMinor: 1234567890,
      );
    await open(tester, ledger, text: 2);
    await turnTo(tester, 'riyals');
    expect(find.textContaining('No riyals have moved in'), findsOneWidget);
    await turnTo(tester, 'rupees');
    expect(find.textContaining('No riyals'), findsNothing);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
