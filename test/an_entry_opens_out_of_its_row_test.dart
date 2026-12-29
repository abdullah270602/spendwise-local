import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/entry_flight.dart';
import 'package:spendwise/features/transactions/entry_row.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/widgets/entry_seat.dart';

/// A payment opens out of its row and goes back into it: by the arrow, by the
/// phone's own back, and by being pulled down from the top of its page.
///
/// Every name and figure below is invented.
void main() {
  const frame = Duration(microseconds: 8333);
  const shop = 'Corner Grocer';
  final page = find.byType(TransactionDetailsScreen);
  final picture = GlobalKey();

  late LocalLedger ledger;
  late SpendWiseController model;
  late List<String> ids;
  var rows = 0;

  Future<void> open(
    WidgetTester tester, {
    double text = 1,
    bool still = false,
    String name = shop,
    String? shownAs,
    double height = 740,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    final bank = ledger.addAccount(
      name: 'Everyday',
      type: domain.AccountType.bank,
      openingBalanceMinor: 10000000,
    );
    ids = [
      for (var i = 0; i < 12; i++)
        ledger.addManualTransaction(
          kind: domain.TransactionKind.expense,
          amountMinor: 280000 + i * 100,
          currency: 'PKR',
          occurredAt: DateTime(2026, 9, 20 - i, 10),
          accountId: bank,
          description: i == 3 ? name : 'Shop $i',
          categoryId: 'groceries',
        ),
    ];
    model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    rows = 0;
    await tester.pumpWidget(
      RepaintBoundary(
        key: picture,
        child: MaterialApp(
          theme: SpendWiseTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (_, _) => ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 60,
                ),
                children: [
                  for (final entry in model.transactions)
                    Builder(
                      key: ValueKey(entry.id),
                      builder: (_) {
                        rows++;
                        return EntryRow(
                          entry: shownAs != null && entry.id == ids[3]
                              ? _named(entry, shownAs)
                              : entry,
                          viewModel: model,
                          meta: 'Groceries',
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  EntryFlight flight(WidgetTester tester) => tester
      .widget<TransactionDetailsScreen>(
        find.byType(TransactionDetailsScreen, skipOffstage: false),
      )
      .flight!;

  EntrySeatState row(WidgetTester tester) => tester.state<EntrySeatState>(
    find.byWidgetPredicate(
      (it) => it is EntrySeat && it.id == ids[3] && it.key is! GlobalKey,
      skipOffstage: false,
    ),
  );

  Future<void> tap(WidgetTester tester, [String name = shop]) async {
    await tester.tap(find.text(name));
    await tester.pump();
  }

  Future<void> settled(WidgetTester tester, [String name = shop]) async {
    await tap(tester, name);
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(flight(tester).settled.value, isTrue);
  }

  /// Pulls [by] in steps a finger would make, and stays down.
  Future<TestGesture> pull(
    WidgetTester tester,
    double by, {
    Offset from = const Offset(180, 420),
    int steps = 20,
  }) async {
    final finger = await tester.startGesture(from);
    for (var i = 1; i <= steps; i++) {
      await finger.moveBy(Offset(0, by / steps), timeStamp: frame * i);
      await tester.pump(frame);
    }
    return finger;
  }

  /// Lets go with no speed left.
  Future<void> letGo(WidgetTester tester, TestGesture finger) async {
    await finger.up(timeStamp: const Duration(seconds: 2));
    await tester.pump(frame);
  }

  Future<ByteData> look(WidgetTester tester) async => (await tester.runAsync(
    () async {
      final box =
          picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!;
    },
  ))!;

  /// How many channels of how many pixels are plainly another colour. The edge
  /// of a letter that falls between two pixels is some; a letter that is drawn
  /// twice, or not at all, or has moved by one is hundreds.
  int unlike(ByteData a, ByteData b) {
    var count = 0;
    for (var i = 0; i < a.lengthInBytes; i++) {
      if ((a.getUint8(i) - b.getUint8(i)).abs() > 40) count++;
    }
    return count;
  }

  testWidgets('it starts as the row, and arrives as the page', (tester) async {
    await open(tester);
    final list = await look(tester);
    await tap(tester);
    // The first tick has no time in it: the pieces are where the row had them.
    await tester.pump();
    expect(row(tester).away.value, isTrue);
    expect(unlike(list, await look(tester)), lessThan(120));

    await tester.pumpAndSettle();
    expect(row(tester).away.value, isTrue, reason: 'nobody can see it');
    final there = await look(tester);
    flight(tester).hold(const Offset(180, 420));
    await tester.pump();
    expect(flight(tester).settled.value, isFalse);
    expect(unlike(there, await look(tester)), lessThan(120));
    flight(tester).release(Offset.zero);
    await tester.pumpAndSettle();
    expect(unlike(there, await look(tester)), 0);
  });

  testWidgets('coming back it ends as the row', (tester) async {
    await open(tester);
    final list = await look(tester);
    await settled(tester);
    flight(tester).close();
    while (flight(tester).near > .004) {
      await tester.pump(frame);
    }
    expect(unlike(list, await look(tester)), lessThan(2500));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(row(tester).away.value, isFalse);
    expect(unlike(list, await look(tester)), 0);
  });

  testWidgets('a short pull springs back, a long one goes home', (
    tester,
  ) async {
    await open(tester);
    await settled(tester);
    await letGo(tester, await pull(tester, 60));
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(flight(tester).settled.value, isTrue);

    await letGo(tester, await pull(tester, 180));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(row(tester).away.value, isFalse);
  });

  testWidgets('a short flick goes home', (tester) async {
    await open(tester);
    await settled(tester);
    final finger = await pull(tester, 70, steps: 6);
    await finger.up(timeStamp: frame * 7);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });

  testWidgets('the page stays under the finger', (tester) async {
    await open(tester);
    await settled(tester);
    final finger = await pull(tester, 60);
    final before = flight(tester).shift;
    await finger.moveBy(const Offset(7, 30));
    await tester.pump(frame);
    final moved = flight(tester).shift - before;
    expect(moved.dx, closeTo(7, .01));
    expect(moved.dy, closeTo(30, .01));
    await letGo(tester, finger);
    await tester.pumpAndSettle();
  });

  testWidgets('it is caught on its way back, without a jump, and reversed', (
    tester,
  ) async {
    await open(tester);
    await settled(tester);
    await tester.tap(find.byTooltip('Back'));
    while (flight(tester).near > .6) {
      await tester.pump(frame);
    }
    final was = flight(tester).shift;
    final box = tester.getRect(find.byType(EntrySeat).last);
    final finger = await tester.startGesture(
      box.topLeft + const Offset(20, 20),
    );
    expect((flight(tester).shift - was).distance, lessThan(.01));
    await finger.moveBy(const Offset(0, -12));
    await tester.pump(frame);
    expect((flight(tester).shift - was).dy, closeTo(-12, .01));
    await finger.moveBy(const Offset(0, -60), timeStamp: frame * 2);
    await letGo(tester, finger);
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(flight(tester).settled.value, isTrue);
  });

  testWidgets('the system back flies it home, even on its way out', (
    tester,
  ) async {
    await open(tester);
    await tap(tester);
    for (var i = 0; i < 12; i++) {
      await tester.pump(frame);
    }
    final near = flight(tester).near;
    await tester.binding.handlePopRoute();
    await tester.pump(frame);
    expect(flight(tester).near, closeTo(near, .2));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(row(tester).away.value, isFalse);
  });

  testWidgets('a page scrolled down, or a finger going across, is not pulled', (
    tester,
  ) async {
    await open(tester, height: 420);
    await settled(tester);
    await tester.drag(page, const Offset(0, -120));
    await tester.pumpAndSettle();
    var finger = await pull(tester, 60, from: const Offset(180, 250));
    expect(flight(tester).settled.value, isTrue);
    await letGo(tester, finger);
    await tester.pumpAndSettle();
    // Its head is under the bar, so going back from here only fades.
    await tester.drag(page, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump(frame);
    expect(flight(tester).cargo, isNull);
    expect(row(tester).away.value, isFalse);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    await settled(tester);

    finger = await tester.startGesture(const Offset(80, 250));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(12, 4));
      await tester.pump(frame);
    }
    expect(flight(tester).settled.value, isTrue);
    await finger.up();
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
  });

  testWidgets(
    'a row that has gone is faded from, and one that moved is found',
    (tester) async {
      await open(tester);
      await settled(tester);
      // Another entry above it puts it a row lower.
      await model.saveManualTransaction(
        ManualTransactionDraft(
          title: 'Newer',
          amount: const MoneyViewData(5000),
          kind: TransactionKind.expense,
          accountId: model.accounts.first.id,
          category: 'groceries',
          occurredAt: DateTime(2026, 9, 25),
        ),
      );
      await tester.pumpAndSettle();
      flight(tester).close();
      while (flight(tester).near > .01) {
        await tester.pump(frame);
      }
      final face = tester.getCenter(
        find.descendant(
          of: find.byWidget(row(tester).widget),
          matching: find.text(shop),
        ),
      );
      expect(flight(tester).cargo!.spot(0).dy, closeTo(face.dy, 20));
      await tester.pumpAndSettle();
      expect(page, findsNothing);

      await settled(tester);
      await model.deleteTransaction(ids[3]);
      await tester.pump();
      flight(tester).close();
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (why, text, shown) in [
    ('large text', 2.0, null),
    ('a row that says something else', 1.0, 'Grocer'),
  ]) {
    testWidgets('$why only fades, and can still be pulled', (tester) async {
      await open(tester, text: text, shownAs: shown);
      await tap(tester, shown ?? shop);
      for (var i = 0; i < 6; i++) {
        await tester.pump(frame);
        expect(flight(tester).cargo, isNull);
        expect(row(tester).away.value, isFalse);
      }
      await tester.pumpAndSettle();
      expect(flight(tester).settled.value, isTrue);
      await letGo(tester, await pull(tester, 180));
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with less motion nothing moves', (tester) async {
    await open(tester, still: true);
    await tap(tester);
    for (var i = 0; i < 30 && !flight(tester).settled.value; i++) {
      await tester.pump(frame);
      expect(flight(tester).shift, Offset.zero);
      expect(flight(tester).cargo, isNull);
    }
    expect(flight(tester).settled.value, isTrue);
    final finger = await pull(tester, 180);
    expect(flight(tester).shift, Offset.zero);
    await letGo(tester, finger);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });

  testWidgets('neither the list nor the page is built on the way', (
    tester,
  ) async {
    await open(tester);
    await settled(tester);
    final built = <Type>[];
    final before = rows;
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final finger = await pull(tester, 60);
    built.clear();
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, 4), timeStamp: frame * (21 + i));
      await tester.pump(frame);
    }
    debugOnRebuildDirtyWidget = null;
    expect(rows, before);
    expect(built.toSet(), {
      // The route's own, which hands back what it had.
      ListenableBuilder,
      AnimatedBuilder,
    });
    await letGo(tester, finger);
    await tester.pumpAndSettle();
  });

  testWidgets('taken away in the middle, it leaves nothing behind', (
    tester,
  ) async {
    await open(tester);
    await tap(tester);
    await tester.pump(frame * 8);
    Navigator.of(tester.element(page)).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(row(tester).away.value, isFalse);
    await settled(tester);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long name cut short in its row still arrives whole', (
    tester,
  ) async {
    const long = 'The Corner Grocer and Bakery of the Old Northern Market Road';
    await open(tester, name: long);
    await tap(tester, long);
    await tester.pump(frame * 10);
    expect(flight(tester).cargo, isNotNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

TransactionViewData _named(TransactionViewData it, String title) =>
    TransactionViewData(
      id: it.id,
      title: title,
      subtitle: it.subtitle,
      amount: it.amount,
      kind: it.kind,
      occurredAt: it.occurredAt,
      category: it.category,
      accountName: it.accountName,
      accountId: it.accountId,
    );
