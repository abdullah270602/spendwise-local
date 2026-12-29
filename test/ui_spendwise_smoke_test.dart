import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/parser_health.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/settings/export_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/widgets/shape_kit.dart' show Eyebrow;

void main() {
  testWidgets('home states the month as a shape, not a stack of cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: _FakeViewModel()),
      ),
    );
    await tester.pumpAndSettle();
    // Said once each: what came in, what is left of it, what has gone.
    expect(find.text('4,000 came in'), findsOneWidget);
    // 4,000 arrived, 1,500 left, so 2,500 is still yours.
    expect(find.text('Still yours'), findsOneWidget);
    expect(find.text('2,500'), findsOneWidget);
    expect(find.text('Gone'), findsOneWidget);
    expect(find.text('1,500'), findsOneWidget);
    expect(find.byTooltip('Settings and privacy'), findsOneWidget);
  });

  testWidgets('settings sits on Home and manual entry stays account-gated', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: _EmptyViewModel()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Record something by hand'), findsNothing);
    // The bar is four destinations of daily work; settings is a control.
    expect(find.text('Settings'), findsNothing);
    await tester.tap(find.byTooltip('Settings and privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Settings & privacy'), findsOneWidget);
  });

  testWidgets('settings shows the installed version and GitHub repository', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'SpendWise',
      packageName: 'com.spendwise.app',
      version: '0.9.4',
      buildNumber: '19',
      buildSignature: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SettingsScreen(viewModel: _EmptyViewModel()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('GitHub repository'), 400);
    await tester.pumpAndSettle();
    expect(find.text('v0.9.4 (19)'), findsOneWidget);
    expect(find.text('GitHub repository'), findsOneWidget);
    expect(
      find.text('github.com/abdullah270602/spendwise-local'),
      findsOneWidget,
    );
  });

  testWidgets('transaction with no evidence uses accurate source copy', (
    tester,
  ) async {
    final transaction = TransactionViewData(
      id: 'manual',
      title: 'Cash purchase',
      subtitle: 'Everyday',
      amount: const MoneyViewData(-1000),
      kind: TransactionKind.expense,
      occurredAt: DateTime(2026, 8, 22),
      category: 'Other',
      evidenceCount: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(
          viewModel: _FakeViewModel(),
          transaction: transaction,
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Where this came from'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('You, by hand'), findsOneWidget);
    await tester.tap(find.text('Where this came from'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You typed this'), findsOneWidget);
    expect(find.textContaining('one supporting observation'), findsNothing);
    expect(find.text('Expense'), findsOneWidget, reason: 'said once');
  });

  testWidgets('transaction edit recovers from a stale account assignment', (
    tester,
  ) async {
    final transaction = TransactionViewData(
      id: 'notification-entry',
      title: 'Card purchase',
      subtitle: 'Deleted account',
      amount: const MoneyViewData(-2500),
      kind: TransactionKind.expense,
      occurredAt: DateTime(2026, 8, 22),
      category: 'Shopping',
      accountId: 'no-longer-active',
      evidenceCount: 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(
          viewModel: _FakeViewModel(),
          transaction: transaction,
        ),
      ),
    );

    // The account this was filed against has gone. Its row still opens, and
    // offers the accounts there are.
    await tester.tap(find.text('No account'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Which account?'), findsOneWidget);
    expect(find.text('Everyday'), findsOneWidget);
  });

  testWidgets('export labels transaction types for people, not enums', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: ExportScreen(viewModel: _FakeViewModel()),
      ),
    );
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Transfer'), findsOneWidget);
    expect(find.text('expense'), findsNothing);
  });

  testWidgets('home can recover currently visible notifications', (
    tester,
  ) async {
    final model = _BatchImportViewModel();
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
    // The answer is only up for a few seconds, so the coins land first.
    await tester.pumpAndSettle();

    await tester.tap(find.text('Missing something? Scan'));
    await tester.pumpAndSettle();

    expect(model.trayScans, 1);
    expect(find.text('Picked up 2 alerts you were missing.'), findsOneWidget);
  });

  testWidgets('first account accepts grouped balance and closes cleanly', (
    tester,
  ) async {
    // The empty wallet is as wide as the screen, so the screen is a phone's.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final viewModel = _AccountCreateViewModel();
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: AnimatedBuilder(
            animation: viewModel,
            builder: (_, _) => AccountsWallet(viewModel: viewModel),
          ),
        ),
      ),
    );

    expect(find.text('No accounts yet.'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Add your first account'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'UBL',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Opening balance'),
      '477379',
    );
    expect(find.text('477,379'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('UBL'), findsOneWidget);
    // Figures are bare here; the currency is stated where one is typed.
    expect(find.text('477,379'), findsWidgets);
  });

  testWidgets('account management exposes protected deletion', (tester) async {
    final viewModel = _AccountSourcesViewModel();
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: AccountsWallet(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Enabled Bank'), findsNothing);
    // A row opens the account's page, with its settings below its entries.
    await tester.tap(find.text('Everyday'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Remove account'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Adjust balance'), findsOneWidget);

    await tester.tap(find.text('Notification sources'));
    await tester.pumpAndSettle();
    expect(find.text('Enabled Bank'), findsOneWidget);
    expect(find.text('Disabled Bank'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Removing asks first.
    await tester.tap(find.text('Remove account'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Everyday?'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('savings can be selected during account creation', (
    tester,
  ) async {
    // The empty wallet is as wide as the screen, so the screen is a phone's.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final viewModel = _AccountCreateViewModel();
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: AnimatedBuilder(
            animation: viewModel,
            builder: (_, _) => AccountsWallet(viewModel: viewModel),
          ),
        ),
      ),
    );

    await tester.tap(
      find.widgetWithText(FilledButton, 'Add your first account'),
    );
    await tester.pumpAndSettle();
    // Every kind is on show; there is no menu to open first.
    await tester.tap(find.text('Savings'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Savings stay visible here, but are excluded from Available to spend.',
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'Rainy day',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Opening balance'),
      '200000',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Rainy day'), findsOneWidget);
    // Nothing spendable exists, so the screen answers for savings instead,
    // once: a single group is not headed with what the figure already said.
    expect(find.text('Available to spend'), findsNothing);
    expect(find.text('Available'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is Eyebrow && w.text == 'Savings'),
      findsOneWidget,
    );
    expect(find.text('200,000'), findsWidgets);
  });

  testWidgets('savings stay visible but separate from spendable money', (
    tester,
  ) async {
    final viewModel = _SavingsViewModel();
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: AccountsWallet(viewModel: viewModel)),
      ),
    );

    // No grand total here any more: it answered a question this screen is
    // not asking, and invited a comparison with Home that it always lost.
    // The screen keeps its name, the way Insights does.
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('125,000'), findsNothing);
    expect(find.text('Available to spend'), findsOneWidget);
    // Only savings are headed: the figure at the top is what is available.
    expect(find.text('Available'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is Eyebrow && w.text == 'Savings'),
      findsOneWidget,
    );
    expect(find.text('25,000'), findsWidgets);
    expect(find.text('100,000'), findsWidgets);
    expect(find.text('Emergency fund'), findsOneWidget);
  });

  testWidgets('home answers what happened, not what is held', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: _SavingsViewModel()),
      ),
    );
    await tester.pumpAndSettle();

    // Balances belong to Accounts. Home is about the month that just passed,
    // and this fixture has no movement in it.
    expect(find.textContaining('Nothing has moved in'), findsOneWidget);
    expect(find.text('Emergency fund'), findsNothing);
    expect(find.text('PKR 25,000'), findsNothing);
    expect(find.text('PKR 125,000'), findsNothing);
  });

  testWidgets('Insights does not restate what Accounts already says', (
    tester,
  ) async {
    // The balances card used to sit at the top of Detail, repeating what
    // Accounts shows. Two screens quoting the same figures is how they end
    // up disagreeing in front of the user.
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: InsightsScreen(viewModel: _SavingsViewModel())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.pumpAndSettle();

    expect(find.text('Total tracked'), findsNothing);
    expect(find.text('Available to spend'), findsNothing);
    expect(find.text('PKR 125,000'), findsNothing);
  });

  testWidgets('cash is never nagged about digits it cannot have', (
    tester,
  ) async {
    // Cash has no account number because banknotes have none, and it is
    // deliberately kept out of alert routing, so warning that alerts cannot
    // reach it describes something that will never happen and cannot be
    // fixed. The bucket is made automatically, which means everybody who
    // finishes setup would see this.
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: AccountsWallet(viewModel: _CashViewModel())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cash'), findsWidgets, reason: 'the bucket is on screen');
    expect(
      find.textContaining('no last digits saved'),
      findsNothing,
      reason: 'and nothing is asking it for a number it cannot have',
    );
  });

  testWidgets('a bank without digits is still warned about', (tester) async {
    // The other half: proving the exemption is about cash and did not
    // quietly switch the warning off for everybody.
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: AccountsWallet(viewModel: _NoDigitsViewModel())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('no last digits saved'), findsOneWidget);
  });
}

class _AccountCreateViewModel extends _FakeViewModel {
  List<AccountViewData> _accounts = const [];

  @override
  List<AccountViewData> get accounts => _accounts;

  @override
  Future<void> addAccount(
    String name,
    String type,
    MoneyViewData openingBalance,
  ) async {
    _accounts = [
      AccountViewData(
        id: 'created',
        name: name,
        type: type,
        balance: openingBalance,
        isIncluded: !type.toLowerCase().contains('saving'),
      ),
    ];
    notifyListeners();
  }
}

class _SavingsViewModel extends _FakeViewModel {
  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(12500000),
    spendableBalance: MoneyViewData(2500000),
    savingsBalance: MoneyViewData(10000000),
    incomeThisMonth: MoneyViewData(0),
    spendingThisMonth: MoneyViewData(0),
    monthlyChangePercent: 0,
  );

  /// Balances only, and no movement whatsoever -- which is the whole point of
  /// this fixture. The base fake's entries would be movement, and the zeroes
  /// above would then be a claim its own ledger contradicts.
  @override
  List<TransactionViewData> get transactions => const [];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'daily',
      name: 'Everyday',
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
}

class _EmptyViewModel extends _FakeViewModel {
  @override
  List<AccountViewData> get accounts => const [];
  @override
  List<TransactionViewData> get transactions => const [];
}

class _CashViewModel extends _FakeViewModel {
  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'bank',
      balance: MoneyViewData(2500000),
      suffix: '1234',
    ),
    AccountViewData(
      id: 'cash',
      name: 'Cash',
      type: 'cash',
      balance: MoneyViewData(1200000),
    ),
  ];
}

class _NoDigitsViewModel extends _FakeViewModel {
  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'bank',
      balance: MoneyViewData(2500000),
    ),
  ];
}

class _AccountSourcesViewModel extends _FakeViewModel {
  @override
  List<SourceViewData> get sources => const [
    SourceViewData(
      packageName: 'pk.enabled.bank',
      label: 'Enabled Bank',
      enabled: true,
    ),
    SourceViewData(
      packageName: 'pk.disabled.bank',
      label: 'Disabled Bank',
      enabled: false,
    ),
  ];
}

class _BatchImportViewModel extends _FakeViewModel
    implements SpendWiseAdvancedViewModel {
  int trayScans = 0;

  /// Nothing captured: this fake is about batch import, not reading accuracy.
  @override
  ParserHealth parserHealth() => const ParserHealth(sources: []);

  @override
  List<AlertViewData> skippedAlerts({String? packageName}) => const [];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Meezan Current',
      type: 'Bank',
      balance: MoneyViewData(0),
    ),
    AccountViewData(
      id: 'wallet',
      name: 'NayaPay',
      type: 'Wallet',
      balance: MoneyViewData(0),
    ),
  ];

  /// Home asks for the breakdown over the window it resolved itself, so a
  /// fake standing in for the ledger has to answer that question too.
  @override
  List<CategorySpendViewData> categorySpendingIn({
    required DateTime from,
    required DateTime to,
  }) => dashboard.categorySpending;

  @override
  Future<List<String>> declaredPermissions() async => const [
    'android.permission.USE_BIOMETRIC',
  ];
  @override
  bool get busy => false;
  @override
  bool get demoDataEnabled => false;
  @override
  String? get errorMessage => null;
  @override
  DeletedAccountViewData? get lastDeletedAccount => null;
  @override
  bool get showSavingsOnHome => false;
  @override
  List<String> get ownNames => const [];

  final Map<String, String> viewPreferences = {};

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) async {}

  @override
  List<AlertViewData> alerts({
    String? packageName,
    bool onlyUnresolved = true,
  }) => const [];

  @override
  List<AlertViewData> get unroutedAlerts => const [];

  @override
  bool isSharedSource(String packageName) => false;

  @override
  List<CategoryViewData> get categories => const [
    CategoryViewData(id: 'food', name: 'Food & dining', kind: 'expense'),
    CategoryViewData(id: 'other', name: 'Other', kind: 'both'),
  ];

  @override
  Future<String> addCategory(String name, {String kind = 'expense'}) async =>
      name;

  @override
  Future<void> removeCategory(String id) async {}

  @override
  List<DebtViewData> get debts => const [];

  @override
  Future<void> openDebt({
    required String transactionId,
    required DebtKind kind,
    required String counterparty,
    String? note,
  }) async {}

  @override
  Future<void> changeDebtKind({
    required String debtId,
    required DebtKind kind,
  }) async {}

  @override
  Map<String, String> unresolvedAlertStatuses(String? packageName) => const {};

  @override
  Future<void> restoreAlerts(Map<String, String> statuses) async {}

  @override
  Future<void> settleDebt({
    required String debtId,
    required MoneyViewData amount,
    String? transactionId,
    bool replacingByHand = false,
  }) async {}

  @override
  Future<void> closeDebt(String id) async {}

  @override
  Future<void> removeDebt(String id) async {}

  HomePeriod _homePeriod = HomePeriod.calendarMonth;

  @override
  HomePeriod get homePeriod => _homePeriod;

  @override
  void setHomePeriod(HomePeriod period) {
    _homePeriod = period;
    notifyListeners();
  }

  @override
  String? viewPreference(String key) => viewPreferences[key];

  @override
  void setViewPreference(String key, String value) =>
      viewPreferences[key] = value;

  @override
  Future<void> addDetailedAccount(AccountCreationDraft draft) async {}
  @override
  Future<void> archiveAccount(String id) async {}
  @override
  Future<void> correctTransaction(
    String id,
    TransactionCorrectionDraft draft,
  ) async {}
  @override
  void dismissError() {}
  @override
  Future<void> exportLedger(ExportRequest request) async {}
  @override
  Future<void> restoreAccount(String id) async {}
  @override
  Future<NotificationTrayScanViewData> scanNotificationTray() async {
    trayScans++;
    return const NotificationTrayScanViewData(
      status: NotificationTrayScanViewStatus.completed,
      activeCount: 4,
      eligibleCount: 3,
      queuedCount: 2,
      duplicateCount: 1,
    );
  }

  @override
  Future<void> setDemoDataEnabled(bool enabled) async {}
  @override
  Future<void> setShowSavingsOnHome(bool enabled) async {}
  @override
  Future<void> setOwnNames(List<String> names) async {}
  @override
  Future<void> setAccountCurrentBalance(
    String id,
    MoneyViewData balance,
  ) async {}
  @override
  Future<void> updateDetailedAccount(
    String id,
    AccountUpdateDraft draft,
  ) async {}
}

class _FakeViewModel extends ChangeNotifier implements SpendWiseViewModel {
  @override
  bool get onboardingComplete => true;
  @override
  bool get notificationAccessGranted => true;
  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(2500000),
    incomeThisMonth: MoneyViewData(400000),
    spendingThisMonth: MoneyViewData(150000),
    monthlyChangePercent: 12,
  );
  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'Bank',
      balance: MoneyViewData(2500000),
      suffix: '1234',
    ),
  ];

  /// The entries the dashboard above is a summary of. Home works out what
  /// came in and what went from these, over the window it names, so the
  /// 4,000 the dashboard reports has to be an entry a person could point at.
  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: '0',
      title: 'Salary',
      subtitle: 'Everyday',
      amount: const MoneyViewData(400000),
      kind: TransactionKind.income,
      occurredAt: DateTime.now(),
      // Not 'Income': Export draws the kinds it can filter by, and a category
      // sharing a kind's name makes that list read as two of one kind.
      category: 'Salary',
      accountId: 'bank',
    ),
    TransactionViewData(
      id: '1',
      title: 'Groceries',
      subtitle: 'Everyday',
      amount: const MoneyViewData(-150000),
      kind: TransactionKind.expense,
      occurredAt: DateTime.now(),
      category: 'Food & dining',
      accountId: 'bank',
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
