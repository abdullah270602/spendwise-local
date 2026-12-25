import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/widgets/shape_kit.dart';

/// "Balance now" answers how much can be spent.
///
/// It was once the plain total of the everyday accounts, so money held for
/// somebody else -- which lands in an account and looks exactly like the
/// owner's own -- was counted as theirs. Accounts had always taken it off the
/// top; one account holding nothing but a relative's 100,000 read "Available
/// to spend 0" there and "Balance now 100,000" here, about the same money on
/// the same day.
void main() {
  final now = DateTime.now();

  DateTime thisMonthOn(int day) => DateTime(now.year, now.month, day, 12);

  TransactionViewData earn(
    String title,
    DateTime when,
    int minor, {
    String? debtId,
  }) => TransactionViewData(
    id: title,
    title: title,
    subtitle: 'Everyday',
    amount: MoneyViewData(minor),
    kind: TransactionKind.income,
    occurredAt: when,
    category: 'Income',
    accountId: 'bank',
    debtId: debtId,
  );

  DebtViewData held(String id, int minor, {int settledMinor = 0}) =>
      DebtViewData(
        id: id,
        kind: DebtKind.holding,
        counterparty: 'A Sample Payer',
        principal: MoneyViewData(minor),
        settled: MoneyViewData(settledMinor),
        outstanding: MoneyViewData(minor - settledMinor),
        openedAt: thisMonthOn(1),
        isSettled: minor - settledMinor == 0,
      );

  Future<void> openLedger(WidgetTester tester, _Fake model) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(body: LedgerScreen(viewModel: model)),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The figure printed under the "Balance now" eyebrow, exactly as drawn.
  String printedBalance(WidgetTester tester) {
    final column = find
        .ancestor(of: find.text('Balance now'), matching: find.byType(Column))
        .first;
    final texts = find.descendant(of: column, matching: find.byType(Text));
    return tester.widget<Text>(texts.last).data!;
  }

  group('what the figure counts', () {
    testWidgets('money held for somebody else is not yours to spend', (
      tester,
    ) async {
      // One everyday account holding 100,000, every rupee of it a relative's.
      // Accounts prints "Available to spend 0" for exactly this ledger.
      await openLedger(
        tester,
        _Fake(
          transactions: [
            earn(
              'From a sample payer',
              thisMonthOn(1),
              10000000,
              debtId: 'held-1',
            ),
          ],
          spendableMinor: 10000000,
          debts: [held('held-1', 10000000)],
        ),
      );

      expect(
        printedBalance(tester),
        formatMinor(0),
        reason: 'the balance is a bank total, not a permission to spend',
      );
    });

    testWidgets('and a settled holding is yours again', (tester) async {
      // The money was handed on, so nothing is being held any more and the
      // account total is the owner's own.
      await openLedger(
        tester,
        _Fake(
          transactions: [
            earn(
              'From a sample payer',
              thisMonthOn(1),
              10000000,
              debtId: 'held-1',
            ),
          ],
          spendableMinor: 10000000,
          debts: [held('held-1', 10000000, settledMinor: 10000000)],
        ),
      );

      expect(printedBalance(tester), formatMinor(10000000));
    });
  });
}

class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Fake({
    this.transactions = const [],
    required this.spendableMinor,
    this.debts = const [],
  });

  @override
  final List<TransactionViewData> transactions;

  @override
  final List<DebtViewData> debts;

  final int spendableMinor;
  final Map<String, String> preferences = {};

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'Bank',
      balance: MoneyViewData(0),
    ),
    AccountViewData(
      id: 'cash',
      name: 'Cash',
      type: 'Cash',
      balance: MoneyViewData(0),
    ),
    AccountViewData(
      id: 'vault',
      name: 'Savings',
      type: 'Savings',
      balance: MoneyViewData(0),
      isIncluded: false,
    ),
  ];

  @override
  List<CategoryViewData> get categories => const [];

  @override
  DashboardViewData get dashboard => DashboardViewData(
    netWorth: MoneyViewData(spendableMinor),
    spendableBalance: MoneyViewData(spendableMinor),
    incomeThisMonth: const MoneyViewData(0),
    spendingThisMonth: const MoneyViewData(0),
    monthlyChangePercent: 0,
  );

  @override
  HomePeriod get homePeriod => HomePeriod.calendarMonth;

  @override
  String? viewPreference(String key) => preferences[key];

  @override
  void setViewPreference(String key, String value) => preferences[key] = value;

  @override
  List<SourceViewData> get sources => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
