import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/filing.dart';
import 'package:spendwise/features/transactions/filing_wheel.dart';

/// Holding a row opens a fan of categories: slide towards one and let go.
void main() {
  group('the places of the fan', () {
    for (final size in const [Size(360, 740), Size(411, 923)]) {
      for (final count in [1, 2, 4]) {
        test('$count on $size are on the screen, apart, and can be meant', () {
          final room = Rect.fromLTRB(0, 40, size.width, size.height - 24);
          for (var x = 24.0; x <= size.width - 24; x += 16) {
            for (var y = 130.0; y <= size.height - 110; y += 20) {
              final at = Offset(x, y);
              final fan = FanPlaces(finger: at, count: count, room: room);
              for (final (i, spot) in fan.spots.indexed) {
                expect(
                  room.contains(spot.translate(0, -28)) &&
                      room.contains(spot.translate(0, 28)),
                  isTrue,
                  reason: '$i of $count from $at is at $spot',
                );
                final way = spot - at;
                expect(
                  fan.towards(way / way.distance * 40),
                  i,
                  reason: 'towards $i of $count from $at',
                );
                expect(fan.towards(way), i, reason: 'on the face of $i, $at');
                expect(
                  fan.towards(way + const Offset(0, 44)),
                  i,
                  reason: 'on the name of $i of $count from $at',
                );
                for (final other in fan.spots.skip(i + 1)) {
                  expect(
                    (other - spot).distance,
                    greaterThan(48),
                    reason: '$i of $count from $at',
                  );
                }
              }
              expect(fan.towards(const Offset(3, 8)), isNull);
            }
          }
        });
      }
    }
  });

  group('on the Ledger', () {
    late LocalLedger ledger;
    late SpendWiseController model;
    late String lamp;

    setUp(() {
      ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      final bank = ledger.addAccount(
        name: 'Everyday',
        type: domain.AccountType.bank,
        openingBalanceMinor: 10000000,
      );
      final pot = ledger.addAccount(
        name: 'Pot',
        type: domain.AccountType.bank,
        openingBalanceMinor: 0,
      );
      String add(String name, int minute, {String? to}) =>
          ledger.addManualTransaction(
            kind: to == null
                ? domain.TransactionKind.expense
                : domain.TransactionKind.transfer,
            amountMinor: 280000,
            occurredAt: DateTime.now().subtract(Duration(minutes: minute)),
            accountId: to == null ? bank : null,
            fromAccountId: to == null ? null : bank,
            toAccountId: to,
            description: name,
            categoryId: to == null ? 'other' : null,
          );
      for (var i = 0; i < 3; i++) {
        add('Filler $i', i);
      }
      lamp = add('Lamp House', 5);
      add('Top-up', 6, to: pot);
    });
    tearDown(() => ledger.close());

    String filed() =>
        model.transactions.firstWhere((it) => it.id == lamp).category;

    Future<void> open(WidgetTester tester, {double text = 1}) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      model = SpendWiseController.forTests(ledger)
        ..setViewPreference('tour_seen', 'true')
        ..setViewPreference('ledger_span', 'all');
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: SpendWiseShell(viewModel: model),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ledger'));
      await tester.pumpAndSettle();
    }

    Future<TestGesture> hold(WidgetTester tester, String name) async {
      final finger = await tester.startGesture(
        tester.getCenter(find.text(name).first),
      );
      await tester.pump(HoldToFile.wait + const Duration(milliseconds: 10));
      await tester.pumpAndSettle();
      return finger;
    }

    Offset face(WidgetTester tester, String name) => tester.getCenter(
      find
          .ancestor(of: find.text(name).last, matching: find.byType(Column))
          .first,
    );

    for (final text in [1.0, 2.0]) {
      testWidgets('one movement files it, and Undo takes it back at $text', (
        tester,
      ) async {
        await open(tester, text: text);
        final finger = await hold(tester, 'Lamp House');
        expect(find.text('Slide to one, or let go for more'), findsOneWidget);
        await finger.moveTo(face(tester, 'Shopping'));
        await tester.pumpAndSettle();
        expect(filed(), 'Other', reason: 'it has not let go');
        await finger.up();
        await tester.pumpAndSettle();
        expect(filed(), 'Shopping');
        expect(find.text('All categories'), findsNothing);
        expect(find.text('Filed under Shopping.'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(filed(), 'Other');
      });
    }

    testWidgets('it is filed when it lands, and the row shows it', (
      tester,
    ) async {
      await open(tester);
      final finger = await hold(tester, 'Lamp House');
      await finger.moveTo(face(tester, 'Shopping'));
      await finger.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(filed(), 'Other', reason: 'it is on its way');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
      expect(filed(), 'Shopping');
      await tester.pumpAndSettle();
      expect(find.text('Shopping · Everyday'), findsOneWidget);
      expect(find.text('Other · Everyday'), findsNWidgets(3));
    });

    testWidgets('it is filed though the page goes while it is on its way', (
      tester,
    ) async {
      await open(tester);
      final finger = await hold(tester, 'Lamp House');
      await finger.moveTo(face(tester, 'Shopping'));
      await finger.up();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: const Scaffold(body: SizedBox()),
        ),
      );
      await tester.pumpAndSettle();
      expect(filed(), 'Shopping');
      expect(tester.takeException(), isNull);
    });

    testWidgets('there are four, and never the one it is in', (tester) async {
      await open(tester);
      List<String> around(String? current) => [
        for (final it in offeredAround(model, TransactionKind.expense, current))
          it.name,
      ];
      final four = around(null);
      expect(four, hasLength(4));
      for (var i = 0; i < 4; i++) {
        final others = around(four[i]);
        expect(others.toSet(), hasLength(4));
        expect(others, isNot(contains(four[i])));
        for (var k = 0; k < 4; k++) {
          if (k != i) expect(others[k], four[k], reason: 'it keeps its place');
        }
      }
    });

    testWidgets('let go where it was, the sheet opens', (tester) async {
      await open(tester);
      final finger = await hold(tester, 'Lamp House');
      await finger.moveBy(const Offset(6, 9));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('All categories'), findsOneWidget);
      expect(find.text('Slide to one, or let go for more'), findsNothing);
    });

    testWidgets('slid out and back, nothing happens', (tester) async {
      await open(tester);
      final finger = await hold(tester, 'Lamp House');
      await finger.moveBy(const Offset(0, -80));
      await tester.pumpAndSettle();
      await finger.moveBy(const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(find.text('Let go to leave it'), findsOneWidget);
      await finger.up();
      await tester.pumpAndSettle();
      expect(filed(), 'Other');
      expect(find.text('All categories'), findsNothing);
      expect(find.text('Let go to leave it'), findsNothing);
    });

    testWidgets('a move says why, and opens no fan', (tester) async {
      await open(tester);
      final finger = await hold(tester, 'Top-up');
      expect(find.text('Slide to one, or let go for more'), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();
      expect(
        find.text('A move between your accounts has no category.'),
        findsOneWidget,
      );
    });

    testWidgets('all that is shown is chosen and filed at once', (
      tester,
    ) async {
      await open(tester);
      await (await hold(tester, 'Lamp House')).up();
      await tester.pumpAndSettle();
      for (final words in ['Choose more', 'All']) {
        await tester.tap(find.text(words));
        await tester.pumpAndSettle();
      }
      expect(find.text('4 chosen'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      await tester.tap(find.text('File under'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shopping').last);
      await tester.pumpAndSettle();
      expect(
        model.transactions.where((it) => it.category == 'Shopping').length,
        4,
      );
    });
  });
}
