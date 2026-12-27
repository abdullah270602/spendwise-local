import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/coins/coin_kit.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/dashboard/month_view.dart';
import 'package:spendwise/widgets/shape_kit.dart';

/// Two promises the app makes about motion: what changes travels to where it is
/// going, and a phone that asks for less motion gets none. The second has to be
/// checked by hand, because a raw TweenAnimationBuilder honours nothing.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  ({int left, int aside, int gone, double hole}) standing(
    WidgetTester tester,
  ) => tester.state<CoinTableState>(find.byType(CoinTable)).standing;

  /// 100 came in, and this much of it is still there.
  Widget coins(int kept) => HomeCoins(
    view: MonthView(
      figures: HomeFigures(
        currency: 'PKR',
        received: 10000,
        spent: 10000 - kept,
        kept: kept,
        saved: 0,
        held: 0,
        from: DateTime(2026, 9),
        to: DateTime(2026, 9, 2),
      ),
      trail: [
        DayClose(
          day: DateTime(2026, 9),
          kept: kept,
          saved: 0,
          received: 10000,
          spent: 10000 - kept,
        ),
      ],
      days: 30,
      style: HomeSavingsStyle.off,
      height: 200,
    ),
  );

  group('the coins', () {
    setUpAll(CoinShaders.load);

    testWidgets('travel to a new month instead of jumping to it', (
      tester,
    ) async {
      await pump(tester, coins(8000));
      await tester.pumpAndSettle();
      expect(standing(tester).left, 16);

      await pump(tester, coins(2000));
      await tester.pump();
      expect(standing(tester).left, 16);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(standing(tester).left, inExclusiveRange(4, 16));

      await tester.pumpAndSettle();
      expect(standing(tester).left, 4);
    });

    testWidgets('and arrive at once when motion is turned off', (tester) async {
      await pump(tester, coins(8000), reduceMotion: true);
      await pump(tester, coins(2000), reduceMotion: true);
      await tester.pump();
      expect(standing(tester).left, 4);
      expect(
        tester.state<CoinTableState>(find.byType(CoinTable)).motion.flying,
        0,
      );
    });
  });

  group('the figures', () {
    testWidgets('count to a new value', (tester) async {
      await pump(tester, const AnimatedMinor(100000, cents: false));
      await tester.pumpAndSettle();
      expect(find.text('1,000'), findsOneWidget);

      await pump(tester, const AnimatedMinor(900000, cents: false));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('9,000'), findsNothing, reason: 'still on its way');

      await tester.pumpAndSettle();
      expect(find.text('9,000'), findsOneWidget);
    });

    testWidgets('and arrive at once when motion is turned off', (tester) async {
      await pump(
        tester,
        const AnimatedMinor(100000, cents: false),
        reduceMotion: true,
      );
      await tester.pump();
      await pump(
        tester,
        const AnimatedMinor(900000, cents: false),
        reduceMotion: true,
      );
      await tester.pump();

      expect(find.text('9,000'), findsOneWidget);
    });

    testWidgets('and never count up from nothing on a first build', (
      tester,
    ) async {
      // A figure that climbs from zero every time Home is opened would be
      // decoration, and would make the number unreadable while it climbed.
      await pump(tester, const AnimatedMinor(543210, cents: false));
      await tester.pump();
      expect(find.text('5,432'), findsOneWidget);
    });
  });
}
