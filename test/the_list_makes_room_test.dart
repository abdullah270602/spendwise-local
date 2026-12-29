import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/motion.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/widgets/shape_kit.dart';

import 'support/foreign.dart';

/// A row comes and goes in front of whoever is looking, and never under them.
void main() {
  setUpAll(loadLetters);

  final noon = DateTime(2026, 11, 28, 12);
  const frame = Duration(milliseconds: 16);

  Future<SpendWiseController> open(
    WidgetTester tester,
    LocalLedger ledger, {
    bool still = false,
    double text = 1,
  }) => pumpScreen(
    tester,
    ledger,
    (model) => ListenableBuilder(
      listenable: model,
      builder: (_, _) => LedgerScreen(viewModel: model, now: () => noon),
    ),
    still: still,
    text: text,
  );

  /// [perDay] payments on each of [days] days, "Shop 28.0" the newest.
  (LocalLedger, String) month({int days = 20, int perDay = 3}) {
    final (:ledger, :bank, wallet: _) = purse();
    for (var day = 28; day > 28 - days; day--) {
      for (var i = 0; i < perDay; i++) {
        charge(
          ledger,
          bank,
          10000 + i,
          currency: 'PKR',
          name: 'Shop $day.$i',
          at: DateTime(2026, 11, day, 11 - i),
        );
      }
    }
    return (ledger, bank);
  }

  double top(WidgetTester tester, String words) =>
      tester.getTopLeft(find.text(words)).dy;

  String id(SpendWiseController model, String name) =>
      model.transactions.firstWhere((it) => it.title == name).id;

  /// Where [words] is on every frame until nothing moves, checking that it
  /// only ever goes one way and never far in one frame.
  Future<List<double>> follow(WidgetTester tester, String words) async {
    final way = <double>[];
    do {
      await tester.pump(frame);
      way.add(top(tester, words));
    } while (tester.hasRunningAnimations && way.length < 200);
    final down = way.last >= way.first;
    for (var i = 1; i < way.length; i++) {
      final step = way[i] - way[i - 1];
      expect(down ? step : -step, greaterThanOrEqualTo(-.01), reason: '$way');
    }
    return way;
  }

  /// Pays [name] through the ledger and tells the screens, as an alert does.
  Future<void> pay(
    SpendWiseController model,
    LocalLedger ledger,
    String bank,
    String name,
    DateTime at,
  ) async {
    charge(ledger, bank, 5000, currency: 'PKR', name: name, at: at);
    await model.setOwnNames(const []);
  }

  testWidgets('a new row opens its room, then appears in it', (tester) async {
    final (ledger, bank) = month();
    final model = await open(tester, ledger);
    final before = top(tester, 'Shop 28.0');
    await pay(model, ledger, bank, 'New one', noon);
    await tester.pump();
    expect(top(tester, 'Shop 28.0'), before, reason: 'no jump');
    final way = await follow(tester, 'Shop 28.0');
    final row = tester.getSize(find.byType(RegisterRow).first).height;
    expect(way.last - before, closeTo(row, .01));
    expect(way.length, inInclusiveRange(10, 40));
    expect(way.first, isNot(closeTo(way.last, 1)));
  });

  testWidgets('a deleted one is seen to go, after its page has closed', (
    tester,
  ) async {
    final (ledger, _) = month();
    final model = await open(tester, ledger);
    final gone = id(model, 'Shop 28.1');
    final before = top(tester, 'Shop 28.2');
    await tester.tap(find.text('Shop 28.1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete transaction').last);
    await tester.pump();
    // Kept from this moment, whatever becomes of the app.
    expect(
      ledger.snapshot().transactions.where((it) => it.id == gone),
      isEmpty,
    );
    var frames = 0;
    while (find.byType(TransactionDetailsScreen).evaluate().isNotEmpty) {
      expect(find.text('Shop 28.1'), findsWidgets, reason: 'frame $frames');
      await tester.pump(frame);
      expect(++frames, lessThan(100));
    }
    expect(find.text('Shop 28.1'), findsOneWidget);
    expect(top(tester, 'Shop 28.2'), closeTo(before, .01));
    final way = await follow(tester, 'Shop 28.2');
    expect(way.length, greaterThan(10));
    expect(find.text('Shop 28.1'), findsNothing);

    // Undo plays it backwards.
    final closed = top(tester, 'Shop 28.2');
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(top(tester, 'Shop 28.2'), closeTo(closed, .01));
    await follow(tester, 'Shop 28.2');
    expect(top(tester, 'Shop 28.2'), closeTo(before, .01));
    await tester.pumpAndSettle();
  });

  testWidgets('leaving its page another way loses no deletion', (tester) async {
    final (ledger, _) = month();
    final model = await open(tester, ledger);
    final gone = id(model, 'Shop 28.1');
    await tester.tap(find.text('Shop 28.1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete transaction').last);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(model.transactions.where((it) => it.id == gone), isEmpty);
  });

  testWidgets('it can turn round on the way', (tester) async {
    final (ledger, _) = month();
    final model = await open(tester, ledger);
    final before = top(tester, 'Shop 28.2');
    final gone = id(model, 'Shop 28.1');
    await model.deleteTransaction(gone);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final half = top(tester, 'Shop 28.2');
    expect(half, lessThan(before));
    await model.restoreTransaction(gone);
    await tester.pump();
    expect(top(tester, 'Shop 28.2'), closeTo(half, .01));
    await follow(tester, 'Shop 28.2');
    expect(top(tester, 'Shop 28.2'), closeTo(before, .01));
    expect(find.text('Shop 28.1'), findsOneWidget);
  });

  testWidgets('a day folds away with its last row and opens with its first', (
    tester,
  ) async {
    final (ledger, bank) = month(days: 4, perDay: 1);
    final model = await open(tester, ledger);
    final before = top(tester, 'Shop 26.0');
    final gone = id(model, 'Shop 27.0');
    await model.deleteTransaction(gone);
    await tester.pump();
    expect(find.text('Yesterday'), findsOneWidget);
    expect(top(tester, 'Shop 26.0'), before);
    await follow(tester, 'Shop 26.0');
    expect(find.text('Yesterday'), findsNothing);
    expect(top(tester, 'Shop 26.0'), lessThan(before - 90));

    await model.restoreTransaction(gone);
    await tester.pump();
    await follow(tester, 'Shop 26.0');
    expect(find.text('Yesterday'), findsOneWidget);
    expect(top(tester, 'Shop 26.0'), closeTo(before, .01));

    // The very last one leaves what an empty month says.
    for (final it in model.transactions.toList()) {
      await model.deleteTransaction(it.id);
      await tester.pumpAndSettle();
    }
    expect(find.text('Nothing recorded yet.'), findsOneWidget);
    await pay(model, ledger, bank, 'First', noon);
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  group('out of sight, nothing moves', () {
    for (final text in [1.0, 2.0]) {
      testWidgets('at ${text}x', (tester) async {
        final (ledger, bank) = month();
        final model = await open(tester, ledger, text: text);
        final list = find.byType(CustomScrollView);
        // Two rows into a day, so that it changes on both sides of the edge.
        await tester.drag(list, const Offset(0, -1500));
        await tester.pumpAndSettle();
        final shown = [
          for (final row in find.byType(RegisterRow).hitTestable().evaluate())
            (row.widget as RegisterRow).name,
        ];
        final held = shown[shown.length ~/ 2];
        final day = int.parse(shown.first.split(' ').last.split('.').first);
        final at = top(tester, held);

        Future<void> still(String why, Future<void> Function() change) async {
          await change();
          for (var i = 0; i < 40; i++) {
            await tester.pump(frame);
            expect(top(tester, held), closeTo(at, .6), reason: '$why, $i');
          }
          expect(tester.takeException(), isNull);
        }

        await still(
          'one arrives',
          () => pay(model, ledger, bank, 'New one', noon),
        );
        await still(
          'on a day of its own, over all of them',
          () => pay(model, ledger, bank, 'Newer', DateTime(2026, 11, 29)),
        );
        await still('several go', () async {
          await model.deleteTransaction(id(model, 'Shop 28.0'));
          await model.deleteTransaction(id(model, 'New one'));
        });
        await still('a whole day goes', () async {
          for (var i = 0; i < 3; i++) {
            await model.deleteTransaction(id(model, 'Shop ${day + 2}.$i'));
          }
        });
        await still('ten arrive together', () async {
          for (var i = 0; i < 10; i++) {
            charge(
              ledger,
              bank,
              700,
              currency: 'PKR',
              name: 'Many $i',
              at: noon.add(Duration(minutes: i)),
            );
          }
          await model.setOwnNames(const []);
        });
        await still(
          'one goes under the window',
          () => model.deleteTransaction(id(model, 'Shop 10.0')),
        );
      });
    }
  });

  testWidgets('a flick is not turned back by what arrives over it', (
    tester,
  ) async {
    final (ledger, bank) = month();
    final model = await open(tester, ledger);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -60),
      900,
    );
    await tester.pump(frame);
    // Nothing answers a touch while the page is moving, so by where they are.
    final held = [
      for (final row in tester.widgetList<RegisterRow>(
        find.byType(RegisterRow),
      ))
        if (top(tester, row.name) case > 300 && < 700) row.name,
    ].last;
    var was = top(tester, held);
    await pay(model, ledger, bank, 'New one', noon);
    for (var i = 0; i < 12; i++) {
      await tester.pump(frame);
      if (find.text(held).evaluate().isEmpty) break;
      final now = top(tester, held);
      expect(now, lessThanOrEqualTo(was + .1), reason: 'frame $i');
      expect(was - now, lessThan(40), reason: 'frame $i');
      was = now;
    }
    await tester.pumpAndSettle();
  });

  testWidgets('a crowd, another month and less motion change at once', (
    tester,
  ) async {
    final (ledger, bank) = month();
    var model = await open(tester, ledger);
    final before = top(tester, 'Shop 28.0');
    for (var i = 0; i < 6; i++) {
      charge(
        ledger,
        bank,
        700,
        currency: 'PKR',
        name: 'Many $i',
        at: noon.add(Duration(minutes: i)),
      );
    }
    await model.setOwnNames(const []);
    await tester.pump();
    final after = top(tester, 'Shop 28.0');
    expect(after, greaterThan(before + 300));
    await tester.pumpAndSettle();
    expect(top(tester, 'Shop 28.0'), after);

    await tester.pumpWidget(const SizedBox());
    model = await open(tester, ledger, still: true);
    await model.deleteTransaction(id(model, 'Many 5'));
    await tester.pump();
    expect(find.text('Many 5'), findsNothing);
    final at = top(tester, 'Many 4');
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester, 'Many 4'), at);
  });

  testWidgets('one that came keeps still when it is scrolled back to', (
    tester,
  ) async {
    final (ledger, bank) = month();
    final model = await open(tester, ledger);
    await pay(model, ledger, bank, 'New one', noon);
    await tester.pumpAndSettle();
    final list = find.byType(CustomScrollView);
    await tester.drag(list, const Offset(0, -2000));
    await tester.pump(Motion.slow);
    await tester.drag(list, const Offset(0, 1960));
    await tester.pump();
    final at = top(tester, 'New one');
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester, 'New one'), at);
  });
}
