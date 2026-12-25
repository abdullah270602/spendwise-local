import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/month_form.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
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

  /// The last disc's width. The painter's fields are private; its toString
  /// carries them, which is enough to see a value travelling.
  double lastDisc(WidgetTester tester) => double.parse(
    RegExp(r'([-0-9.]+); days')
        .firstMatch(
          '${tester.widget<CustomPaint>(find.descendant(of: find.byType(MonthForm), matching: find.byType(CustomPaint))).painter}',
        )!
        .group(1)!,
  );

  Widget form(int evening) => MonthForm(
    height: 200,
    days: 30,
    trail: [
      for (final (i, kept) in [10000, evening].indexed)
        DayClose(
          day: DateTime(2026, 9, i + 1),
          kept: kept,
          saved: 0,
          received: 0,
          spent: 0,
        ),
    ],
  );

  group('the form', () {
    testWidgets('travels to a new month instead of jumping to it', (
      tester,
    ) async {
      await pump(tester, form(8000));
      await tester.pumpAndSettle();
      expect(lastDisc(tester), closeTo(.8, .001));

      await pump(tester, form(2000));
      await tester.pump(const Duration(milliseconds: 60));
      expect(lastDisc(tester), inExclusiveRange(.2, .8));

      await tester.pumpAndSettle();
      expect(lastDisc(tester), closeTo(.2, .001));
    });

    testWidgets('and arrives at once when motion is turned off', (
      tester,
    ) async {
      await pump(tester, form(8000), reduceMotion: true);
      await pump(tester, form(2000), reduceMotion: true);
      await tester.pump();
      expect(lastDisc(tester), closeTo(.2, .001));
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
