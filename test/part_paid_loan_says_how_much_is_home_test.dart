import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/debts/loan_share.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// A loan that is half home has worked since loans arrived, and nothing drew
/// it.
///
/// `debt_settlements` takes a row per repayment and `outstanding = principal −
/// Σ settled`, so recording five thousand against a ten thousand loan has
/// always done the right thing to the arithmetic. What the entry screen said
/// afterwards was "5,000 still out" and nothing else — no principal, no total
/// returned, no instalments — so a loan barely started and a loan nearly
/// finished read identically, and the owner had no way to tell them apart
/// without opening the loan itself.
///
/// The proportion it draws is bound by two refusals — a share too small to
/// see draws nothing rather than a sliver reading "money came back", and a
/// share under 100% never closes the gap, so "nearly settled" cannot be
/// mistaken for "settled".
///
/// Every name and figure below is invented.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final opened = DateTime(2026, 8, 4);

  DebtViewData loan({
    int principal = 1000000,
    int settled = 500000,
    int settledByHand = 0,
    DebtKind kind = DebtKind.lent,
    bool isSettled = false,
    DateTime? closedAt,
  }) => DebtViewData(
    id: 'debt-1',
    kind: kind,
    counterparty: 'Rameez Alvi',
    principal: MoneyViewData(principal),
    settled: MoneyViewData(settled),
    settledByHand: MoneyViewData(settledByHand),
    outstanding: MoneyViewData(principal - settled),
    openedAt: opened,
    isSettled: isSettled,
    closedAt: closedAt,
  );

  /// The entry that opened the loan: money leaving, for a loan that was lent.
  TransactionViewData lending({int minor = 1000000}) => TransactionViewData(
    id: 'tx-open',
    title: 'Sent to Rameez Alvi',
    subtitle: 'Daily Current',
    amount: MoneyViewData(-minor),
    kind: TransactionKind.expense,
    occurredAt: opened,
    category: 'Lent out',
    accountName: 'Daily Current',
    accountId: 'acct-current',
    debtId: 'debt-1',
    evidenceCount: 0,
  );

  /// One payment into it: money arriving, on a loan that was lent.
  TransactionViewData repayment({
    required String id,
    required int minor,
    required DateTime at,
  }) => TransactionViewData(
    id: id,
    title: 'From Rameez Alvi',
    subtitle: 'Daily Current',
    amount: MoneyViewData(minor),
    kind: TransactionKind.income,
    occurredAt: at,
    category: 'Lent out',
    accountName: 'Daily Current',
    accountId: 'acct-current',
    debtId: 'debt-1',
    evidenceCount: 0,
    balances: const [
      AccountBalanceChange(
        accountId: 'acct-current',
        accountName: 'Daily Current',
        beforeMinor: 4112000,
        afterMinor: 4612000,
      ),
    ],
  );

  Future<void> pump(
    WidgetTester tester,
    _Fake model,
    TransactionViewData transaction,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(
          viewModel: model,
          transaction: transaction,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The three figures the loan prints: what is out, what is back, and what
  /// it started as.
  (int, int, int) figures(WidgetTester tester) {
    final printed = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? text.textSpan!.toPlainText())
        .toList();
    int read(String text) => int.parse(text.replaceAll(RegExp('[^0-9]'), ''));
    final back = printed
        .singleWhere((text) => text.endsWith(' back'))
        .split(' of ');
    return (
      read(printed[printed.indexOf('still out') - 1]),
      read(back.first),
      read(back.last),
    );
  }

  final home = find.byKey(const ValueKey('loan-share-home'));
  final out = find.byKey(const ValueKey('loan-share-out'));

  group('a loan that is half home says so', () {
    testWidgets('it states the principal, what came back and what is out', (
      tester,
    ) async {
      final back = repayment(
        id: 'tx-back',
        minor: 500000,
        at: DateTime(2026, 8, 24),
      );
      final model = _Fake(debts: [loan()], transactions: [lending(), back]);
      await pump(tester, model, back);

      final (out, returned, principal) = figures(tester);
      expect(principal, 10000);
      expect(returned, 5000);
      expect(out, 5000);
      expect(
        returned + out,
        principal,
        reason:
            'the three figures are the whole point of the block; if they do '
            'not add up it is worse than not drawing them',
      );
    });

    testWidgets('and names the instalment that brought it', (tester) async {
      final back = repayment(
        id: 'tx-back',
        minor: 500000,
        at: DateTime(2026, 8, 24),
      );
      final model = _Fake(debts: [loan()], transactions: [lending(), back]);
      await pump(tester, model, back);

      expect(
        find.textContaining('this entry'),
        findsOneWidget,
        reason:
            'the history row says "this entry" rather than repeating the date '
            'and amount already at the top of the screen',
      );
      expect(find.text('5,000 of 10,000 back'), findsOneWidget);
    });

    testWidgets('and shows the half that is home in its own tone', (
      tester,
    ) async {
      final back = repayment(
        id: 'tx-back',
        minor: 500000,
        at: DateTime(2026, 8, 24),
      );
      final model = _Fake(debts: [loan()], transactions: [lending(), back]);
      await pump(tester, model, back);

      expect(tester.getSize(home).width, closeTo(tester.getSize(out).width, 1));
      final fill = tester.widget<DecoratedBox>(home).decoration;
      expect((fill as BoxDecoration).color, SpendWiseColors.keep);
    });
  });

  testWidgets('a loan repaid in two instalments reads as settled, and lists '
      'both', (tester) async {
    final closed = DateTime(2026, 9, 12);
    final first = repayment(
      id: 'tx-first',
      minor: 500000,
      at: DateTime(2026, 8, 24),
    );
    final second = repayment(id: 'tx-second', minor: 500000, at: closed);
    final model = _Fake(
      debts: [loan(settled: 1000000, isSettled: true, closedAt: closed)],
      transactions: [lending(), first, second],
    );
    await pump(tester, model, second);

    expect(find.text('Settled 12 Sep'), findsOneWidget);
    expect(
      find.text('10,000 of 10,000 back'),
      findsOneWidget,
      reason: 'a finished loan is history, and one line carries the outcome',
    );
    expect(find.text('2 payments'), findsOneWidget);
    expect(
      find.text('still out'),
      findsNothing,
      reason:
          'three figures where one is 0 and another equals the principal is '
          'arithmetic nobody needs performed',
    );

    // The two payments are one tap away, if the owner ever has to prove it.
    await tester.tap(find.text('How it came back'));
    await tester.pumpAndSettle();
    expect(find.textContaining('24 Aug'), findsOneWidget);
    expect(find.textContaining('12 Sep, this entry'), findsOneWidget);
    expect(find.text('5,000'), findsNWidgets(2));
  });

  group('the proportion rule refuses two lies', () {
    test('a share too small to see draws nothing', () {
      // A sliver on a loan where nothing has come back reads as "something
      // arrived", which is worse than an empty bar.
      expect(LoanShare.drawn(settled: 0, principal: 100000), 0);
      expect(LoanShare.drawn(settled: 100, principal: 100000), 0);
      expect(
        LoanShare.drawn(settled: 1000, principal: 100000),
        greaterThan(0),
        reason: 'one per cent can be seen, and it did happen',
      );
    });

    test('and a share under 100% never closes the gap', () {
      expect(
        LoanShare.drawn(settled: 99900, principal: 100000),
        lessThan(1),
        reason: '"nearly settled" must never be drawn as "settled"',
      );
      expect(LoanShare.drawn(settled: 100000, principal: 100000), 1);
      expect(
        LoanShare.drawn(settled: 140000, principal: 100000),
        1,
        reason: 'nothing is ever drawn past full, whatever the figures say',
      );
    });

    testWidgets('a loan with nothing back draws an empty bar', (tester) async {
      final model = _Fake(debts: [loan(settled: 0)], transactions: [lending()]);
      await pump(tester, model, lending());

      expect(find.text('Nothing back yet, of 10,000'), findsOneWidget);
      expect(home, findsNothing, reason: 'nothing came back');
      expect(out, findsOneWidget);
    });

    testWidgets('and one nearly home stops short of the end', (tester) async {
      final back = repayment(
        id: 'tx-back',
        minor: 100000,
        at: DateTime(2026, 8, 24),
      );
      final model = _Fake(
        debts: [loan(principal: 100000000, settled: 99900000)],
        transactions: [lending(), back],
      );
      await pump(tester, model, back);

      expect(home, findsOneWidget);
      expect(
        tester.getSize(out).width,
        greaterThan(0),
        reason: 'a thousandth still out is still out',
      );
    });
  });
}

/// Only what this screen reads. `noSuchMethod` covers the rest so growing the
/// view model does not break this file.
class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Fake({required this.debts, required this.transactions});

  @override
  final List<DebtViewData> debts;

  @override
  final List<TransactionViewData> transactions;

  @override
  List<CategoryViewData> get categories => const [];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'acct-current',
      name: 'Daily Current',
      type: 'bank',
      balance: MoneyViewData(4612000),
    ),
  ];

  @override
  bool get busy => false;

  @override
  String? get errorMessage => null;

  @override
  List<SourceViewData> get sources => const [];

  @override
  String? viewPreference(String key) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
