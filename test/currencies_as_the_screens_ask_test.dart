import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/money_words.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/accounts/accounts_shared.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/money.dart';
import 'support/three_currencies.dart';

/// Everything a screen may ask about currencies, asked the way one would.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SpendWiseController open([LocalLedger? ledger]) {
    final model = SpendWiseController.forTests(
      ledger ?? LocalLedger.openInMemoryForTests(),
    );
    addTearDown(model.dispose);
    return model;
  }

  MoneyViewData usd(int minor) => MoneyViewData(minor, currency: 'USD');
  const rupees = MoneyViewData.new;

  Future<void> bank(
    SpendWiseController model,
    String name,
    MoneyViewData balance, {
    String type = 'Bank',
  }) => model.uiAddDetailedAccount(
    AccountCreationDraft(
      name: name,
      type: type,
      openingBalance: balance,
      currency: balance.currency,
    ),
  );

  String on(SpendWiseController model, String name) =>
      model.accounts.firstWhere((item) => item.name == name).id;

  Future<TransactionViewData> enter(
    SpendWiseController model,
    MoneyViewData amount, {
    String account = 'Card',
    String? to,
    TransactionKind kind = TransactionKind.expense,
    DateTime? at,
    String title = 'A SHOP',
  }) async {
    final known = {for (final item in model.transactions) item.id};
    await model.saveManualTransaction(
      ManualTransactionDraft(
        title: title,
        amount: amount,
        kind: kind,
        accountId: on(model, account),
        toAccountId: to == null ? null : on(model, to),
        category: 'Other',
        occurredAt: at ?? DateTime(2026, 11, 10, 12),
      ),
    );
    return model.transactions.firstWhere((item) => !known.contains(item.id));
  }

  TransactionViewData again(SpendWiseController model, String id) =>
      model.transactions.firstWhere((item) => item.id == id);

  test('money is a code, then a figure, with its sign before both', () {
    expect(formatMoney(const MoneyViewData(560000)), joined('PKR 5,600'));
    expect(formatMoney(usd(-2050)), joined('−USD 20.50'));
    expect(formatMoney(usd(2000), signed: true), joined('+USD 20'));
    expect(
      formatMoney(const MoneyViewData(35000, currency: 'SAR')),
      joined('SAR 350'),
    );
    expect(
      rateWords(usd(2000), rupees(560000)),
      joined('works out at PKR 280 per USD'),
    );
    expect(
      rateWords(rupees(560000), usd(2000)),
      joined('works out at PKR 280 per USD'),
      reason: 'the dearer one is the unit, whichever was charged',
    );
    expect(rateWords(usd(0), rupees(560000)), isNull);
  });

  group('the home currency', () {
    test(
      'and what Home shows are chosen before there is any account',
      () async {
        final model = open();
        expect(
          (model.homeCurrency, model.homeShowsAllCurrencies),
          ('PKR', true),
        );
        model
          ..setHomeCurrency('USD')
          ..setHomeShowsAllCurrencies(false);
        await bank(model, 'Card', const MoneyViewData(100));
        await model.completeOnboarding();
        expect(
          model.homeCurrency,
          'USD',
          reason: 'chosen, so never stamped over',
        );
        expect(model.homeShowsAllCurrencies, isFalse);
        expect(model.currenciesOnHome, ['USD']);
        expect(
          [for (final item in model.accounts) (item.name, item.currency)],
          contains(('Cash', 'USD')),
          reason: 'the pocket is in the currency that leads',
        );
        model.setHomeCurrency('JPY');
        expect(model.homeCurrency, 'USD');
      },
    );

    test('changes what leads and moves nothing', () async {
      final model = open(threeCurrencies());
      final before = '${model.balances}';
      expect(model.currencies, ['PKR', 'USD', 'SAR']);
      model.setHomeCurrency('SAR');
      expect(model.currencies, ['SAR', 'PKR', 'USD']);
      expect(model.dashboard.netWorth.currency, 'SAR');
      model.setHomeCurrency('PKR');
      expect('${model.balances}', before);
    });
  });

  test('accounts open in the three on offer and no other', () async {
    final model = open();
    for (final currency in ['PKR', 'USD', 'SAR']) {
      await bank(model, currency, MoneyViewData(500, currency: currency));
      await bank(
        model,
        '$currency put away',
        MoneyViewData(700, currency: currency),
        type: 'Savings',
      );
    }
    expect(model.keepsManyCurrencies, isTrue);
    expect(
      [for (final it in model.balances) (it.currency, it.available, it.saved)],
      [('PKR', 500, 700), ('USD', 500, 700), ('SAR', 500, 700)],
    );
    for (final currency in ['EUR', 'JPY']) {
      await expectLater(
        bank(model, 'No', MoneyViewData(1, currency: currency)),
        throwsFormatException,
      );
    }
  });

  test('accounts can be asked for one currency at a time', () {
    final model = open(threeCurrencies());
    final all = AccountsFigures(model);
    expect(all.accounts, hasLength(9));
    expect(all.accounts.take(3).map((it) => it.currency), everyElement('PKR'));
    final dollars = AccountsFigures(model, currency: 'USD');
    expect(dollars.accounts, hasLength(3));
    expect(dollars.savings.single.name, 'USD Savings');
    expect(dollars.available, model.balanceIn('USD').available);
  });

  group('a charge in another currency', () {
    Future<SpendWiseController> card() async {
      final model = open();
      await bank(model, 'Card', const MoneyViewData(10000000));
      return model;
    }

    test('waits, is asked about once, is answered and taken back', () async {
      final model = await card();
      final entry = await enter(model, usd(2000));
      expect(model.keepsManyCurrencies, isFalse);

      var money = model.moneyOf(entry);
      expect(money.state, CostState.waiting);
      expect(formatMoney(money.lead), joined('−USD 20'));
      expect((money.beside, money.rate, money.asks), (null, null, 'PKR'));
      expect(money.accountId, on(model, 'Card'));
      expect(model.waitingEntries().single.id, entry.id);
      final review = model.waitingReviews.single;
      expect(review.reason, ReviewReason.unknownCost);
      expect(review.title, joined('What did this\nUSD 20 cost?'));
      expect(
        review.description,
        'Nobody has said what it took from Card, so it is not counted yet.',
      );

      final preview = model.uiPreviewCost(entry.id, rupees(560000));
      expect(preview.balances.single.account, 'Card');
      expect(preview.balances.single.before.minorUnits, 10000000);
      expect(preview.balances.single.after.minorUnits, 9440000);
      expect(preview.rate, joined('works out at PKR 280 per USD'));
      expect(preview.correctedOn, isNull);
      expect(preview.matches, isEmpty);

      final undo = await model.uiPriceTransaction(entry.id, rupees(560000));
      money = model.moneyOf(again(model, entry.id));
      expect(money.state, CostState.answered);
      expect(formatMoney(money.lead), joined('−PKR 5,600'));
      expect(formatMoney(money.beside!), joined('USD 20'));
      expect(money.rate, joined('works out at PKR 280 per USD'));
      expect(model.waitingReviews, isEmpty);

      await undo();
      expect(model.moneyOf(again(model, entry.id)).state, CostState.waiting);
    });

    test('that looks nothing like the last one says so', () async {
      final model = await card();
      final first = await enter(model, usd(2000));
      await model.uiPriceTransaction(first.id, rupees(560000));
      final second = await enter(model, usd(1000));
      expect(model.uiPreviewCost(second.id, rupees(290000)).unlike, isNull);
      final far = model.uiPreviewCost(second.id, rupees(2800000)).unlike!;
      expect(formatMoney(far.now), joined('PKR 2,800'));
      expect((formatMoney(far.last), far.unit), (joined('PKR 280'), 'USD'));
      expect(far.low, isFalse);
      // So little that the dollar would be the cheaper one: still by the
      // dollar, or the two rates could not be held against each other.
      final little = model.uiPreviewCost(second.id, rupees(500)).unlike!;
      expect(formatMoney(little.now), joined('PKR 0.50'));
      expect((little.unit, little.low), ('USD', true));
    });

    test('names the later correction and the entry it matches', () async {
      final model = await card();
      final entry = await enter(model, usd(2000), at: DateTime(2026, 11, 1));
      final twin = await enter(
        model,
        rupees(560000),
        at: DateTime(2026, 11, 3),
      );
      await model.uiSetAccountCurrentBalance(
        on(model, 'Card'),
        rupees(9000000),
      );
      final preview = model.uiPreviewCost(entry.id, rupees(560000));
      expect(preview.matches.single.id, twin.id);
      expect(preview.correctedOn, isNotNull);
      final undo = await model.uiJoinTransactions(entry.id, twin.id);
      expect(again(model, twin.id).other?.minorUnits, 2000);
      await undo();
      expect(model.waitingEntries(), hasLength(1));
    });

    test('is the subscription it was charged as', () async {
      final model = await card();
      final now = DateTime.now();
      for (final (back, cost) in [(3, 555000), (2, 561000), (1, 572000)]) {
        final entry = await enter(
          model,
          usd(2000),
          at: DateTime(now.year, now.month - back, 5),
          title: 'Northwind Cloud',
        );
        await model.uiPriceTransaction(entry.id, rupees(cost));
      }
      final found = model.subscriptions.single;
      expect((found.minor, found.currency), (2000, 'USD'));
      expect(found.lastTook, (minor: 572000, currency: 'PKR'));
    });

    test(
      'and the account it is on can be put right, or says why not',
      () async {
        final model = await card();
        await enter(model, usd(2000));
        final id = on(model, 'Card');
        expect(model.uiCurrencyChangeRefusal(id, 'USD'), isNull);
        await enter(model, rupees(100));
        expect(
          model.uiCurrencyChangeRefusal(id, 'USD'),
          '1 of its entries has no dollar amount. '
          'For dollars, add a new account.',
        );
        await expectLater(
          model.uiChangeAccountCurrency(id, usd(100)),
          throwsFormatException,
        );
      },
    );
  });

  test('a move between currencies says both sides', () async {
    final model = open();
    await bank(model, 'Wallet', usd(100000));
    await bank(model, 'Card', const MoneyViewData(0));
    final entry = await enter(
      model,
      usd(50000),
      account: 'Wallet',
      to: 'Card',
      kind: TransactionKind.transfer,
    );
    expect(model.moneyOf(entry).asks, 'PKR');
    expect(model.moneyOf(entry).accountId, on(model, 'Card'));
    expect(model.waitingReviews.single.title, 'What arrived in\nCard?');
    expect(model.waitingEntries(accountId: on(model, 'Wallet')), isEmpty);
    await model.uiPriceTransaction(entry.id, rupees(13750000));
    final money = model.moneyOf(again(model, entry.id));
    expect(formatMoney(money.lead.absolute), joined('USD 500'));
    expect(formatMoney(money.beside!), joined('PKR 137,500'));
  });

  test('two halves of one move are offered to each other', () async {
    final model = open();
    await bank(model, 'Wallet', usd(100000));
    await bank(model, 'Card', const MoneyViewData(0));
    final out = await enter(model, usd(50000), account: 'Wallet');
    final into = await enter(
      model,
      rupees(13750000),
      kind: TransactionKind.income,
    );
    await enter(model, rupees(400));
    expect(model.joinableWith(out).map((it) => it.id), [into.id]);
    await model.uiJoinTransactions(out.id, into.id);
    expect(
      model.transactions.where((it) => it.kind == TransactionKind.transfer),
      hasLength(1),
    );
  });

  test('a dollar loan repaid in rupees asks how much that settles', () async {
    final model = open();
    await bank(model, 'Wallet', usd(100000));
    await bank(model, 'Card', const MoneyViewData(0));
    final lent = await enter(model, usd(10000), account: 'Wallet');
    await model.openDebt(
      transactionId: lent.id,
      kind: DebtKind.lent,
      counterparty: 'Sample Friend',
    );
    final paid = await enter(
      model,
      rupees(1400000),
      kind: TransactionKind.income,
    );
    final debt = model.debts.single;
    await expectLater(
      model.settleDebt(
        debtId: debt.id,
        transactionId: paid.id,
        amount: paid.amount,
      ),
      throwsFormatException,
    );
    await model.settleDebt(
      debtId: debt.id,
      transactionId: paid.id,
      amount: usd(5000),
    );
    expect(model.debts.single.outstanding.minorUnits, 5000);
    expect(model.debts.single.outstanding.currency, 'USD');
  });

  test('one pocket is Cash, and two are named for what is in them', () async {
    final model = open();
    await bank(model, 'Cash', const MoneyViewData(100), type: 'Cash');
    expect(model.accounts.single.name, 'Cash');
    await bank(model, 'USD Cash', usd(100), type: 'Cash');
    expect(model.accounts.map((it) => it.name), ['PKR Cash', 'USD Cash']);
  });
}
