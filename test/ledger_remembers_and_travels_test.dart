import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/ledger_summary.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'light_mode_fixture.dart';

/// Moving around the Ledger: between months, into a search or a filter and
/// back out, and away to another tab and back.
void main() {
  final now = DateTime.now();
  final thisMonth = DateFormat('MMMM').format(now);

  Future<_Ledger> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final model = _Ledger();
    addTearDown(model.ledger.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: model.away,
            builder: (context, away, _) => away
                ? const Text('Another tab')
                : LedgerScreen(viewModel: model),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  double offset(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      )
      .position
      .pixels;

  testWidgets('a flick goes to the month before, and back', (tester) async {
    await open(tester);

    await tester.fling(find.text('Shop 3'), const Offset(200, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('Last month shop'), findsOneWidget);

    await tester.fling(
      find.text('Last month shop'),
      const Offset(-200, 0),
      900,
    );
    await tester.pumpAndSettle();
    expect(find.text(thisMonth), findsOneWidget);

    await tester.fling(find.text('Shop 3'), const Offset(-200, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text(thisMonth), findsOneWidget, reason: 'nothing is later');
  });

  testWidgets('leaving the tab and returning keeps the place', (tester) async {
    final model = await open(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final left = offset(tester);
    expect(left, greaterThan(100));

    model.away.value = true;
    await tester.pumpAndSettle();
    model.away.value = false;
    await tester.pumpAndSettle();
    expect(offset(tester), left);
  });

  testWidgets('and keeps a filter', (tester) async {
    final model = await open(tester);
    await tester.tap(find.byTooltip('Filter the ledger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Money in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 entry'));
    await tester.pumpAndSettle();
    expect(find.text('Sample pay'), findsOneWidget);
    expect(find.text('Shop 3'), findsNothing);

    model.away.value = true;
    await tester.pumpAndSettle();
    model.away.value = false;
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Filter: Money in')), findsOneWidget);
    expect(find.text('Shop 3'), findsNothing);
  });

  testWidgets('back closes the search before it leaves', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Search the ledger'));
    await tester.pumpAndSettle();
    expect(find.text(thisMonth), findsNothing, reason: 'it takes its place');
    await tester.enterText(find.byType(TextField), 'last month');
    await tester.pumpAndSettle();
    expect(find.text('Last month shop'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(thisMonth), findsOneWidget);
  });

  testWidgets('holding the line says what that evening held', (tester) async {
    await open(tester);
    final line = find.byType(LedgerTrace);
    final finger = await tester.startGesture(tester.getCenter(line));
    await finger.moveBy(const Offset(-40, 0));
    await finger.moveBy(const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Balance, '), findsOneWidget);
    expect(find.text('Balance now'), findsNothing);

    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Balance now'), findsOneWidget);
    expect(find.text(thisMonth), findsOneWidget, reason: 'not a month swipe');
  });

  testWidgets('a row opens its entry', (tester) async {
    await open(tester);
    await tester.tap(find.text('Shop 3'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('every state fits a small phone at ${scale}x', (tester) async {
      await open(tester, textScale: scale);
      await tester.tap(find.bySemanticsLabel(RegExp('^Showing ')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filter the ledger'));
      await tester.pumpAndSettle();
      for (final choice in ['Money out', 'Daily Current', 'Groceries']) {
        final chip = find.widgetWithText(ChoiceChip, choice);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Filter: ')), findsNWidgets(3));
      await tester.tap(find.byTooltip('Search the ledger'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nothing like this');
      await tester.pumpAndSettle();
      expect(find.text('No transaction matches that.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Ledger extends LightModeFixture {
  _Ledger() : super(ledger: LocalLedger.openInMemoryForTests());

  final away = ValueNotifier(false);

  @override
  List<TransactionViewData> get transactions {
    final now = DateTime.now();
    TransactionViewData entry(
      String title,
      DateTime when, {
      int minor = -250000,
      TransactionKind kind = TransactionKind.expense,
    }) => TransactionViewData(
      id: title,
      title: title,
      subtitle: 'Daily Current',
      amount: MoneyViewData(minor),
      kind: kind,
      occurredAt: when,
      category: 'Groceries',
      accountId: 'bank',
      accountName: 'Daily Current',
    );
    return [
      entry(
        'Sample pay',
        DateTime(now.year, now.month, 1, 8),
        minor: 9000000,
        kind: TransactionKind.income,
      ),
      // Newest first, so Shop 3 is on screen without scrolling.
      for (var i = 0; i < 12; i++)
        entry('Shop $i', DateTime(now.year, now.month, 1, 20, 59 - i)),
      entry('Last month shop', DateTime(now.year, now.month, 0, 12)),
    ];
  }
}
