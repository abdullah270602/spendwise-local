import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_form.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/main.dart';

import 'light_mode_fixture.dart';

/// Home's form: one disc a day, as wide as what was still yours that evening.
void main() {
  tearDown(() => homeReturnRevision.value = 0);

  String painted(WidgetTester tester) =>
      '${tester.widget<CustomPaint>(find.descendant(of: find.byType(MonthForm), matching: find.byType(CustomPaint))).painter}';
  double read(WidgetTester tester, String field) => double.parse(
    RegExp('$field: ([0-9.]+)').firstMatch(painted(tester))!.group(1)!,
  );

  Future<void> pumpShell(WidgetTester tester, SpendWiseViewModel model) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: model),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a tap holds a day, and tapping it again lets go', (
    tester,
  ) async {
    await pumpShell(tester, _FakeViewModel());
    final form =
        tester.getTopLeft(find.byType(MonthForm)) + const Offset(60, 90);
    await tester.tapAt(form);
    await tester.pumpAndSettle();
    expect(read(tester, 'part'), 1);
    await tester.tapAt(form);
    await tester.pumpAndSettle();
    expect(read(tester, 'part'), 0);
  });

  group('the trail', () {
    test('ends on exactly the figure Home prints', () {
      final model = _FakeViewModel();
      final figures = homeFigures(model);
      final trail = monthTrail(model, figures);
      expect(trail.last.kept, figures.kept);
      expect(trail.last.saved, figures.saved);
      expect(trail.fold<int>(0, (t, d) => t + d.received), figures.received);
      expect(trail.fold<int>(0, (t, d) => t + d.spent), figures.spent);
    });

    test('has one evening per day, across a clock change or not', () {
      final model = _FakeViewModel();
      for (final month in [3, 10, 11]) {
        final trail = monthTrail(
          model,
          HomeFigures(
            received: 0,
            spent: 0,
            kept: 0,
            saved: 0,
            held: 0,
            from: DateTime(2026, month),
            to: DateTime(2026, month + 1),
          ),
        );
        expect(trail, hasLength(DateTime(2026, month + 1, 0).day));
      }
    });

    test('knows how much of the period is still to come', () {
      HomeFigures upTo(DateTime from, DateTime to) => HomeFigures(
        received: 0,
        spent: 0,
        kept: 0,
        saved: 0,
        held: 0,
        from: from,
        to: to,
      );
      expect(
        daysInPeriod(
          HomePeriod.calendarMonth,
          upTo(DateTime(2026, 9), DateTime(2026, 9, 4)),
        ),
        30,
      );
      expect(
        daysInPeriod(
          HomePeriod.lastSevenDays,
          upTo(DateTime(2026, 9, 3), DateTime(2026, 9, 10)),
        ),
        7,
      );
      expect(
        daysInPeriod(
          const HomePeriod(kind: HomePeriodKind.dayRange, startDay: 25),
          upTo(DateTime(2026, 9, 25), DateTime(2026, 9, 28)),
        ),
        30,
        reason: 'a payday cycle runs to the next payday',
      );
    });
  });

  testWidgets('unfolds again on the way back to Home', (tester) async {
    await pumpShell(tester, _FakeViewModel());
    expect(read(tester, 'unfold'), 1);
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 120));
    expect(read(tester, 'unfold'), lessThan(1));
    await tester.pumpAndSettle();
    expect(read(tester, 'unfold'), 1);
  });

  testWidgets('a day held under the finger speaks for the whole screen', (
    tester,
  ) async {
    // Rolling, so there is a yesterday whatever day the test runs on.
    await pumpShell(
      tester,
      _FakeViewModel(homePeriod: HomePeriod.lastSevenDays),
    );
    expect(find.text('Still yours'), findsOneWidget);
    expect(find.text('2,500'), findsOneWidget);

    final form = tester.getRect(find.byType(MonthForm));
    final finger = await tester.startGesture(
      Offset(form.right - 40, form.center.dy),
    );
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveTo(Offset(form.left + 10, form.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('Still yours, '), findsOneWidget);
    expect(find.text('2,500'), findsNothing, reason: 'nothing had come in yet');

    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Still yours'), findsOneWidget);
    expect(find.text('2,500'), findsOneWidget);
    expect(read(tester, 'part'), 0);
  });

  testWidgets('and steps by day for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpShell(
      tester,
      _FakeViewModel(homePeriod: HomePeriod.lastSevenDays),
    );
    tester.semantics.decrease(
      find.semantics.byValue(RegExp('2,500 still yours')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Still yours, '), findsOneWidget);
    handle.dispose();
  });

  testWidgets('is still, at once, when the phone asks for less motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: MonthForm(
              height: 200,
              days: 30,
              trail: [
                DayClose(
                  day: DateTime(2026, 9),
                  kept: 1,
                  saved: 0,
                  received: 1,
                  spent: 0,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(read(tester, 'unfold'), 1);
  });
}

/// 4,000 in and 1,500 out, both today.
class _FakeViewModel extends LightModeFixture {
  _FakeViewModel({this.homePeriod = HomePeriod.calendarMonth});

  @override
  final HomePeriod homePeriod;

  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'in',
      title: 'Salary',
      subtitle: '',
      amount: const MoneyViewData(400000),
      kind: TransactionKind.income,
      occurredAt: DateTime.now(),
      category: 'Salary',
      accountId: 'bank',
    ),
    TransactionViewData(
      id: 'out',
      title: 'Groceries',
      subtitle: '',
      amount: const MoneyViewData(-150000),
      kind: TransactionKind.expense,
      occurredAt: DateTime.now(),
      category: 'Groceries',
      accountId: 'bank',
    ),
  ];
}
