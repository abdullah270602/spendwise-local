import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/insights/category_entries_screen.dart';
import 'package:spendwise/features/insights/category_ranking.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/transactions/filing_wheel.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

/// The page a category opens on Insights: gathered by who was paid, and what
/// is filed from it is what it shows.
void main() {
  late LocalLedger ledger;
  SpendWiseController? reader;
  // Reads the ledger once, so after everything a test puts in it.
  SpendWiseController app() => reader ??= SpendWiseController.forTests(ledger);
  late String account;
  final now = DateTime.now();
  final before = DateTime(now.year, now.month - 2, 9, 12);

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    account = ledger.addAccount(
      name: 'Everyday',
      type: domain.AccountType.bank,
      openingBalanceMinor: 100000000,
    );
    reader = null;
    addTearDown(() => reader?.dispose());
  });

  String pay(
    String who,
    int rupees, {
    DateTime? at,
    String currency = 'PKR',
    String? from,
  }) => ledger.addManualTransaction(
    kind: domain.TransactionKind.expense,
    amountMinor: rupees * 100,
    currency: currency,
    occurredAt: at ?? DateTime(now.year, now.month, now.day),
    accountId: from ?? account,
    description: who,
    categoryId: 'other',
  );

  Future<void> open(
    WidgetTester tester, {
    String currency = 'PKR',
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
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => CategoryEntriesScreen(
                  viewModel: app(),
                  currency: currency,
                  category: 'Other',
                  resolution: AnalyticsResolution.thisMonth,
                  tone: Colors.teal,
                ),
              ),
            ),
            child: const Text('Insights'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
  }

  int figure(WidgetTester tester) =>
      tester.widget<SpentFigure>(find.byType(SpentFigure)).minor;

  /// What the ledger says of Other, by the rule Insights itself adds up by.
  int insights({String currency = 'PKR', bool ever = false}) => ever
      ? SpendingAnalytics.everSpentOn(
          'Other',
          app().transactions,
          currency,
        ).fold(0, (sum, it) => sum + it.amount.minorUnits.abs())
      : SpendingAnalytics.calculate(
          transactions: app().transactions,
          resolution: AnalyticsResolution.thisMonth,
          currency: currency,
          category: 'Other',
        ).totalSpendingMinor;

  Map<String, String> filed() => {
    for (final it in app().transactions) it.id: it.category,
  };

  Future<void> tap(WidgetTester tester, String text) async {
    // While choosing, the row answers for the words in it.
    await tester.tap(find.text(text).last, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Future<void> fileUnder(WidgetTester tester, String category) async {
    final row = find.text(category);
    if (row.evaluate().isEmpty) {
      await tester.enterText(find.byType(TextField).last, category);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(category).last);
    await tester.pumpAndSettle();
  }

  test('one name however it was printed, and never two people as one', () {
    String of(String title) => payeeOf(
      TransactionViewData(
        id: '',
        title: title,
        subtitle: '',
        amount: const MoneyViewData(1),
        kind: TransactionKind.expense,
        occurredAt: now,
        category: 'Other',
      ),
    );
    expect(of('VALLEY TAILORS (NBK AC'), of('Valley Tailors'));
    expect(of('Valley-Tailors* SOME BANK'), of('Valley Tailors'));
    expect(of('AMZN Mktp'), of('Amazon'));
    expect(of('Sara'), isNot(of('Sara Example')));
    // No letter of these survives being made plain.
    expect(of('محل'), isNot(of('مطعم')));
  });

  testWidgets('a name is one line with its sum, and opens to its payments', (
    tester,
  ) async {
    pay('Corner Laundry', 400);
    pay('CORNER LAUNDRY (NBK AC', 500);
    pay('Omar Sample', 700);
    await open(tester);

    expect(find.text('2 payments'), findsOneWidget);
    expect(find.text('−900'), findsOneWidget);
    expect(find.text('−400'), findsNothing);
    expect(
      tester.getTopLeft(find.text('−900')).dy,
      lessThan(tester.getTopLeft(find.text('−700')).dy),
      reason: 'the most first',
    );
    expect(figure(tester), 160000);
    expect(figure(tester), insights());

    await tap(tester, '2 payments');
    expect(find.text('−400'), findsOneWidget);
    expect(find.text('−500'), findsOneWidget);
    await tap(tester, '2 payments');
    expect(find.text('−400'), findsNothing);
  });

  testWidgets('a whole name is filed, leaves, and Undo puts it back', (
    tester,
  ) async {
    final ids = [pay('Corner Laundry', 400), pay('Corner Laundry', 500)];
    pay('Sara Example', 9000);
    final omar = pay('Omar Sample', 700);
    final loan = pay('Dana Placeholder', 50);
    ledger.openDebt(
      transactionId: loan,
      kind: DebtKind.lent,
      counterparty: 'Dana Placeholder',
    );
    await open(tester);
    expect(find.text('Dana Placeholder'), findsNothing);
    final was = filed();
    final stood = tester.getTopLeft(find.text('Corner Laundry'));

    await tap(tester, 'Choose');
    expect(find.text('None chosen'), findsOneWidget);
    await tap(tester, 'Corner Laundry');
    expect(find.text('2 chosen'), findsOneWidget);
    await tap(tester, 'File under');
    await fileUnder(tester, 'Shopping');

    expect({for (final id in ids) filed()[id]}, {'Shopping'});
    expect(filed()[omar], 'Other');
    expect(find.text('Corner Laundry'), findsNothing);
    expect(find.text('File under'), findsNothing, reason: 'done choosing');
    expect(figure(tester), 970000);
    expect(figure(tester), insights());

    await tap(tester, 'Undo');
    expect(filed(), was);
    expect(tester.getTopLeft(find.text('Corner Laundry')), stood);
    expect(figure(tester), insights());
  });

  testWidgets('a name held and slid takes all its payments along', (
    tester,
  ) async {
    final ids = [pay('Corner Laundry', 400), pay('Corner Laundry', 500)];
    final omar = pay('Omar Sample', 700);
    await open(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Corner Laundry')),
    );
    await tester.pump(HoldToFile.wait + const Duration(milliseconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Corner Laundry · 2 entries'), findsOneWidget);
    await finger.moveTo(tester.getCenter(find.text('Shopping')));
    await finger.up();
    await tester.pumpAndSettle();
    expect({for (final id in ids) filed()[id]}, {'Shopping'});
    expect(filed()[omar], 'Other');
    await tap(tester, 'Undo');
    expect({for (final id in ids) filed()[id]}, {'Other'});
  });

  testWidgets('All marks every payment on the page, and None lets go', (
    tester,
  ) async {
    pay('Corner Laundry', 400);
    pay('Corner Laundry', 500);
    pay('Omar Sample', 700);
    await open(tester);
    await tap(tester, 'Choose');
    await tap(tester, 'All');
    expect(find.text('3 chosen'), findsOneWidget);
    await tap(tester, 'None');
    expect(find.text('None chosen'), findsOneWidget);
    await tap(tester, 'All');
    await tap(tester, 'File under');
    await fileUnder(tester, 'Shopping');
    expect(filed().values.toSet(), {'Shopping'});
  });

  testWidgets('holding a name asks about all of it, or begins choosing', (
    tester,
  ) async {
    final ids = [
      pay('Corner Laundry', 400),
      pay('CORNER LAUNDRY (NBK AC', 500),
    ];
    pay('Omar Sample', 700);
    await open(tester);
    await tester.longPress(find.text('2 payments'));
    await tester.pumpAndSettle();
    expect(find.text('2 entries'), findsOneWidget);
    await tap(tester, 'Choose more');
    expect(find.text('2 chosen'), findsOneWidget);
    await tap(tester, 'Omar Sample');
    expect(find.text('3 chosen'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop choosing'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('2 payments'));
    await tester.pumpAndSettle();
    await fileUnder(tester, 'Shopping');
    expect({for (final id in ids) filed()[id]}, {'Shopping'});
    expect(figure(tester), 70000);
    expect(figure(tester), insights());
  });

  for (final calm in [true, false]) {
    testWidgets('what is filed closes up${calm ? '' : ', at once if asked'}', (
      tester,
    ) async {
      final gone = pay('Sara Example', 9000);
      pay('Omar Sample', 700);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: !calm);
      await open(tester);
      double top() => tester.getTopLeft(find.text('Omar Sample')).dy;
      final from = top();
      await app().fileEntries([gone], 'Shopping');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final midway = top();
      await tester.pumpAndSettle();
      expect(top(), lessThan(from));
      expect(midway, calm ? inExclusiveRange(top(), from) : top());
    });
  }

  testWidgets('one payment of a name can be left out', (tester) async {
    final keep = pay('Corner Laundry', 400), go = pay('Corner Laundry', 500);
    await open(tester);
    await tap(tester, 'Choose');
    await tap(tester, 'Corner Laundry');
    await tester.tap(find.byTooltip('Open the payments to Corner Laundry'));
    await tester.pumpAndSettle();
    await tap(tester, '−400');
    expect(find.text('1 of 2 chosen'), findsOneWidget);
    await tap(tester, 'File under');
    await fileUnder(tester, 'Shopping');
    expect(filed()[keep], 'Other');
    expect(filed()[go], 'Shopping');
    expect(find.text('1 payment'), findsOneWidget);
    expect(figure(tester), 40000);
  });

  testWidgets('what the period hides is not filed until it is shown', (
    tester,
  ) async {
    final today = pay('Corner Laundry', 400);
    final old = pay('Corner Laundry', 500, at: before);
    await open(tester);
    expect(find.text('Spent, this month'), findsOneWidget);

    // Marked while all of it shows, and hidden again.
    await tap(tester, 'Show all 2 entries');
    expect(find.text('Spent, all time'), findsOneWidget);
    expect(figure(tester), insights(ever: true));
    await tap(tester, 'Choose');
    await tap(tester, 'Corner Laundry');
    expect(find.text('2 chosen'), findsOneWidget);
    await tap(tester, 'Show only this month');
    expect(find.text('1 chosen'), findsOneWidget);
    await tap(tester, 'File under');
    await fileUnder(tester, 'Shopping');
    expect(filed()[today], 'Shopping');
    expect(filed()[old], 'Other');

    expect(find.text('Nothing is left in Other from this month.'), findsOne);
    await tap(tester, 'Show the 1 entry');
    await tester.longPress(find.text('Corner Laundry'));
    await tester.pumpAndSettle();
    await fileUnder(tester, 'Shopping');
    expect(filed()[old], 'Shopping');
    expect(find.text('Nothing is left in Other.'), findsOneWidget);
    expect(figure(tester), 0);
    await tap(tester, 'Back to Insights');
    expect(find.byType(CategoryEntriesScreen), findsNothing);
  });

  testWidgets('each currency is its own sum, and says what it leaves out', (
    tester,
  ) async {
    final dollars = ledger.addAccount(
      name: 'Pocket',
      type: domain.AccountType.wallet,
      currency: 'USD',
      openingBalanceMinor: 100000,
    );
    ledger.setViewPreference('home_currency', 'PKR');
    pay('Corner Laundry', 400);
    pay('Corner Laundry', 7, currency: 'USD', from: dollars);
    await open(tester);
    expect(figure(tester), 40000);
    expect(
      find.text('One more is in another currency, or waits for its cost.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await open(tester, currency: 'USD');
    expect(figure(tester), 700);
    expect(figure(tester), insights(currency: 'USD'));
  });

  testWidgets('back leaves choosing before it leaves the page', (tester) async {
    pay('Corner Laundry', 400);
    await open(tester);
    await tap(tester, 'Choose');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Choose'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CategoryEntriesScreen), findsNothing);
  });

  testWidgets('it fits at twice the text size, and says what opens', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    pay('A Rather Long Name For A Laundry', 12345);
    pay('A Rather Long Name For A Laundry', 500);
    pay('Omar Sample', 700, at: before);
    await open(tester, textScale: 2);
    await tap(tester, '2 payments');
    expect(
      tester.getSemantics(find.text('2 payments')),
      isSemantics(isButton: true, hasExpandedState: true, isExpanded: true),
    );
    await tap(tester, 'Choose');
    await tap(tester, '2 payments');
    expect(
      tester.getSemantics(find.text('2 payments')),
      isSemantics(hasCheckedState: true, isChecked: true),
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
