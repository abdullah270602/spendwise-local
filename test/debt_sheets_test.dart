import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/debts/debt_sheets.dart' as debt_sheets;
import 'package:spendwise/features/shell/spendwise_view_model.dart';

/// "Not a loan" used to go straight to `uiRemoveDebt` on a single tap: no
/// question first, even though it throws away the counterparty, the note and
/// every repayment recorded against the debt, and moves a figure on Home
/// with nothing to undo it. This holds it to asking before it does that.
void main() {
  DebtViewData debt({DebtKind kind = DebtKind.lent, bool isSettled = false}) =>
      DebtViewData(
        id: 'debt-1',
        kind: kind,
        counterparty: 'Bilal',
        principal: const MoneyViewData(500000),
        settled: const MoneyViewData(0),
        outstanding: const MoneyViewData(500000),
        openedAt: DateTime.utc(2026, 8, 1),
        isSettled: isSettled,
      );

  Widget host(_FakeViewModel model, DebtViewData initial) => MaterialApp(
    theme: SpendWiseTheme.dark,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () =>
                debt_sheets.openDebt(context, viewModel: model, debt: initial),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );

  // A modal sheet sized to its content can run taller than the 800x600 test
  // default holds, cutting "Not a loan" off below the fake window rather
  // than leaving it reachable by scrolling within the sheet -- a real phone
  // is short too, so every test here runs at that size rather than one the
  // sheet is never actually shown at.
  void phoneSized(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('tapping Not a loan asks before it forgets anything', (
    tester,
  ) async {
    phoneSized(tester);
    final model = _FakeViewModel(debts: [debt()]);
    await tester.pumpWidget(host(model, debt()));
    await openSheet(tester);

    await tester.ensureVisible(find.text('Not a loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a loan'));
    await tester.pumpAndSettle();

    expect(model.removed, isEmpty, reason: 'a question is not yet a decision');
    expect(find.text('This was never a loan?'), findsOneWidget);
  });

  testWidgets('cancelling the question leaves the debt exactly as it was', (
    tester,
  ) async {
    phoneSized(tester);
    final model = _FakeViewModel(debts: [debt()]);
    await tester.pumpWidget(host(model, debt()));
    await openSheet(tester);

    await tester.ensureVisible(find.text('Not a loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(model.removed, isEmpty);
    // The sheet is still open on the same debt, not dismissed by the way
    // out of the question.
    expect(find.text('Bilal'), findsOneWidget);
  });

  testWidgets('confirming forgets the debt', (tester) async {
    phoneSized(tester);
    final model = _FakeViewModel(debts: [debt()]);
    await tester.pumpWidget(host(model, debt()));
    await openSheet(tester);

    await tester.ensureVisible(find.text('Not a loan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not a loan'));
    await tester.pumpAndSettle();
    // Two widgets now read "Not a loan": the button that asked the question
    // and the dialog's own destructive confirm action.
    await tester.tap(find.text('Not a loan').last);
    await tester.pumpAndSettle();

    expect(model.removed, contains('debt-1'));
  });

  group('the heading says which direction it is denying', () {
    // The heading was fixed at "This was not spending" while the line under
    // it already varied by kind. Marking money that *arrived* as borrowed
    // therefore read "This was not spending" directly above "It stops
    // counting as income" -- a heading about the wrong direction, on the one
    // screen whose whole job is to say which way the money went.
    TransactionViewData incoming() => TransactionViewData(
      id: 'tx-1',
      title: 'From Hamza',
      subtitle: 'NayaPay',
      amount: const MoneyViewData(1680000),
      kind: TransactionKind.income,
      occurredAt: DateTime.utc(2026, 9, 2, 12),
      category: 'Income',
      accountName: 'NayaPay',
    );

    Future<void> openMarkSheet(
      WidgetTester tester,
      DebtKind? kind,
      _FakeViewModel model,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => debt_sheets.markAsLoan(
                    context,
                    viewModel: model,
                    transaction: incoming(),
                    kind: kind,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await openSheet(tester);
    }

    testWidgets('money that came in and goes back is not income', (
      tester,
    ) async {
      phoneSized(tester);
      await openMarkSheet(tester, DebtKind.borrowed, _FakeViewModel(debts: []));

      expect(find.text('This was not income'), findsOneWidget);
      expect(find.text('This was not spending'), findsNothing);
      expect(
        find.textContaining('It stops counting as income'),
        findsOneWidget,
      );
    });

    testWidgets('money that was never yours says exactly that', (tester) async {
      phoneSized(tester);
      await openMarkSheet(tester, DebtKind.holding, _FakeViewModel(debts: []));

      expect(find.text('This was never yours'), findsOneWidget);
    });

    testWidgets('and money that went out is still not spending', (
      tester,
    ) async {
      phoneSized(tester);
      await openMarkSheet(tester, DebtKind.lent, _FakeViewModel(debts: []));

      expect(find.text('This was not spending'), findsOneWidget);
    });

    testWidgets('with no answer yet, whose money is asked before who', (
      tester,
    ) async {
      // The kinds used to sit on the same sheet as the name, three of them,
      // so money that arrived could be marked as money lent out. Whose money
      // it was is a question of its own now, with the two answers the
      // direction allows.
      phoneSized(tester);
      await openMarkSheet(tester, null, _FakeViewModel(debts: []));

      expect(find.text('Whose money was it?'), findsOneWidget);
      expect(find.text('I lent it out'), findsNothing);
      await tester.tap(find.text('I borrowed it'));
      await tester.pumpAndSettle();

      expect(find.text('This was not income'), findsOneWidget);
    });
  });

  testWidgets('and at twice the text, with the sheets it opens', (
    tester,
  ) async {
    phoneSized(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(host(_FakeViewModel(debts: [debt()]), debt()));
    await openSheet(tester);
    expect(tester.takeException(), isNull);

    for (final door in [
      'Record cash coming back',
      'Write it off',
      'Lent out',
    ]) {
      await tester.ensureVisible(find.text(door));
      await tester.pumpAndSettle();
      await tester.tap(find.text(door));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: door);
      Navigator.pop(tester.element(find.byType(SingleChildScrollView).last));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the sheet lays out at 360px', (tester) async {
    phoneSized(tester);

    final model = _FakeViewModel(debts: [debt(kind: DebtKind.holding)]);
    await tester.pumpWidget(host(model, debt(kind: DebtKind.holding)));
    await openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Not a loan'), findsOneWidget);
  });
}

/// Only the members the debt sheets actually read are implemented;
/// `noSuchMethod` covers the rest so growing the view model does not break
/// this test.
class _FakeViewModel extends ChangeNotifier
    implements SpendWiseAdvancedViewModel {
  @override
  String? viewPreference(String key) => key == 'home_currency' ? 'PKR' : null;

  // ignore: prefer_initializing_formals
  _FakeViewModel({required List<DebtViewData> debts}) : _debts = debts;

  final List<DebtViewData> _debts;
  final Set<String> removed = {};

  @override
  List<DebtViewData> get debts => _debts;

  @override
  Future<void> removeDebt(String id) async {
    removed.add(id);
    _debts.removeWhere((item) => item.id == id);
    notifyListeners();
  }

  @override
  Future<void> closeDebt(String id) async {
    notifyListeners();
  }

  @override
  Future<void> changeDebtKind({
    required String debtId,
    required DebtKind kind,
  }) async {
    notifyListeners();
  }

  @override
  Future<void> settleDebt({
    required String debtId,
    required MoneyViewData amount,
    String? transactionId,
    bool replacingByHand = false,
  }) async {
    notifyListeners();
  }

  @override
  bool get busy => false;

  @override
  String? get errorMessage => null;

  /// The loan section reads the entry back from here rather than trusting
  /// the snapshot it was handed, so that recording a repayment updates the
  /// screen. Empty is enough: it falls back to the entry under test.
  @override
  List<TransactionViewData> get transactions => const [];

  @override
  List<SourceViewData> get sources => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
