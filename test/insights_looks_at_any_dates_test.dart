import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/foreign.dart';

TransactionViewData _paid(DateTime at, int major) => TransactionViewData(
  id: '$at',
  title: 'Corner Shop',
  subtitle: '',
  category: 'Groceries',
  accountName: 'Everyday',
  amount: MoneyViewData(-major * 100),
  occurredAt: at,
  kind: TransactionKind.expense,
);

void main() {
  setUpAll(loadLetters);
  final now = DateTime(2026, 12, 20, 15);
  DateSpan span(DateTime a, DateTime b) => (first: a, last: b);
  final november = span(DateTime(2026, 11), DateTime(2026, 11, 30));

  SpendingAnalytics read(DateSpan dates, List<TransactionViewData> entries) =>
      SpendingAnalytics.calculate(
        transactions: entries,
        currency: 'PKR',
        resolution: AnalyticsResolution.dates,
        dates: dates,
        now: now,
      );

  test('a month counts its first and last moment, and no other', () {
    final it = read(november, [
      _paid(DateTime(2026, 10, 31, 23, 59), 7),
      _paid(DateTime(2026, 11, 1), 10),
      _paid(DateTime(2026, 11, 30, 23, 59), 20),
      _paid(DateTime(2026, 12, 1), 40),
      _paid(DateTime(2026, 9, 1), 1000),
    ]);
    expect(it.totalSpendingMinor, 3000);
    expect(it.buckets, hasLength(30));
    expect(it.slots, 30);
    expect(it.previousSpendingMinor, 700, reason: 'all of October');
    expect(it.before, startsWith('October'));
    expect(it.comparable, isTrue);
    expect(
      it.entriesFor('Groceries', [
        _paid(DateTime(2026, 11, 30, 23, 59), 20),
      ]).length,
      1,
    );
  });

  test('two dates are measured against as many days before them', () {
    final it = read(span(DateTime(2026, 11, 10), DateTime(2026, 11, 12)), [
      _paid(DateTime(2026, 11, 6, 23), 500),
      _paid(DateTime(2026, 11, 7), 1),
      _paid(DateTime(2026, 11, 9, 23), 2),
      _paid(DateTime(2026, 11, 10), 4),
      _paid(DateTime(2026, 11, 12, 23), 8),
      _paid(DateTime(2026, 11, 13), 500),
    ]);
    expect(it.totalSpendingMinor, 1200);
    expect(it.previousSpendingMinor, 300);
    expect(it.before, 'the 3 days before');
  });

  test('a long stretch is cut into months and still loses nothing', () {
    final it = read(span(DateTime(2026, 3, 14), DateTime(2026, 11, 5)), [
      _paid(DateTime(2026, 3, 13, 23), 500),
      _paid(DateTime(2026, 3, 14), 1),
      _paid(DateTime(2026, 7, 31, 23), 2),
      _paid(DateTime(2026, 11, 5, 23), 4),
      _paid(DateTime(2026, 11, 6), 500),
    ]);
    expect(it.cadence, 'month');
    expect(it.buckets, hasLength(9));
    expect(it.totalSpendingMinor, 700);
    expect(it.buckets.first.spendingMinor, 100);
    expect(it.buckets.last.spendingMinor, 400);
  });

  test('a stretch is named the shortest way that is not ambiguous', () {
    String words(DateTime a, DateTime b) => span(a, b).words(now: now);
    expect(november.words(now: now), 'November');
    expect(words(DateTime(2025, 11), DateTime(2025, 11, 30)), 'November 2025');
    expect(words(DateTime(2026, 11, 3), DateTime(2026, 11, 17)), '3 – 17 Nov');
    expect(
      words(DateTime(2026, 10, 28), DateTime(2026, 11, 3)),
      '28 Oct – 3 Nov',
    );
    expect(words(DateTime(2026, 11, 3), DateTime(2026, 11, 3)), '3 Nov');
    expect(
      words(DateTime(2025, 12, 28), DateTime(2026, 1, 3)),
      '28 Dec 2025 – 3 Jan 2026',
    );
  });

  test('stepping back and on again comes to the same place', () {
    for (final start in <InsightsPeriod>[
      (resolution: AnalyticsResolution.thisMonth, dates: null),
      (resolution: AnalyticsResolution.thisWeek, dates: null),
      (resolution: AnalyticsResolution.dates, dates: november),
      (
        resolution: AnalyticsResolution.dates,
        dates: span(DateTime(2026, 11, 3), DateTime(2026, 11, 17)),
      ),
    ]) {
      final back = stepPeriod(start, back: true, now: now)!;
      expect(back, isNot(start));
      expect(stepPeriod(back, back: false, now: now), start);
    }
    const month = (resolution: AnalyticsResolution.thisMonth, dates: null);
    expect(stepPeriod(month, back: true, now: now)!.dates, november);
    expect(
      stepPeriod(month, back: false, now: now),
      isNull,
      reason: 'next month has not happened',
    );
    expect(
      stepPeriod(
        (resolution: AnalyticsResolution.years, dates: null),
        back: true,
        now: now,
      ),
      isNull,
    );
    expect(
      stepPeriod(
        (
          resolution: AnalyticsResolution.dates,
          dates: span(DateTime(2026, 3), DateTime(2026, 3, 31)),
        ),
        back: true,
        now: now,
      )!.dates,
      span(DateTime(2026, 2), DateTime(2026, 2, 28)),
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a month is picked, stepped and left again at $scale', (
      tester,
    ) async {
      final ledger = LocalLedger.openInMemoryForTests();
      addTearDown(ledger.close);
      final bank = ledger.addAccount(
        name: 'Everyday',
        type: domain.AccountType.bank,
        openingBalanceMinor: 50000000,
      );
      ledger.completeOnboarding();
      final today = DateTime.now();
      DateTime ago(int months) => DateTime(today.year, today.month - months, 1);
      for (final (months, major) in [(0, 111), (1, 222), (2, 333)]) {
        ledger.addManualTransaction(
          kind: domain.TransactionKind.expense,
          amountMinor: major * 100,
          occurredAt: ago(months),
          accountId: bank,
          description: 'Corner Shop',
        );
      }
      final model = SpendWiseController.forTests(ledger);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(body: InsightsScreen(viewModel: model)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('111'), findsWidgets);

      await tester.tap(find.byTooltip('Earlier'));
      await tester.pumpAndSettle();
      final last = periodOfMonth(ago(1)).label;
      expect(find.text(last), findsOneWidget);
      expect(find.text('222'), findsWidgets);

      await tester.tap(find.text(last));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pick two dates'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Pick two dates'));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(CloseButton).last);
      await tester.pumpAndSettle();
      // Nothing was picked, so the question still stands.
      expect(find.text('Pick two dates'), findsOneWidget);

      // A year at a time, and a month from it closes the sheet.
      final there = ago(2), name = DateFormat('MMM').format(there);
      if (there.year != ago(1).year) {
        await tester.ensureVisible(find.byTooltip('Year before'));
        await tester.tap(find.byTooltip('Year before'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text('Pick two dates'), findsNothing);
      expect(find.text('333'), findsWidgets);
      await tester.tap(find.byTooltip('Later'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Earlier'));
      await tester.pumpAndSettle();
      expect(find.text('333'), findsWidgets);
      IconButton arrow(String tip) => tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip(tip),
          matching: find.byType(IconButton),
        ),
      );
      expect(arrow('Earlier').onPressed, isNull, reason: 'nothing before it');
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Later'));
        await tester.pumpAndSettle();
      }
      expect(find.text('This month'), findsWidgets);
      expect(arrow('Later').onPressed, isNull);
      expect(
        model.uiViewPreference('insights_period'),
        'thisMonth',
        reason: 'a month looked up once is not remembered',
      );
    });
  }
}
