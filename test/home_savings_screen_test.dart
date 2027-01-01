import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/dashboard/coins/month_coins.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/settings/home_savings_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/widgets/chooser_kit.dart';
import 'package:spendwise/widgets/shape_kit.dart';

/// Saving is two choices now -- whether it comes out of the figure, and what
/// line sits underneath -- so the tests are about which question got answered
/// and whether the two stay independent. Never about pixels.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    final option = find.text(label);
    // scrollUntilVisible stops as soon as the finder matches, and a lazy list
    // builds a little beyond the viewport -- so the row can be "found" while
    // still sitting below the fold, and the tap lands on nothing. ensureVisible
    // is the one that actually brings it into view.
    await tester.scrollUntilVisible(option, 120);
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  /// How the coins stand now. 180,000 came in, so one is 9,000: 35,000 gone is
  /// four of them, and 40,000 put away is four.
  Evening coins(WidgetTester tester) =>
      MonthCoins(tester.widget<HomeCoins>(find.byType(HomeCoins)).view)
          .evenings
          .last;

  group('on Home', () {
    testWidgets('off draws nothing about savings', (tester) async {
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'off'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.textContaining('put away'), findsNothing);
      expect(find.text('Savings'), findsNothing);
      expect(coins(tester).marked, 0);
      expect(coins(tester).aside, 0);
    });

    testWidgets('a balance is a band and never enters the shape', (
      tester,
    ) async {
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'off', extra: 'balance'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.text('Savings'), findsOneWidget);
      expect(
        coins(tester).marked + coins(tester).aside,
        0,
        reason: 'a balance must never enter a picture of flow',
      );
    });

    testWidgets('what I put away is a line, not a change of shape', (
      tester,
    ) async {
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'off', extra: 'moved'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.textContaining('put away this period'), findsOneWidget);
      expect(coins(tester).marked, 0);
      expect(coins(tester).aside, 0);
    });

    testWidgets('each treatment reaches the coins', (tester) async {
      // Named on its own, saving leaves the stack as it leaves the figure.
      // Kept inside, its coins are marked and stay where they are.
      for (final (id, left, aside, marked) in const [
        ('siblings', 12, 4, 0),
        ('divided', 16, 0, 4),
      ]) {
        await pump(
          tester,
          DashboardScreen(
            viewModel: _Fake(style: id),
            onSeeLedger: () {},
            onOpenAccounts: () {},
          ),
        );
        expect(coins(tester).left, left, reason: id);
        expect(coins(tester).aside, aside, reason: id);
        expect(coins(tester).marked, marked, reason: id);
      }
    });

    test('a style that has gone still means what was chosen', () {
      // "seam" drew the saved part inside what was kept. So does the mark.
      expect(HomeSavingsStyle.fromId('seam'), HomeSavingsStyle.divided);
    });

    testWidgets('the two choices compose', (tester) async {
      // The whole reason for the split: this combination was unreachable.
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'available', extra: 'moved'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.text('Available'), findsOneWidget);
      expect(find.textContaining('put away this period'), findsOneWidget);
    });

    testWidgets('only what I can spend hides the saved figure entirely', (
      tester,
    ) async {
      // The money is yours; it is simply not available to you, and you would
      // rather not be shown a number for it.
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'available'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      expect(find.textContaining('put away'), findsNothing);
      // Its coins still stand to one side, or the picture would not add up.
      expect(coins(tester).marked, 0);
      expect(coins(tester).aside, 4);
      expect(find.text('Set aside'), findsOneWidget);
      expect(find.text('40,000'), findsNothing);
      expect(
        find.text(formatMinor(18000000 - 3500000 - 4000000, cents: false)),
        findsOneWidget,
      );
    });

    testWidgets('"nothing underneath" means nothing', (tester) async {
      // Even where the coins show the saved part. If you want the figure as
      // well, you ask for it -- otherwise the group label is a lie.
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'divided'),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.textContaining('put away'), findsNothing);
      expect(find.text('Savings'), findsNothing);
    });

    testWidgets('money taken back out is a different sentence', (tester) async {
      await pump(
        tester,
        DashboardScreen(
          viewModel: _Fake(style: 'off', extra: 'moved', out: true),
          onSeeLedger: () {},
          onOpenAccounts: () {},
        ),
      );
      expect(find.textContaining('taken back out of savings'), findsOneWidget);
      expect(find.textContaining('put away this'), findsNothing);
    });
  });

  group('choosing it', () {
    testWidgets('both questions are asked, and named apart', (tester) async {
      await pump(tester, HomeSavingsScreen(viewModel: _Fake(style: 'off')));
      expect(find.text('In the figure'), findsOneWidget);
      for (final style in HomeSavingsStyle.values) {
        await tester.scrollUntilVisible(find.text(style.title), 120);
        expect(find.text(style.title), findsOneWidget, reason: style.id);
      }
      await tester.scrollUntilVisible(find.text('Underneath'), 120);
      expect(find.text('Underneath'), findsOneWidget);
      for (final extra in HomeSavingsExtra.values) {
        await tester.scrollUntilVisible(find.text(extra.title), 120);
        expect(find.text(extra.title), findsOneWidget, reason: extra.id);
      }
    });

    testWidgets('picking a treatment stores it', (tester) async {
      final viewModel = _Fake(style: 'off');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      await choose(tester, HomeSavingsStyle.divided.title);
      expect(viewModel.preferences['home_savings'], 'divided');
    });

    testWidgets('picking a line underneath stores it separately', (
      tester,
    ) async {
      final viewModel = _Fake(style: 'off');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      await choose(tester, HomeSavingsExtra.moved.title);
      expect(viewModel.preferences['home_savings_extra'], 'moved');
      expect(
        viewModel.preferences['home_savings'],
        'off',
        reason: 'the figure treatment is a different question',
      );
    });

    testWidgets('choosing a treatment does not silently drop the line', (
      tester,
    ) async {
      // The failure the split exists to prevent: picking one and losing the
      // other without being told.
      final viewModel = _Fake(style: 'off', extra: 'moved');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      await choose(tester, HomeSavingsStyle.divided.title);
      expect(viewModel.preferences['home_savings'], 'divided');
      expect(viewModel.preferences['home_savings_extra'], 'moved');
    });

    testWidgets('one preview, at Home size, not a thumbnail per row', (
      tester,
    ) async {
      await pump(tester, HomeSavingsScreen(viewModel: _Fake(style: 'off')));
      expect(find.byType(HomeCoins), findsOneWidget);
      expect(find.byType(ChooserScreen), findsOneWidget);
    });

    testWidgets('the preview stays put while you scroll the options', (
      tester,
    ) async {
      // It used to sit at the top of the same list, so reaching an option
      // scrolled the answer off screen and the choice became a guess.
      await pump(tester, HomeSavingsScreen(viewModel: _Fake(style: 'off')));
      await tester.scrollUntilVisible(
        find.text(HomeSavingsExtra.moved.title),
        120,
      );
      expect(find.byType(HomeCoins), findsOneWidget);
    });

    testWidgets('the preview follows the selection', (tester) async {
      final viewModel = _Fake(style: 'off');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      expect(find.text('Still yours'), findsOneWidget);
      expect(find.text('Available'), findsNothing);

      await choose(tester, HomeSavingsStyle.available.title);

      expect(find.text('Available'), findsOneWidget);
      expect(find.text('Still yours'), findsNothing);
    });

    testWidgets('the figure travels to its new value rather than snapping', (
      tester,
    ) async {
      // The coins and the figure are one statement. A picture that redraws
      // beside a number that jumps reads as two unrelated things happening.
      final viewModel = _Fake(style: 'off');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      final before = formatMinor(18000000 - 3500000, cents: false);
      final after = formatMinor(18000000 - 3500000 - 4000000, cents: false);
      expect(find.text(before), findsOneWidget);

      final option = find.text(HomeSavingsStyle.available.title);
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text(after),
        findsNothing,
        reason: 'still on its way there a tenth of a second in',
      );
      expect(
        find.text(before),
        findsNothing,
        reason: 'and no longer where it was',
      );

      await tester.pumpAndSettle();
      expect(find.text(after), findsOneWidget);
    });

    testWidgets('and the coins change with it', (tester) async {
      final viewModel = _Fake(style: 'off');
      await pump(tester, HomeSavingsScreen(viewModel: viewModel));
      expect(coins(tester).marked, 0);

      await choose(tester, HomeSavingsStyle.divided.title);

      expect(coins(tester).marked, 4);
    });

    testWidgets('and it shows the real figures, not an abstraction', (
      tester,
    ) async {
      await pump(tester, HomeSavingsScreen(viewModel: _Fake(style: 'off')));
      expect(find.text('180,000 came in'), findsWidgets);
    });
  });
}

class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Fake({required String style, String extra = 'none', this.out = false})
    : preferences = {'home_savings': style, 'home_savings_extra': extra};

  final Map<String, String> preferences;
  final bool out;

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'current',
      name: 'Everyday',
      type: 'Bank',
      balance: MoneyViewData(10000000),
    ),
    AccountViewData(
      id: 'pot',
      name: 'Emergency fund',
      type: 'Savings',
      isIncluded: false,
      balance: MoneyViewData(25000000),
    ),
  ];

  /// Real entries, because the figures are derived from them now rather than
  /// handed over ready-made. A fake that reports totals its own ledger does
  /// not support cannot catch a sum going wrong.
  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'in',
      title: 'Salary',
      subtitle: '',
      amount: const MoneyViewData(18000000),
      kind: TransactionKind.income,
      occurredAt: _early(1),
      category: 'Income',
      accountId: 'current',
    ),
    TransactionViewData(
      id: 'out',
      title: 'Groceries',
      subtitle: '',
      amount: const MoneyViewData(3500000),
      kind: TransactionKind.expense,
      occurredAt: _early(2),
      category: 'Groceries',
      accountId: 'current',
    ),
    TransactionViewData(
      id: 't',
      title: 'To savings',
      subtitle: '',
      amount: const MoneyViewData(4000000),
      kind: TransactionKind.transfer,
      occurredAt: _early(3),
      category: 'Between your accounts',
      accountId: out ? 'pot' : 'current',
      toAccountId: out ? 'current' : 'pot',
    ),
  ];

  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(35000000),
    incomeThisMonth: MoneyViewData(18000000),
    spendingThisMonth: MoneyViewData(3500000),
    monthlyChangePercent: 80,
  );

  @override
  List<DebtViewData> get debts => const [];

  @override
  List<ReviewViewData> get reviews => const [];

  @override
  List<AlertViewData> get unroutedAlerts => const [];

  @override
  bool get showSavingsOnHome => preferences['home_savings'] != 'off';

  @override
  HomePeriod get homePeriod => HomePeriod.calendarMonth;

  @override
  String? viewPreference(String key) => preferences[key];

  @override
  void setViewPreference(String key, String value) => preferences[key] = value;

  @override
  Future<void> setShowSavingsOnHome(bool enabled) async {}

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

  /// The ledger's category list, which colour is now keyed to so a category
  /// holds one tone as its spending rank moves. Empty here: these fakes have
  /// no ledger, so tones fall back to the order of whatever is drawn, which
  /// is what every screen did before.
  @override
  List<CategoryViewData> get categories => const [];
}

/// The first minutes of this month, so it is this month on every day of it.
DateTime _early(int minute) =>
    DateTime(DateTime.now().year, DateTime.now().month, 1, 0, minute);
