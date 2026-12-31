import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/widgets/choosing.dart';
import 'package:spendwise/widgets/glaze_kit.dart';

/// The parts any list uses to have several of its rows marked.
void main() {
  late Choosing choosing;
  late List<String> opened;
  setUp(() {
    choosing = Choosing();
    opened = [];
  });

  Future<void> open(WidgetTester tester, {double text = 1}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    Widget row(String id, {String? why, bool arrives = false}) => Choosable(
      choosing: choosing,
      id: id,
      why: why,
      kind: arrives ? TransactionKind.income : TransactionKind.expense,
      child: Pressable(
        onTap: () => opened.add(id),
        child: SizedBox(height: 60, width: double.infinity, child: Text(id)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          extendBody: true,
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                row('one'),
                row('two'),
                row('pay', arrives: true),
                row('loan', why: 'It is a loan.'),
              ],
            ),
          ),
          bottomNavigationBar: ListenableBuilder(
            listenable: choosing,
            builder: (_, _) => FloatingFoot(
              child: ChoosingBar(
                on: choosing.on,
                count: choosing.ids.length,
                all: choosing.hasAll,
                onAll: choosing.toggleAll,
                onFile: () {},
                onLeave: choosing.stop,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String words) async {
    await tester.tap(find.text(words), warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  test('all marks what is shown and goes the same way, then lets go', () {
    const out = TransactionKind.expense, into = TransactionKind.income;
    final it = Choosing()
      ..offered = {'a': out, 'b': out, 'pay': into, 'wage': into};
    it.toggleAll();
    expect(it.on, isFalse, reason: 'nothing is being chosen');
    it
      ..start()
      ..toggleAll();
    expect(it.ids, ['a', 'b']);
    expect(it.hasAll, isTrue);
    it.toggleAll();
    expect(it.ids, isEmpty);
    expect(it.on, isTrue);
    it
      ..toggle('pay', into)
      ..toggleAll();
    expect(it.ids, [
      'pay',
      'wage',
    ], reason: 'it is money in that is being chosen');
    it.offered = const {};
    expect(it.hasAll, isFalse);
  });

  testWidgets('a touch opens, and marks once choosing has begun', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'one');
    expect(opened, ['one']);
    expect(find.text('File under'), findsNothing);

    choosing.start('one');
    await tester.pumpAndSettle();
    expect(find.text('1 chosen'), findsOneWidget);
    await tap(tester, 'two');
    expect(find.text('2 chosen'), findsOneWidget);
    await tap(tester, 'one');
    await tap(tester, 'two');
    expect(find.text('None chosen'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(opened, ['one']);

    await tester.tap(find.byTooltip('Stop choosing'));
    await tester.pumpAndSettle();
    expect(find.text('File under'), findsNothing);
    await tap(tester, 'two');
    expect(opened, ['one', 'two']);
  });

  testWidgets('what cannot be marked says why', (tester) async {
    await open(tester);
    choosing.start('one');
    await tester.pumpAndSettle();
    await tap(tester, 'loan');
    expect(find.text('It is a loan.'), findsOneWidget);
    await tap(tester, 'pay');
    expect(find.textContaining('This came in'), findsOneWidget);
    expect(choosing.ids, ['one']);

    // With nothing marked, either way of money can begin.
    choosing.toggle('one', TransactionKind.expense);
    await tester.pumpAndSettle();
    await tap(tester, 'pay');
    expect(choosing.ids, ['pay']);
  });

  testWidgets('it is heard as a box to tick', (tester) async {
    final heard = tester.ensureSemantics();
    await open(tester);
    choosing.start('one');
    await tester.pumpAndSettle();
    SemanticsData of(String words) =>
        tester.getSemantics(find.text(words)).getSemanticsData();
    expect(of('one').flagsCollection.isChecked, CheckedState.isTrue);
    expect(of('two').flagsCollection.isChecked, CheckedState.isFalse);
    expect(of('two').hasAction(SemanticsAction.tap), isTrue);
    expect(of('loan').flagsCollection.isChecked, CheckedState.none);
    expect(of('loan').hint, 'It is a loan.');
    tester.semantics.tap(find.semantics.byLabel('two'));
    await tester.pumpAndSettle();
    expect(choosing.ids, ['one', 'two']);
    expect(opened, isEmpty);
    heard.dispose();
  });

  testWidgets('the bar holds at twice the text size', (tester) async {
    await open(tester, text: 2);
    choosing.start('one');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('1 chosen'), findsOneWidget);
  });
}
