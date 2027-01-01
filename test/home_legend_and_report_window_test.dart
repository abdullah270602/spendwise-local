import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/reports/report_hero.dart';
import 'package:spendwise/features/reports/spending_report.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

/// Two figures that were quietly wrong for anybody they happened to.
///
/// The first is the worst thing a money app can say: Home told somebody who
/// had just moved 300,000 into savings that they had overspent by 295,000,
/// while the shape drawn directly above those words showed an ordinary month.
/// The ribbon took saving out of what was kept only as far as there was kept
/// money to take it out of; the caption beside it subtracted the whole
/// figure. One clamp, present in one place and missing in the other.
///
/// The second is quieter and hit every monthly report: the previous period
/// was labelled "August 2026" and actually measured August 2nd onwards,
/// because a timestamp difference truncated a day. A salary landing on the
/// 1st vanished from the comparison, turning a fall in spending into what
/// read as a rise from nothing.
void main() {
  group('the figure and the coins set aside the same amount', () {
    Future<void> pumpHome(WidgetTester tester, _SavedMore model) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: DashboardScreen(
              viewModel: model,
              onSeeLedger: () {},
              onOpenAccounts: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('saving more than was kept does not read as overspending', (
      tester,
    ) async {
      // 100,000 came in, 95,000 went out, and 300,000 of money that was
      // already in the account moved into savings. Nothing was overspent --
      // but the caption subtracted the whole 300,000 from the 5,000 that had
      // been kept and announced a 295,000 overspend, beside a shape drawing
      // an ordinary month.
      await pumpHome(tester, _SavedMore());

      expect(find.text('Overspent'), findsNothing);
      expect(
        find.textContaining('-'),
        findsNothing,
        reason: 'nothing on Home should be negative in a month that saved',
      );
    });

    testWidgets('and the coins agree with the words beside it', (tester) async {
      await pumpHome(tester, _SavedMore());

      // One clamp serves the figure and the coins, so the picture and its own
      // label cannot describe two different months.
      final view = tester.widget<HomeCoins>(find.byType(HomeCoins)).view;
      final now = view.on(null);
      expect(now.kept, 500000);
      // Everything kept was put away, and no more than that.
      expect(view.savingOf(now), 500000);
      expect(view.leftOf(now), 0);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
    });
  });

  group('every savings style survives saving more than was kept', () {
    // The denominator is the whole point of the shape, and there are five
    // ways to draw what saving does to it. The clamp that stops a month
    // reading as overspent lives in the legend and in the ribbon separately,
    // and `setsSavingAside` is true for two styles while the ribbon only
    // reduced itself for one -- so "it works" had to be checked against each
    // of them rather than against the default.
    for (final style in HomeSavingsStyle.values) {
      testWidgets('${style.id}: nothing on Home reads as overspent', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: SpendWiseTheme.dark,
            home: Scaffold(
              body: DashboardScreen(
                viewModel: _SavedMore(style: style.id),
                onSeeLedger: () {},
                onOpenAccounts: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Overspent'),
          findsNothing,
          reason: 'a month that put money away did not overspend',
        );

        // The part is never bigger than the whole, whichever way saving is
        // drawn: what is left and what went cannot exceed what came in.
        final view = tester.widget<HomeCoins>(find.byType(HomeCoins)).view;
        final now = view.on(null);
        expect(view.leftOf(now), isNonNegative);
        expect(view.leftOf(now) + view.asideOf(now) + now.spent, now.received);
      });
    }

    testWidgets('and the denominator is the same figure in every style', (
      tester,
    ) async {
      // Whatever saving does to the picture, it does not change what came in.
      // If it did, the same month would be a different size depending on a
      // display setting.
      final denominators = <String, int>{};
      for (final style in HomeSavingsStyle.values) {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: SpendWiseTheme.dark,
            home: Scaffold(
              body: DashboardScreen(
                viewModel: _SavedMore(style: style.id),
                onSeeLedger: () {},
                onOpenAccounts: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        denominators[style.id] = tester
            .widget<HomeCoins>(find.byType(HomeCoins))
            .view
            .figures
            .received;
      }

      expect(denominators.values.toSet(), hasLength(1));
      expect(denominators.values.first, 10000000);
    });
  });

  group('a monthly report compares against the whole month before', () {
    ReportData reportOf(List<TransactionViewData> items) => ReportData.gather(
      currency: 'PKR',
      request: ReportRequest(
        from: DateTime(2026, 9),
        to: DateTime(2026, 9, 30),
        template: ReportTemplate.ribbon,
        label: 'September 2026',
      ),
      transactions: items,
      accounts: const [],
    );

    TransactionViewData spend(DateTime when, int minor) => TransactionViewData(
      id: '$when-$minor',
      title: 'Shop',
      subtitle: '',
      amount: MoneyViewData(minor),
      kind: TransactionKind.expense,
      occurredAt: when,
      category: 'Groceries',
    );

    test('the first of the previous month is inside the comparison', () {
      // The bug in one line: this expense is dated the 1st, the report says
      // it is comparing against "August 2026", and it used to count nothing.
      final report = reportOf([
        spend(DateTime(2026, 8, 1, 10), 5000000),
        spend(DateTime(2026, 9, 12, 10), 1000000),
      ]);

      expect(report.previousLabel, 'August 2026');
      expect(
        report.previousSpentMinor,
        5000000,
        reason: 'August the 1st is in August',
      );
      expect(
        report.spentDeltaMinor,
        -4000000,
        reason: 'spending fell by 40,000; it used to read as a rise',
      );
    });

    test('and the last of the previous month still is too', () {
      final report = reportOf([spend(DateTime(2026, 8, 31, 23), 5000000)]);
      expect(report.previousSpentMinor, 5000000);
    });

    test('while July stays out of it', () {
      final report = reportOf([spend(DateTime(2026, 7, 31, 23), 5000000)]);
      expect(
        report.previousSpentMinor,
        0,
        reason: 'the window before September is August, not August and July',
      );
    });
  });
}

/// A month that kept a little and put away a lot: 100,000 in, 95,000 out,
/// and 300,000 of money that was already sitting there moved into savings.
///
/// Deliberately built from entries rather than handed-over totals, because a
/// fake that reports figures its own ledger cannot produce is a fake that
/// cannot catch a sum going wrong.
class _SavedMore extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _SavedMore({this.style = 'available'});

  /// Which of the five ways of drawing saving this run is testing.
  final String style;

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'current',
      name: 'Everyday',
      type: 'bank',
      balance: MoneyViewData(500000),
    ),
    AccountViewData(
      id: 'pot',
      name: 'Emergency fund',
      type: 'savings',
      isIncluded: false,
      balance: MoneyViewData(30000000),
    ),
  ];

  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'in',
      title: 'Salary',
      subtitle: '',
      amount: const MoneyViewData(10000000),
      kind: TransactionKind.income,
      occurredAt: _early(1),
      category: 'Income',
      accountId: 'current',
    ),
    TransactionViewData(
      id: 'out',
      title: 'Rent',
      subtitle: '',
      amount: const MoneyViewData(9500000),
      kind: TransactionKind.expense,
      occurredAt: _early(2),
      category: 'Bills',
      accountId: 'current',
    ),
    TransactionViewData(
      id: 'put-away',
      title: 'To Emergency fund',
      subtitle: '',
      amount: const MoneyViewData(30000000),
      kind: TransactionKind.transfer,
      occurredAt: _early(3),
      category: 'Between your accounts',
      accountId: 'current',
      toAccountId: 'pot',
    ),
  ];

  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(30500000),
    incomeThisMonth: MoneyViewData(10000000),
    spendingThisMonth: MoneyViewData(9500000),
    monthlyChangePercent: 5,
  );

  @override
  List<DebtViewData> get debts => const [];

  @override
  List<ReviewViewData> get reviews => const [];

  @override
  List<AlertViewData> get unroutedAlerts => const [];

  @override
  List<CategoryViewData> get categories => const [];

  @override
  bool get showSavingsOnHome => true;

  @override
  HomePeriod get homePeriod => HomePeriod.calendarMonth;

  @override
  String? viewPreference(String key) => key == 'home_savings' ? style : null;

  @override
  void setViewPreference(String key, String value) {}

  @override
  bool get busy => false;

  @override
  String? get errorMessage => null;

  /// Home asks for the breakdown over the window it resolved itself rather
  /// than taking the dashboard's, so a fake standing in for the ledger has to
  /// answer that question too. The window is ignored here: these fixtures
  /// hold one period's worth of entries and nothing outside it.
  @override
  List<CategorySpendViewData> categorySpendingIn({
    required DateTime from,
    required DateTime to,
  }) => dashboard.categorySpending;

  @override
  List<SourceViewData> get sources => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The first minutes of this month, so it is this month on every day of it.
DateTime _early(int minute) =>
    DateTime(DateTime.now().year, DateTime.now().month, 1, 0, minute);
