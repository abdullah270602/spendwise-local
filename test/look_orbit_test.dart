import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/looks/month_view.dart';
import 'package:spendwise/features/looks/orbit/accounts_orbit.dart';
import 'package:spendwise/features/looks/orbit/home_orbit.dart';
import 'package:spendwise/features/looks/orbit/ring_painter.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'light_mode_fixture.dart';

void main() {
  tearDown(
    () => SpendWiseColors.apply(SpendWisePalette.sage, on: Ground.graphite),
  );

  void phone(WidgetTester tester, {double text = 1}) {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  ThemeData theme(Ground on) =>
      on.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark;

  group('the ring', () {
    /// Every day reported, null for let go.
    late List<int?> told;

    Future<void> pump(
      WidgetTester tester,
      List<int> kept, {
      int days = 30,
      int received = 100000,
      Ground on = Ground.graphite,
      bool reduced = false,
    }) async {
      told = [];
      final trail = [
        for (final (i, k) in kept.indexed)
          DayClose(
            day: DateTime(2026, 9, 1 + i),
            kept: k,
            saved: 0,
            received: i == 0 ? received : 0,
            spent: 0,
          ),
      ];
      int? day;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(on),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                children: [
                  HomeOrbit(
                    view: MonthView(
                      viewModel: LightModeFixture(),
                      figures: HomeFigures(
                        received: received,
                        spent: received - kept.last,
                        kept: kept.last,
                        saved: 0,
                        held: 0,
                        from: trail.first.day,
                        to: trail.last.day.add(const Duration(days: 1)),
                      ),
                      trail: trail,
                      days: days,
                      style: HomeSavingsStyle.off,
                      height: 210,
                      day: day,
                      onDay: (next) {
                        told.add(next);
                        setState(() => day = next);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    double front(WidgetTester tester) => double.parse(
      RegExp(r'front: (-?[0-9.]+)')
          .firstMatch(
            '${tester.widgetList<CustomPaint>(find.descendant(of: find.byType(MonthRing), matching: find.byType(CustomPaint))).first.painter}',
          )!
          .group(1)!,
    );

    final month = [for (var i = 0; i < 20; i++) 100000 - i * 3000];

    testWidgets('fits a small phone at twice the text, on both grounds', (
      tester,
    ) async {
      phone(tester, text: 2);
      for (final on in Ground.all) {
        for (final (kept, days, received) in [
          (month, 30, 100000),
          ([5000], 1, 100000),
          ([90000, 20000, -40000], 7, 100000),
          ([-3000, -8000], 31, 0),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await pump(tester, kept, days: days, received: received, on: on);
          await tester.pumpAndSettle();
          expect(front(tester), kept.length - 1);
        }
      }
    });

    testWidgets('follows the finger, then goes home to today', (tester) async {
      phone(tester);
      await pump(tester, month);
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(MonthRing)) - const Offset(100, 0),
      );
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(18, 0));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pump(const Duration(milliseconds: 400));
      final held = told.last!;
      expect(held, inInclusiveRange(12, 17));
      expect(front(tester), closeTo(held, .55));
      expect(find.textContaining('Still yours, '), findsOneWidget);
      // One report for each day crossed, none skipped.
      expect(told, [for (var i = 19; i >= held; i--) i]);

      await finger.up();
      await tester.pumpAndSettle();
      expect(told.last, isNull);
      expect(front(tester), 19);
    });

    testWidgets('flicked, it stops exactly on a day, then goes home', (
      tester,
    ) async {
      phone(tester);
      var clicks = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') clicks++;
          return null;
        },
      );
      await pump(tester, month);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(MonthRing), const Offset(80, 0), 1200);
      await tester.pumpAndSettle();
      final day = told.last!;
      expect(day, inInclusiveRange(4, 14));
      expect(front(tester), day);
      expect(clicks, inInclusiveRange(1, 19 - day));

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(told.last, isNull);
      expect(front(tester), 19);
    });

    testWidgets('never turns past the first day or today', (tester) async {
      phone(tester);
      await pump(tester, month);
      await tester.pumpAndSettle();
      for (final dx in [3000.0, -6000.0]) {
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(MonthRing)),
        );
        await finger.moveBy(Offset(dx.sign * 30, 0));
        await finger.moveBy(Offset(dx, 0));
        await tester.pump();
        expect(front(tester), inInclusiveRange(-1, 20));
        await tester.pump(const Duration(seconds: 1));
        await finger.up();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a tap holds a day and another lets it go', (tester) async {
      phone(tester);
      await pump(tester, month);
      await tester.pumpAndSettle();
      final box = tester.getRect(find.byType(MonthRing));
      final view = RingView(box.size, 30);
      final at = box.topLeft + view.project(-view.step * 2, .12, 1 - .02);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(told, [17]);
      expect(front(tester), 17);
      await tester.tapAt(box.topLeft + view.project(0, .12, 1));
      await tester.pumpAndSettle();
      expect(told, [17, null]);
      expect(tester.getRect(find.byType(MonthRing)), box);
    });

    testWidgets('steps by day for a screen reader', (tester) async {
      phone(tester);
      await pump(tester, month);
      await tester.pumpAndSettle();
      tester.semantics.decrease(find.semantics.byValue(RegExp('still yours')));
      await tester.pumpAndSettle();
      expect(told.last, 18);
    });

    testWidgets('is still at once when asked for less motion', (tester) async {
      phone(tester);
      await pump(tester, month, reduced: true);
      expect(front(tester), 19);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('the drum', () {
    AccountViewData account(int i, int rupees, {bool savings = false}) =>
        AccountViewData(
          id: 'a$i',
          name: i == 2 ? 'Account 2 with a name far too long to fit' : 'Acc $i',
          type: savings ? 'Savings' : 'Bank',
          suffix: '100$i',
          isIncluded: !savings,
          balance: MoneyViewData(rupees * 100),
        );

    Future<void> pump(
      WidgetTester tester,
      List<AccountViewData> accounts, {
      Ground on = Ground.graphite,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: theme(on),
        home: Scaffold(body: AccountsOrbit(viewModel: _Accounts(accounts))),
      ),
    );

    final twelve = [
      for (var i = 0; i < 9; i++) account(i, 90000 ~/ (i + 1)),
      account(9, 0),
      account(10, -20000),
      account(11, 250000, savings: true),
    ];

    testWidgets('fits a small phone at twice the text, on both grounds', (
      tester,
    ) async {
      phone(tester, text: 2);
      for (final on in Ground.all) {
        for (final accounts in [
          [account(0, 5000)],
          twelve.take(6).toList(),
          twelve,
          [account(0, 5000, savings: true)],
          [account(0, -5000)],
        ]) {
          await tester.pumpWidget(const SizedBox());
          await pump(tester, accounts, on: on);
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView), const Offset(0, -400));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('every account opens from where it is seen', (tester) async {
      phone(tester);
      await pump(tester, twelve);
      await tester.pumpAndSettle();
      for (final item in twelve) {
        final tile = find.bySemanticsLabel(RegExp('^${item.name}, .*, '));
        await tester.scrollUntilVisible(
          tile,
          item.id == 'a11' ? -80 : 80,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(
          tester.widget<AccountScreen>(find.byType(AccountScreen)).account.id,
          item.id,
        );
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('savings are named and totalled apart', (tester) async {
      phone(tester);
      await pump(tester, twelve);
      await tester.pumpAndSettle();
      expect(find.text('Available to spend'), findsOneWidget);
      expect(find.text('Savings'), findsOneWidget);
    });
  });
}

class _Accounts extends LightModeFixture {
  _Accounts(this.accounts);

  @override
  final List<AccountViewData> accounts;
}
