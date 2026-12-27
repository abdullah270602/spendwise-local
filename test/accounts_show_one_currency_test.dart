import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/features/accounts/wallet/account_totals.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/accounts/wallet/card_pocket.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/widgets/currency_kit.dart';

import 'support/fonts.dart';
import 'support/three_currencies.dart';

/// Accounts in more than one currency: the totals over the wallet are how to
/// look at one of them.
void main() {
  setUpAll(loadGlaze);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    double text = 1,
    bool still = false,
    SpendWiseController? model,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    if (model == null) addTearDown(ledger.close);
    final shown = model ?? SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: shown,
            builder: (_, _) => AccountsWallet(viewModel: shown),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  Finder only(String words) => find.bySemanticsLabel(
    RegExp('^[\\d,]+ .*(available|saved)\\. Show only $words\$'),
  );
  final all = find.text('Show all');

  /// To the right of it, or on a line below.
  bool follows(WidgetTester tester, Finder it, Finder other) {
    final by = tester.getTopLeft(it) - tester.getTopLeft(other);
    return by.dy > 0 || by.dy == 0 && by.dx > 0;
  }

  /// The cards anybody could touch, as a screen reader is told of them.
  List<String> cards(WidgetTester tester) => [
    for (final currency in ['PKR', 'USD', 'SAR'])
      for (final kind in ['Bank', 'Cash', 'Savings'])
        if (find.semantics
            .byLabel(RegExp('$currency $kind'))
            .evaluate()
            .isNotEmpty)
          '$currency $kind',
  ];

  Future<void> tapOn(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  for (final (text, still) in [(1.0, false), (2.0, false), (1.0, true)]) {
    testWidgets('a total shows its own cards alone, and trades places with '
        'the large one, at $text${still ? ', still' : ''}', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, threeCurrencies(), text: text, still: still);
      expect(cards(tester), hasLength(9));
      expect(all, findsNothing);
      await tapOn(tester, only('dollars'));
      expect(cards(tester), ['USD Bank', 'USD Cash', 'USD Savings']);
      expect(all, findsOneWidget);
      expect(only('riyals'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Showing only dollars\. Show all')),
        findsOneWidget,
      );
      // The third stays where it was, on the right.
      expect(follows(tester, only('riyals'), only('rupees')), isTrue);
      await tapOn(tester, only('riyals'));
      expect(cards(tester), ['SAR Bank', 'SAR Cash', 'SAR Savings']);
      expect(follows(tester, only('dollars'), only('rupees')), isTrue);
      await tapOn(tester, all);
      expect(cards(tester), hasLength(9));
      // The large one is a way to see its own currency by itself, and back.
      await tapOn(tester, only('rupees'));
      expect(cards(tester), ['PKR Bank', 'PKR Cash', 'PKR Savings']);
      await tapOn(tester, find.bySemanticsLabel(RegExp('Showing only rupees')));
      expect(cards(tester), hasLength(9));
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  }

  testWidgets('taps faster than the cards are all heard, and the last wins', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, threeCurrencies());
    for (final words in ['dollars', 'riyals', 'rupees', 'dollars', 'riyals']) {
      await tester.tap(only(words));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 35));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(cards(tester), ['SAR Bank', 'SAR Cash', 'SAR Savings']);
    await tester.tap(all);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(only('dollars'));
    await tester.pumpAndSettle();
    expect(cards(tester), ['USD Bank', 'USD Cash', 'USD Savings']);
    handle.dispose();
  });

  testWidgets('a closed wallet stays closed, and cards that are out stay out', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, threeCurrencies());
    CardPocketState wallet() =>
        tester.state(find.byKey(const ValueKey('everyday')));
    final leather = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is WalletFront,
    );
    await tester.tapAt(tester.getTopLeft(leather.first) + const Offset(60, 40));
    await tester.pumpAndSettle();
    expect(wallet().flap, 0);
    // Choosing does not open it, but what is left in sight is the ones chosen.
    await tester.tap(only('dollars'));
    await tester.pumpAndSettle();
    expect((wallet().flap, wallet().up), (0, 0));
    expect(
      find.semantics.byLabel('Everyday wallet, closed, 6 accounts, 2 showing'),
      findsOne,
    );
    expect(cards(tester), ['USD Savings'], reason: 'the pouch is still open');
    await tester.tap(leather.first);
    await tester.pumpAndSettle();
    expect(cards(tester), ['USD Bank', 'USD Cash', 'USD Savings']);
    // And closes while only some of them are in sight.
    await tester.tap(leather.first);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(only('riyals'));
    await tester.pumpAndSettle();
    expect((wallet().flap, wallet().up), (0, 0));
    await tester.tap(leather.first);
    await tester.pumpAndSettle();
    expect(cards(tester), ['SAR Bank', 'SAR Cash', 'SAR Savings']);
    await tester.tap(find.byTooltip('Take cards out'));
    await tester.pumpAndSettle();
    expect(wallet().out, 1);
    await tapOn(tester, only('dollars'));
    expect(wallet().out, 1);
    await tapOn(tester, all);
    expect(wallet().out, 1);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('there is no pouch for a currency with nothing saved, and no '
      'wallet for one that is only saved', (tester) async {
    final handle = tester.ensureSemantics();
    final ledger = LocalLedger.openInMemoryForTests()
      ..setViewPreference('home_currency', 'PKR');
    void add(String name, AccountType type, String currency, int minor) =>
        ledger.addAccount(
          name: name,
          type: type,
          currency: currency,
          openingBalanceMinor: minor,
        );
    add('PKR Bank', AccountType.bank, 'PKR', 987654321012);
    add('USD Bank', AccountType.bank, 'USD', 123456789012);
    add('PKR Savings', AccountType.savings, 'PKR', 400000);
    add('SAR Savings', AccountType.savings, 'SAR', 90000);
    await open(tester, ledger);
    bool shows(String key) => tester
        .widget<Folding>(
          find.ancestor(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Folding),
          ),
        )
        .open;
    await tester.tap(only('dollars'));
    await tester.pumpAndSettle();
    expect((shows('everyday'), shows('savings')), (true, false));
    expect(find.byTooltip('Take card out'), findsOneWidget);
    // Nothing to spend, and it says so rather than being left out.
    expect(
      find.bySemanticsLabel('0 Saudi riyals available. Show only riyals'),
      findsOneWidget,
    );
    await tester.tap(only('riyals'));
    await tester.pumpAndSettle();
    expect((shows('everyday'), shows('savings')), (false, true));
    expect(find.bySemanticsLabel(RegExp('900 Saudi riyals saved')), findsOne);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('what was chosen outlasts the screen, a new account opens in '
      'it, and it goes with its last account', (tester) async {
    final handle = tester.ensureSemantics();
    final ledger = threeCurrencies(only: ['PKR', 'USD']);
    final model = await open(tester, ledger);
    await tester.tap(only('dollars'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await open(tester, ledger, model: model);
    expect(cards(tester), ['USD Bank', 'USD Cash', 'USD Savings']);
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CurrencyField>(find.byType(CurrencyField)).currency,
      'USD',
    );
    Navigator.of(tester.element(find.byType(CurrencyField))).pop();
    await tester.pumpAndSettle();
    for (final account in [...model.accounts]) {
      if (account.currency == 'USD') await model.archiveAccount(account.id);
    }
    await tester.pumpAndSettle();
    expect(all, findsNothing);
    expect(cards(tester), containsAll(['PKR Bank', 'PKR Cash', 'PKR Savings']));
    handle.dispose();
  });
}
