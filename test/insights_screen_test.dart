import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/insights/category_entries_screen.dart';
import 'package:spendwise/features/insights/category_ranking.dart';
import 'package:spendwise/features/insights/day_columns.dart';
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

void main() {
  /// A real phone. At the 800x600 default a header can hold almost anything.
  Future<void> pump(
    WidgetTester tester, {
    _InsightsModel? model,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: InsightsScreen(viewModel: model ?? _InsightsModel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the period is the title, and changes from there', (
    tester,
  ) async {
    await pump(tester);

    // Balances are what Accounts is for; they are not repeated here.
    expect(find.text('Total tracked'), findsNothing);
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('3,900'), findsOneWidget);

    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    expect(find.text('Pick two dates'), findsOneWidget);
    // One tap answers it, and the sheet is gone.
    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();
    expect(find.text('Pick two dates'), findsNothing);
    await tester.pumpAndSettle();

    expect(find.text('This week'), findsOneWidget);
    expect(find.text('This month'), findsNothing);
  });

  testWidgets('tapping a category asks the whole screen about it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Food & dining'));
    await tester.pumpAndSettle();

    expect(find.text('Spent on Food & dining'), findsOneWidget);
    // Once as the figure, once on its row, which has not moved or changed.
    expect(find.text('1,500'), findsNWidgets(2));
    expect(
      find.text('Entertainment'),
      findsOneWidget,
      reason:
          'the others dim but stay: the breakdown is computed across every '
          'category whatever is selected',
    );
    expect(find.text('2,400'), findsOneWidget);

    await tester.tap(find.text('Show all spending'));
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('3,900'), findsOneWidget);
  });

  testWidgets('its entries are the ones the figure was added up from', (
    tester,
  ) async {
    await pump(
      tester,
      model: _InsightsModel(before: [(1, 90000, 'Food & dining')]),
    );
    await tester.tap(find.text('Food & dining'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See 2 entries'));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryEntriesScreen), findsOneWidget);
    expect(find.text('Corner shop'), findsOneWidget);
    expect(find.text('Bakery'), findsOneWidget);
    expect(find.text('1,500'), findsOneWidget);
    expect(
      find.text('Earlier'),
      findsNothing,
      reason: 'last month is not part of this month',
    );
    expect(find.text('Cinema'), findsNothing);
  });

  testWidgets('dragging along the days reads one, and lets it go', (
    tester,
  ) async {
    await pump(
      tester,
      model: _InsightsModel(before: [(1, 90000, 'Food & dining')]),
    );
    expect(find.textContaining('than this point last month.'), findsOneWidget);

    final days = tester.getRect(find.byType(DayColumns));
    final finger = await tester.startGesture(
      days.centerRight - const Offset(5, 0),
    );
    await finger.moveBy(
      const Offset(-30, 0),
      timeStamp: const Duration(milliseconds: 200),
    );
    await finger.moveBy(const Offset(40, 0));
    await tester.pumpAndSettle();
    // Past the last day there is, so it reads today.
    expect(find.textContaining('Spent, '), findsOneWidget);
    expect(find.text('3,900'), findsOneWidget);

    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
  });

  testWidgets('a tap holds a day and a second tap lets go', (tester) async {
    await pump(tester);
    final today = tester.getRect(find.byType(DayColumns)).centerRight;
    await tester.tapAt(today - const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Spent, '), findsOneWidget);
    await tester.tapAt(today - const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
  });

  group('the comparison', () {
    testWidgets('is one plain sentence', (tester) async {
      await pump(
        tester,
        model: _InsightsModel(before: [(1, 510000, 'Food & dining')]),
      );
      expect(
        find.text('1,200 less than this point last month.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Entertainment'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('last month'),
        findsNothing,
        reason: 'nothing went on it then, and more than nothing is not news',
      );
    });

    testWidgets('is absent without an earlier period', (tester) async {
      await pump(tester);
      expect(find.textContaining('last month'), findsNothing);
    });

    test('is not made against a month the ledger was started partway into', () {
      SpendingAnalytics read(int firstDay) => SpendingAnalytics.calculate(
        currency: 'PKR',
        transactions: [
          _InsightsModel._spent('Now', 100, 'Food', DateTime(2026, 3, 20)),
          _InsightsModel._spent(
            'Then',
            100,
            'Food',
            DateTime(2026, 2, firstDay),
          ),
        ],
        resolution: AnalyticsResolution.thisMonth,
        now: DateTime(2026, 3, 20),
      );
      expect(read(1).comparable, isTrue);
      expect(read(12).comparable, isFalse);
      expect(read(12).previousSpendingMinor, 100);
    });
  });

  testWidgets('what it leaves out is stated, all of it', (tester) async {
    // Lend a large sum and the figure is smaller than you remember; this is
    // the line that says why.
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();

    expect(find.textContaining('between your own accounts'), findsOneWidget);
    expect(find.textContaining('lent, borrowed or held'), findsOneWidget);
  });

  testWidgets('nothing overflows at twice the text size', (tester) async {
    await pump(
      tester,
      textScale: 2,
      model: _InsightsModel(before: [(1, 90000, 'Food & dining')]),
    );
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final row = find.descendant(
      of: find.byType(CategoryRanking),
      matching: find.text('Food & dining'),
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Spent on Food & dining'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the days', () {
    SpendingAnalytics analytics(List<int> spent, {int slots = 31}) =>
        SpendingAnalytics(
          resolution: slots == 31
              ? AnalyticsResolution.thisMonth
              : AnalyticsResolution.years,
          category: null,
          buckets: [
            for (final (i, minor) in spent.indexed)
              AnalyticsBucket(
                start: DateTime(2026, 1, i + 1),
                label: '',
                spendingMinor: minor,
                incomeMinor: 0,
              ),
          ],
          categories: const [],
          categoryChanges: const [],
          weekdaySpending: const [],
          totalSpendingMinor: spent.fold(0, (a, b) => a + b),
          totalIncomeMinor: 0,
          previousSpendingMinor: 0,
          endExclusive: DateTime(2027),
          currency: 'PKR',
        );

    Future<void> draw(WidgetTester tester, SpendingAnalytics value) =>
        tester.pumpWidget(
          MaterialApp(
            theme: SpendWiseTheme.dark,
            home: Scaffold(body: DayColumns(analytics: value)),
          ),
        );

    List<double> heights(WidgetTester tester) {
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => '${paint.painter}')
          .firstWhere((text) => text.startsWith('DayColumns('));
      return painter
          .substring('DayColumns('.length, painter.indexOf(';'))
          .split(' ')
          .map(double.parse)
          .toList();
    }

    testWidgets('stand in proportion to what was spent', (tester) async {
      await draw(tester, analytics([100, 0, 400]));
      await tester.pumpAndSettle();
      expect(heights(tester), [.25, 0, 1]);
    });

    testWidgets('survive nothing spent, one day and a hundred and twenty', (
      tester,
    ) async {
      for (final spent in [
        [0],
        List.filled(31, 0),
        List.generate(120, (i) => i % 7 * 100),
      ]) {
        await draw(tester, analytics(spent, slots: spent.length));
        await tester.pumpAndSettle();
        expect(heights(tester), hasLength(spent.length));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('travel to a new period instead of being replaced', (
      tester,
    ) async {
      await draw(tester, analytics([100, 100, 100, 400]));
      await tester.pumpAndSettle();
      await draw(tester, analytics([400, 100], slots: 2));
      await tester.pump();
      expect(heights(tester).last, 1, reason: 'still where today was');
      await tester.pump(const Duration(milliseconds: 60));
      expect(heights(tester).last, allOf(lessThan(1), greaterThan(.25)));
      await tester.pumpAndSettle();
      expect(heights(tester), [1, .25]);
    });
  });
}

class _InsightsModel extends ChangeNotifier implements SpendWiseViewModel {
  _InsightsModel({this.before = const []});

  /// Entries from the month before, as (day, minor units, category).
  final List<(int, int, String)> before;

  /// Everything this month is dated today, so the fixture means the same thing
  /// on the 1st as on the 31st.
  @override
  List<TransactionViewData> get transactions {
    final now = DateTime.now();
    return [
      _spent('Cinema', 240000, 'Entertainment', now),
      _spent('Corner shop', 100000, 'Food & dining', now),
      _spent('Bakery', 50000, 'Food & dining', now),
      TransactionViewData(
        id: 'income',
        title: 'Salary',
        subtitle: 'Daily',
        amount: const MoneyViewData(5000000),
        kind: TransactionKind.income,
        occurredAt: now,
        category: 'Income',
      ),
      for (final (day, minor, category) in before)
        _spent(
          'Earlier',
          minor,
          category,
          DateTime(now.year, now.month - 1, day),
        ),
    ];
  }

  static TransactionViewData _spent(
    String title,
    int minor,
    String category,
    DateTime at,
  ) => TransactionViewData(
    id: '$title $category',
    title: title,
    subtitle: 'Daily',
    amount: MoneyViewData(-minor),
    kind: TransactionKind.expense,
    occurredAt: at,
    category: category,
  );

  @override
  bool get onboardingComplete => true;
  @override
  bool get notificationAccessGranted => true;
  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(0),
    incomeThisMonth: MoneyViewData(0),
    spendingThisMonth: MoneyViewData(0),
    monthlyChangePercent: 0,
  );
  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'daily',
      name: 'Daily',
      type: 'bank',
      balance: MoneyViewData(2500000),
    ),
    AccountViewData(
      id: 'savings',
      name: 'Emergency fund',
      type: 'savings',
      balance: MoneyViewData(10000000),
      isIncluded: false,
    ),
  ];
  @override
  List<ReviewViewData> get reviews => const [];
  @override
  List<SourceViewData> get sources => const [];
  @override
  Future<void> addAccount(
    String name,
    String type,
    MoneyViewData openingBalance,
  ) async {}
  @override
  Future<void> completeOnboarding() async {}
  @override
  Future<void> deleteTransaction(String id) async {}
  @override
  Future<void> restoreTransaction(String id) async {}
  @override
  Future<void> eraseAllData() async {}
  @override
  Future<void> exportData() async {}
  @override
  Future<void> requestNotificationAccess() async {}
  @override
  Future<void> resolveReview(String id, {required bool merge}) async {}
  @override
  Future<void> saveManualTransaction(ManualTransactionDraft draft) async {}
  @override
  Future<void> setSourceEnabled(String packageName, bool enabled) async {}
}
