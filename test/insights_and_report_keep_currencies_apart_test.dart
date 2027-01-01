import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/money_words.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/reports/report_hero.dart';
import 'package:spendwise/features/reports/report_hero_ribbon.dart';
import 'package:spendwise/features/reports/report_screen.dart';
import 'package:spendwise/features/reports/spending_report.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/widgets/currency_kit.dart';

import 'support/fonts.dart';
import 'support/money.dart';
import 'support/three_currencies.dart';

/// Insights reads one currency at a time, and a report gives each its own
/// pages. Neither has a figure that belongs to two.
void main() {
  setUpAll(loadGlaze);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger,
    Widget Function(SpendWiseController) screen, {
    double text = 1,
    bool still = false,
    double width = 360,
  }) async {
    // Tall enough for all of it to be laid out at once.
    tester.view.physicalSize = Size(width, 1500 * text);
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
        home: Scaffold(body: screen(model)),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  String id(LocalLedger ledger, String name) =>
      ledger.snapshot().accounts.firstWhere((item) => item.name == name).id;

  void waits(LocalLedger ledger) => ledger.addManualTransaction(
    kind: domain.TransactionKind.expense,
    amountMinor: 2000,
    currency: 'USD',
    occurredAt: DateTime(DateTime.now().year, DateTime.now().month, 1, 1),
    accountId: id(ledger, 'PKR Bank'),
  );

  /// Rupees turned into dollars.
  void exchange(LocalLedger ledger) => ledger.priceTransaction(
    ledger.addManualTransaction(
      kind: domain.TransactionKind.transfer,
      amountMinor: 28000,
      occurredAt: DateTime(DateTime.now().year, DateTime.now().month, 1, 1),
      fromAccountId: id(ledger, 'PKR Bank'),
      toAccountId: id(ledger, 'USD Bank'),
    ),
    const domain.Money(minorUnits: 10000, currency: 'USD'),
  );

  for (final (text, still) in [(1.0, false), (2.0, false), (1.0, true)]) {
    testWidgets('Insights is all of the currency tapped, at $text'
        '${still ? ', still' : ''}', (tester) async {
      final ledger = threeCurrencies();
      waits(ledger);
      final model = await open(
        tester,
        ledger,
        (model) => InsightsScreen(viewModel: model),
        text: text,
        still: still,
      );
      final toggle = tester.getCenter(find.byType(CurrencyToggle));
      final title = tester.getCenter(find.text('This month'));
      // Beside the name there are arrows now, and no room for both.
      expect(toggle.dy, greaterThan(title.dy + 20));
      for (final code in ['PKR', 'USD', 'SAR', 'PKR']) {
        await tester.tap(
          find.descendant(
            of: find.byType(CurrencyToggle),
            matching: find.text(code),
          ),
        );
        await tester.pumpAndSettle();
        final spent = SpendingAnalytics.calculate(
          transactions: model.transactions,
          currency: code,
          resolution: AnalyticsResolution.thisMonth,
        ).totalSpendingMinor;
        expect(
          find.text(
            joined(
              formatMoney(MoneyViewData(spent, currency: code), cents: false),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(joined('Leaves out USD 20 until its cost is added.')),
          code == 'PKR' ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
        if (still) expect(tester.hasRunningAnimations, isFalse);
      }
    });
  }

  testWidgets('taps before Insights has settled end on the last of them', (
    tester,
  ) async {
    await open(
      tester,
      threeCurrencies(),
      (model) => InsightsScreen(viewModel: model),
      width: 340,
    );
    for (final code in ['USD', 'SAR', 'PKR', 'SAR', 'USD']) {
      await tester.tap(
        find.descendant(
          of: find.byType(CurrencyToggle),
          matching: find.text(code),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect(
      tester.widget<CurrencyToggle>(find.byType(CurrencyToggle)).selected,
      'USD',
    );
    expect(tester.takeException(), isNull);
  });

  List<ReportData> sections(SpendWiseController model) => [
    for (final currency in model.currencies)
      ReportData.gather(
        request: ReportRequest.forRange(
          ReportRange.thisMonth,
          ReportTemplate.ribbon,
        ),
        transactions: model.transactions,
        accounts: model.accounts,
        debts: model.uiDebts,
        currency: currency,
        ownEntries: true,
      ),
  ];

  test('every entry is in the section of its own currency, an exchange in '
      'both', () async {
    final ledger = threeCurrencies(home: 'USD');
    waits(ledger);
    exchange(ledger);
    addTearDown(ledger.close);
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    final all = sections(model);
    expect(all.map((it) => it.currency).first, 'USD', reason: 'home leads');
    expect(all, hasLength(3));
    final listed = [for (final it in all) ...it.transactions.map((e) => e.id)];
    expect(listed.toSet(), {for (final it in model.transactions) it.id});
    expect(listed, hasLength(model.transactions.length + 1));
    final rupees = all.singleWhere((it) => it.currency == 'PKR');
    expect(rupees.uncounted, hasLength(1));
    // What the drawing divides is all there was, exchanged into it or not.
    final dollars = all.first;
    expect(dollars.arrivedMinor, 10000);
    expect(
      dollars.keptMinor + dollars.spentMinor + dollars.loanOutMinor,
      dollars.wholeMinor,
    );
    final drawn = ribbonGeometry(dollars, 100);
    expect(drawn.keptW + drawn.spentW, closeTo(drawn.topW, 1e-9));
    final bytes = await const SpendingReport(palette: SpendWisePalette.sage)
        .build(all);
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length,
      greaterThanOrEqualTo(3),
    );
  });

  testWidgets('the report says what it covers in each, and adds none', (
    tester,
  ) async {
    final ledger = threeCurrencies();
    exchange(ledger);
    final model = await open(
      tester,
      ledger,
      (model) => ReportScreen(viewModel: model),
      text: 2,
    );
    for (final it in sections(model)) {
      for (final minor in [it.receivedMinor, it.spentMinor]) {
        expect(
          find.text(
            joined(
              formatMoney(
                MoneyViewData(minor, currency: it.currency),
                cents: false,
              ),
            ),
          ),
          findsWidgets,
        );
      }
    }
    expect(find.text('Exchanged'), findsNWidgets(2));
    expect(find.text('${model.transactions.length} entries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
