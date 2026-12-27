import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/accounts_shared.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/home_widget_snapshot.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/reports/report_hero.dart';
import 'package:spendwise/features/reports/spending_report.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/three_currencies.dart';

/// Rupees, dollars and riyals in one ledger, and every total in it.
///
/// Nothing here says what a total should be. It says that the total in one
/// currency is what it would have been had the others never been there, which
/// is the only thing that has to be true and is true of all of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SpendWiseController open(LocalLedger ledger) {
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    return model;
  }

  /// Every total the app makes, in one currency.
  Map<String, Object?> totals(
    LocalLedger ledger,
    SpendWiseController model,
    String currency,
  ) {
    final snapshot = ledger.snapshot();
    final home = homeFigures(model, currency: currency);
    final accounts = AccountsFigures(model, currency: currency);
    final report = ReportData.gather(
      currency: currency,
      request: ReportRequest.forRange(
        ReportRange.thisMonth,
        ReportTemplate.values.first,
      ),
      transactions: model.transactions,
      accounts: model.accounts,
      debts: model.debts,
    );
    final loans = {
      for (final debt in model.debts)
        if (debt.principal.currency == currency)
          debt.counterparty: debt.outstanding.minorUnits,
    };
    return {
      'balance': '${model.balanceIn(currency)}',
      'ledger': [
        snapshot.balanceIn(currency),
        snapshot.balanceIn(currency, savings: true),
        snapshot.balanceIn(currency, savings: false),
        ledger.heldOutstandingMinor(currency: currency),
        ledger.spendingByCategory(month: DateTime.now(), currency: currency),
      ],
      'accounts': [
        accounts.available,
        accounts.saved,
        accounts.held,
        for (final item in accounts.accounts)
          '${item.name} ${item.balance.minorUnits}',
      ],
      'home': [
        home.received,
        home.spent,
        home.kept,
        home.saved,
        home.held,
        home.exchanged,
      ],
      'evenings': [
        for (final day in monthTrail(model, home))
          [day.received, day.spent, day.kept, day.saved, day.exchanged],
      ],
      'widget': HomeWidgetSnapshot.from(home, HomeSavingsStyle.siblings),
      'categories': [
        for (final item in model.uiCategorySpendingIn(
          from: home.from,
          to: home.to,
          currency: currency,
        ))
          '${item.category} ${item.amount.minorUnits} ${item.amount.currency}',
      ],
      for (final span in AnalyticsResolution.values)
        'insights $span': () {
          final it = SpendingAnalytics.calculate(
            currency: currency,
            transactions: model.transactions,
            resolution: span,
          );
          return [
            it.totalSpendingMinor,
            it.totalIncomeMinor,
            it.previousSpendingMinor,
            it.weekdaySpending,
            for (final bucket in it.buckets)
              [bucket.spendingMinor, bucket.incomeMinor],
            for (final item in it.categories)
              '${item.category} ${item.amountMinor}',
          ];
        }(),
      'report': [
        report.receivedMinor,
        report.spentMinor,
        report.loanOutMinor,
        report.exchangedMinor,
        report.movedMinor,
        report.keptMinor,
        report.wholeMinor,
        '${report.byCategory} ${report.byMerchant}',
      ],
      'report section': [
        for (final item in ReportData.gather(
          currency: currency,
          request: report.request,
          transactions: model.transactions,
          accounts: model.accounts,
          ownEntries: true,
        ).transactions)
          '${item.title} ${item.amount.currency} ${item.amount.minorUnits}',
      ],
      'exchanged with': '${exchangesIn(model, home)}',
      'loans': loans,
      'flow':
          '${model.flowOf(model.transactions).where((it) => it.currency == currency)}',
      'running': [
        for (final item in model.transactions)
          if (item.amount.currency == currency)
            [for (final at in item.balances) (at.beforeMinor, at.afterMinor)],
      ],
    };
  }

  for (final currency in ['PKR', 'USD', 'SAR']) {
    test('every total in $currency is as if it were the only one', () {
      final all = threeCurrencies();
      final alone = threeCurrencies(only: [currency]);
      final among = totals(all, open(all), currency);
      final apart = totals(alone, open(alone), currency);
      for (final name in apart.keys) {
        expect(among[name], apart[name], reason: name);
      }
      expect((apart['home']! as List).take(5), everyElement(isNot(0)));
      expect(apart['loans'], hasLength(3));
    });
  }

  test('the dashboard speaks only the home currency, whichever it is', () {
    for (final home in ['PKR', 'USD', 'SAR']) {
      final all = open(threeCurrencies(home: home)).dashboard;
      final alone = open(threeCurrencies(home: home, only: [home])).dashboard;
      String said(DashboardViewData it) => [
        for (final money in [
          it.netWorth,
          it.spendableBalance!,
          it.savingsBalance!,
          it.incomeThisMonth,
          it.spendingThisMonth,
          it.netCashFlow!,
          for (final item in it.categorySpending) item.amount,
        ])
          '${money.currency} ${money.minorUnits}',
      ].join(', ');
      expect(said(all), said(alone));
      expect(said(all), contains(home));
    }
  });

  test('a charge with no cost yet changes no total anywhere', () {
    final plain = threeCurrencies();
    final waiting = threeCurrencies();
    final card = waiting.snapshot().accounts.firstWhere(
      (item) => item.name == 'PKR Bank',
    );
    waiting.addManualTransaction(
      kind: domain.TransactionKind.expense,
      amountMinor: 777777777,
      currency: 'USD',
      occurredAt: DateTime(DateTime.now().year, DateTime.now().month),
      accountId: card.id,
    );
    final a = open(plain), b = open(waiting);
    expect(b.waitingEntries(accountId: card.id), hasLength(1));
    for (final currency in ['PKR', 'USD', 'SAR']) {
      // It is on the lists, and in none of what they come to.
      Map<String, Object?> sums(
        LocalLedger ledger,
        SpendWiseController model,
      ) => totals(ledger, model, currency)
        ..remove('running')
        ..remove('report section');
      final before = sums(plain, a);
      final after = sums(waiting, b);
      expect(after, before);
    }
  });

  group('in − spent − loans − exchanged − saved is what the balance did', () {
    /// Checked on every evening, in every currency, against the balances the
    /// accounts print.
    void reconciles(LocalLedger ledger) {
      final model = open(ledger);
      for (final currency in ['PKR', 'USD', 'SAR']) {
        // What the bank opened with; the pocket opened empty.
        final opening = 700000 * scaleOf(currency);
        final figures = homeFigures(model, currency: currency);
        expect(
          figures.kept - figures.saved,
          model.balanceIn(currency).available - opening,
          reason: currency,
        );
        final last = monthTrail(model, figures).last;
        expect(
          (last.kept, last.saved, last.exchanged),
          (figures.kept, figures.saved, figures.exchanged),
          reason: currency,
        );
      }
    }

    String id(LocalLedger ledger, String name) =>
        ledger.snapshot().accounts.firstWhere((item) => item.name == name).id;

    String move(LocalLedger ledger, String from, String to, int minor) =>
        ledger.addManualTransaction(
          kind: domain.TransactionKind.transfer,
          amountMinor: minor,
          occurredAt: DateTime(DateTime.now().year, DateTime.now().month, 1, 1),
          fromAccountId: id(ledger, from),
          toAccountId: id(ledger, to),
        );

    test('with savings, loans and money held in each', () {
      reconciles(threeCurrencies());
    });

    test('with rupees turned into dollars', () {
      final ledger = threeCurrencies();
      final entry = move(ledger, 'PKR Bank', 'USD Bank', 28000);
      ledger.priceTransaction(
        entry,
        const domain.Money(minorUnits: 100, currency: 'USD'),
      );
      reconciles(ledger);
      final model = open(ledger);
      final plain = open(threeCurrencies());
      for (final (currency, out) in [('PKR', 28000), ('USD', -100)]) {
        final now = homeFigures(model, currency: currency);
        final was = homeFigures(plain, currency: currency);
        expect(now.exchanged, out);
        expect((now.received, now.spent), (was.received, was.spent));
        int moved(SpendWiseController it) => ReportData.gather(
          currency: currency,
          request: ReportRequest.forRange(
            ReportRange.thisMonth,
            ReportTemplate.values.first,
          ),
          transactions: it.transactions,
          accounts: it.accounts,
        ).movedMinor;
        expect(moved(model), moved(plain), reason: 'an exchange, not a move');
      }
    });

    test('while nobody has said what arrived', () {
      final ledger = threeCurrencies();
      move(ledger, 'PKR Bank', 'USD Bank', 28000);
      reconciles(ledger);
    });

    test('into, out of and between savings in other currencies', () {
      for (final (from, to, cost) in [
        ('PKR Bank', 'USD Savings', 'USD'),
        ('SAR Savings', 'PKR Bank', 'PKR'),
        ('USD Savings', 'SAR Savings', 'SAR'),
      ]) {
        final ledger = threeCurrencies();
        final entry = move(ledger, from, to, 28000);
        reconciles(ledger);
        ledger.priceTransaction(
          entry,
          domain.Money(minorUnits: 4321, currency: cost),
        );
        reconciles(ledger);
      }
    });

    test('with an answered charge in another currency', () {
      final ledger = threeCurrencies();
      final entry = ledger.addManualTransaction(
        kind: domain.TransactionKind.expense,
        amountMinor: 2000,
        currency: 'USD',
        occurredAt: DateTime(DateTime.now().year, DateTime.now().month, 1, 1),
        accountId: id(ledger, 'PKR Bank'),
      );
      ledger.priceTransaction(entry, const domain.Money(minorUnits: 560000));
      reconciles(ledger);
      final usd = homeFigures(open(ledger), currency: 'USD').spent;
      expect(usd, homeFigures(open(threeCurrencies()), currency: 'USD').spent);
    });
  });
}
