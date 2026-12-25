import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/looks/deck/accounts_deck.dart';
import 'package:spendwise/features/looks/deck/card_tint.dart';
import 'package:spendwise/features/looks/deck/corridor.dart';
import 'package:spendwise/features/looks/deck/home_deck.dart';
import 'package:spendwise/features/looks/month_view.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'light_mode_fixture.dart';

class _Accounts extends LightModeFixture {
  _Accounts(this.accounts);

  @override
  final List<AccountViewData> accounts;
}

/// [count] accounts: the second is overdrawn, the third empty, every fourth
/// put away.
List<AccountViewData> _accounts(int count) => [
  for (var i = 0; i < count; i++)
    AccountViewData(
      id: 'a$i',
      name: i == 4 ? 'An account with a very long name indeed' : 'Account $i',
      type: 'Bank',
      suffix: '${1000 + i}',
      isIncluded: i % 4 != 3,
      balance: MoneyViewData(switch (i) {
        1 => -2100000,
        2 => 0,
        _ => 9000000 - i * 500000,
      }),
    ),
];

List<DayClose> _trail(int days, {int from = 9000000, int received = 9000000}) =>
    [
      for (var i = 0; i < days; i++)
        DayClose(
          day: DateTime(2026, 9, i + 1),
          kept: from - (i + 1) * 700000,
          saved: i > 2 ? 500000 : 0,
          received: i == 0 ? received : 0,
          spent: 700000,
        ),
    ];

class _Home extends StatefulWidget {
  const _Home(
    this.trail,
    this.days, {
    super.key,
    this.style = HomeSavingsStyle.off,
  });

  final List<DayClose> trail;

  /// Everything the corridor reported, in order.
  final List<int?> days;
  final HomeSavingsStyle style;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final model = LightModeFixture();
  int? _day;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: HomeDeck(
      view: MonthView(
        viewModel: model,
        figures: HomeFigures(
          received: widget.trail.fold(0, (sum, day) => sum + day.received),
          spent: widget.trail.fold(0, (sum, day) => sum + day.spent),
          kept: widget.trail.last.kept,
          saved: widget.trail.last.saved,
          held: 0,
          from: widget.trail.first.day,
          to: widget.trail.last.day,
        ),
        trail: widget.trail,
        days: 30,
        style: widget.style,
        height: 220,
        day: _day,
        onDay: (day) {
          widget.days.add(day);
          setState(() => _day = day);
        },
      ),
    ),
  );
}

void main() {
  tearDown(() => SpendWiseColors.apply(null, on: Ground.graphite));

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Ground on = Ground.graphite,
    double text = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: on.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: Scaffold(body: child),
          ),
        ),
      ),
    );
    still ? await tester.pump() : await tester.pumpAndSettle();
  }

  String corridor(WidgetTester tester) => tester
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(Corridor),
          matching: find.byType(CustomPaint),
        ),
      )
      .first
      .painter
      .toString();

  for (final ground in Ground.all) {
    for (final text in [1.0, 2.0]) {
      testWidgets('home draws every kind of month, ${ground.id} x$text', (
        tester,
      ) async {
        for (final trail in [
          _trail(1),
          _trail(7),
          _trail(30),
          _trail(12, from: 0, received: 0),
        ]) {
          for (final style in HomeSavingsStyle.values) {
            await pump(
              tester,
              _Home(trail, const [], key: UniqueKey(), style: style),
              on: ground,
              text: text,
            );
            expect(tester.takeException(), isNull);
          }
        }
      });

      testWidgets('accounts draws any number, ${ground.id} x$text', (
        tester,
      ) async {
        for (final count in [1, 2, 6, 12]) {
          await pump(
            tester,
            AccountsDeck(
              key: UniqueKey(),
              viewModel: _Accounts(_accounts(count)),
            ),
            on: ground,
            text: text,
          );
          expect(tester.takeException(), isNull);
          // The savings deck can be waiting below the fold.
          await tester.dragUntilVisible(
            find.text('Account ${count > 3 ? 3 : 0}'),
            find.byType(ListView),
            const Offset(0, -200),
          );
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('dragging reports the days it passes, then lets go', (
    tester,
  ) async {
    final days = <int?>[];
    await pump(tester, _Home(_trail(24), days));
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Corridor)),
    );
    await finger.moveBy(const Offset(-25, 0));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final passed = days.whereType<int>().toList();
    expect(passed.length, greaterThan(5));
    expect(passed, [...passed]..sort((a, b) => b.compareTo(a)));
    expect(corridor(tester), isNot(contains('camera: 23.000')));

    await finger.up();
    await tester.pumpAndSettle();
    expect(days.last, isNull);
    expect(corridor(tester), contains('camera: 23.0'));
  });

  testWidgets('a tapped day is held until it is tapped again', (tester) async {
    final days = <int?>[];
    await pump(tester, _Home(_trail(7), days));
    final box = tester.getRect(find.byType(Corridor));
    // The first day stands clear of the others at the far end.
    final far = box.topLeft + const Offset(262, 40);
    await tester.tapAt(far);
    await tester.pumpAndSettle();
    expect(days.last, isNotNull);
    await tester.tapAt(box.bottomLeft + const Offset(60, -50));
    await tester.pumpAndSettle();
    expect(days.last, isNull);
  });

  testWidgets('with less motion everything is in place at once', (
    tester,
  ) async {
    await pump(tester, _Home(_trail(9), const []), still: true);
    expect(corridor(tester), contains('deal: 1.000'));
    expect(await tester.pumpAndSettle(), 1);
  });

  testWidgets('with less motion the cards are already fanned', (tester) async {
    await pump(
      tester,
      AccountsDeck(viewModel: _Accounts(_accounts(6))),
      still: true,
    );
    expect(await tester.pumpAndSettle(), 1);
  });

  testWidgets('every account says what it is, and opens', (tester) async {
    final handle = tester.ensureSemantics();
    final accounts = _accounts(12);
    await pump(tester, AccountsDeck(viewModel: _Accounts(accounts)));
    expect(
      find.bySemanticsLabel(RegExp(r'^Account 1, .*21,000')),
      findsOneWidget,
    );
    for (final account in accounts) {
      final name = find.text(account.name);
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(find.bySemanticsLabel(RegExp('^${account.name},')))
            .height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).account.id,
        account.id,
      );
      Navigator.of(tester.element(find.byType(AccountScreen))).pop();
      await tester.pumpAndSettle();
    }
    handle.dispose();
  });

  test('an icon tints its card by its strongest hue, never by its paper', () {
    Uint8List pixels(List<(Color, int)> runs) => Uint8List.fromList([
      for (final (color, count) in runs)
        for (var i = 0; i < count; i++) ...[
          (color.r * 255).round(),
          (color.g * 255).round(),
          (color.b * 255).round(),
          255,
        ],
    ]);
    const blue = Color(0xFF0072BC);
    final tint = dominant(pixels([(Colors.white, 500), (blue, 76)]))!;
    expect(HSLColor.fromColor(tint).hue, closeTo(203, 4));
    // Yellow would mute to the gold of savings, so a second colour wins.
    const yellow = Color(0xFFFFC20E), red = Color(0xFFED1C24);
    final both = dominant(pixels([(yellow, 120), (red, 90)]))!;
    expect(HSLColor.fromColor(both).hue, anyOf(lessThan(20), greaterThan(340)));
    final only = dominant(pixels([(yellow, 120), (Colors.white, 90)]))!;
    expect(HSLColor.fromColor(only).hue, closeTo(45, 6));
    expect(dominant(Uint8List(16)), isNull);
  });

  test('ink reads on every card, whatever the bank', () {
    for (final ground in Ground.all) {
      SpendWiseColors.apply(null, on: ground);
      for (var hue = 0; hue < 360; hue += 15) {
        final card = cardColor(HSLColor.fromAHSL(1, hue + 0, 1, .5).toColor());
        expect(contrastRatio(SpendWiseColors.fg, card), greaterThan(7));
        final quiet = Color.alphaBlend(
          SpendWiseColors.fg.withValues(alpha: .66),
          card,
        );
        expect(contrastRatio(quiet, card), greaterThan(3.8));
        expect(contrastRatio(SpendWiseColors.spend, card), greaterThan(3.8));
      }
    }
  });
}
