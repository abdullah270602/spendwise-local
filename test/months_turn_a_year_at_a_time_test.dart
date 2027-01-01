import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/widgets/month_grid.dart';

void main() {
  testWidgets('one year is shown, and turns by arrow or swipe, never past '
      'what there is', (tester) async {
    final now = DateTime.now();
    final picked = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: MonthGrid(
            current: null,
            first: DateTime(now.year - 2, 11, 9),
            onPick: picked.add,
          ),
        ),
      ),
    );
    void on(int year) {
      expect(find.text('$year'), findsOneWidget);
      expect(find.text('Jan'), findsOneWidget, reason: 'one year, not all');
    }

    on(now.year);
    await tester.tap(find.byTooltip('Year before'));
    await tester.pumpAndSettle();
    on(now.year - 1);
    for (var i = 0; i < 2; i++) {
      await tester.fling(find.text('Jun'), const Offset(200, 0), 900);
      await tester.pumpAndSettle();
      on(now.year - 2);
    }
    await tester.tap(find.text('Oct'), warnIfMissed: false);
    expect(picked, isEmpty, reason: 'nothing was recorded by then');
    await tester.tap(find.text('Nov'));
    expect(picked, [DateTime(now.year - 2, 11)]);
  });
}
