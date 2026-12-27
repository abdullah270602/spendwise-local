import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/accounts/wallet/account_face.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/accounts/wallet/card_flight.dart';
import 'package:spendwise/features/accounts/wallet/card_pocket.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/entry_row.dart';

/// A card taken to its page goes back where it came from: by the arrow, by the
/// phone's own back, and by being pulled down. One movement does all three.
void main() {
  const frame = Duration(microseconds: 8333);

  Future<SpendWiseController> open(
    WidgetTester tester, {
    void Function(LocalLedger)? seed,
    Ground ground = Ground.graphite,
    double text = 1,
    double height = 740,
    bool still = false,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    seed == null ? ledger.seedDemoData() : seed(ledger);
    final model = SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            gestureSettings: const DeviceGestureSettings(touchSlop: 8),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => AccountsWallet(viewModel: model),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  final screen = find.byType(AccountScreen);
  final leather = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is WalletFront,
  );

  /// A card's face as the wallet draws it, which is there under the page too.
  Finder face(String name) => find.descendant(
    of: find.byType(CardPocket, skipOffstage: false),
    matching: find.byWidgetPredicate(
      (widget) => widget is AccountFace && widget.account.name == name,
      skipOffstage: false,
    ),
    skipOffstage: false,
  );

  /// The card at the head of the page.
  final head = find.descendant(of: screen, matching: find.byType(AccountFace));

  Future<CardFlight> go(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    return tester.widget<AccountScreen>(screen).flight!;
  }

  void same(Rect a, Rect b) {
    expect(a.top, moreOrLessEquals(b.top, epsilon: .01));
    expect(a.left, moreOrLessEquals(b.left, epsilon: .01));
    expect(a.width, moreOrLessEquals(b.width, epsilon: .01));
  }

  /// Down in [steps] of [by] points a frame, held at the end.
  Future<TestGesture> pull(
    WidgetTester tester, {
    Offset from = const Offset(180, 200),
    double by = 4,
    int steps = 30,
    double across = 0,
  }) async {
    final finger = await tester.startGesture(from);
    for (var i = 1; i <= steps; i++) {
      await finger.moveBy(Offset(across, by), timeStamp: frame * i);
      await tester.pump(frame);
    }
    return finger;
  }

  for (final ground in Ground.all) {
    for (final text in [1.0, 2.0]) {
      testWidgets('it lies under the finger to the pixel, on ${ground.id} at '
          '${text}x', (tester) async {
        await open(tester, ground: ground, text: text, height: 900);
        final flight = await go(tester, 'Meezan Current');
        // From the card, and from the page under it.
        for (final y in [160.0, 700.0]) {
          final home = tester.getRect(head);
          final finger = await tester.startGesture(Offset(180, y));
          await finger.moveBy(const Offset(0, 9));
          await tester.pump(frame);
          // The slop is not made up for in one jump.
          expect(tester.getRect(head).top, moreOrLessEquals(home.top));
          var down = 0.0;
          for (var i = 0; i < 40; i++) {
            await finger.moveBy(const Offset(1, 3));
            await tester.pump(frame);
            down += 3;
            final now = tester.getRect(head);
            // What it was taken by stays put as it shrinks about it.
            final held =
                ((y + 9).clamp(home.top, home.bottom) - home.top) / home.height;
            expect(
              now.top + held * now.height,
              moreOrLessEquals(
                home.top + held * home.height + down,
                epsilon: .01,
              ),
            );
            // The wallet draws its own in the same place, under the page.
            same(tester.getRect(face('Meezan Current')), now);
          }
          expect(flight.ground, lessThan(.75), reason: 'the wallet shows');
          expect(flight.cover, 1, reason: 'a card in a hand is whole');
          await finger.moveBy(const Offset(-40, -90));
          await finger.up();
          await tester.pumpAndSettle();
          expect(screen, findsOneWidget);
          same(tester.getRect(head), home);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('let go of past the distance it goes back, short of it stays', (
    tester,
  ) async {
    await open(tester);
    final was = tester.getRect(face('Meezan Current'));
    await go(tester, 'Meezan Current');
    var finger = await pull(tester, by: 3, steps: 25);
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up(timeStamp: const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    finger = await pull(tester, by: 4, steps: 32);
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up(timeStamp: const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    same(tester.getRect(face('Meezan Current')), was);
  });

  testWidgets(
    'a flick sends it back from almost nowhere, and one up keeps it',
    (tester) async {
      await open(tester);
      final flight = await go(tester, 'Meezan Current');
      var finger = await pull(tester, by: 5, steps: 44);
      for (var i = 45; i < 57; i++) {
        await finger.moveBy(const Offset(0, -6), timeStamp: frame * i);
      }
      await finger.up(timeStamp: frame * 57);
      await tester.pumpAndSettle();
      expect(screen, findsOneWidget);
      expect(flight.settled.value, isTrue);
      finger = await pull(tester, by: 11, steps: 5);
      await finger.up(timeStamp: frame * 5);
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
    },
  );

  testWidgets('what is not a pull from the top is left alone', (tester) async {
    await open(tester);
    final flight = await go(tester, 'Meezan Current');
    final page = tester
        .state<ScrollableState>(
          find.descendant(of: screen, matching: find.byType(Scrollable)).first,
        )
        .position;
    void unmoved() => expect(flight.settled.value, isTrue);

    // Across, even as it wanders down.
    await tester.timedDragFrom(
      const Offset(60, 200),
      const Offset(200, 60),
      const Duration(milliseconds: 200),
    );
    await tester.pump(frame);
    unmoved();
    // Up the page.
    await tester.dragFrom(const Offset(180, 500), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(page.pixels, greaterThan(100));
    unmoved();
    // Down again, and on past the top: that finger was scrolling.
    final finger = await pull(tester, by: 10, steps: 45);
    expect(page.pixels, 0);
    unmoved();
    await finger.up();
    await tester.pumpAndSettle();
    // The card says nothing to a tap, and a row opens its entry.
    await tester.tapAt(const Offset(180, 160));
    await tester.pump(frame);
    unmoved();
    await tester.tap(find.byType(EntryRow).first);
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    unmoved();
  });

  testWidgets('it goes on at the speed it was let go of, and never jumps', (
    tester,
  ) async {
    await open(tester, height: 900);
    for (final (by, steps) in [(4.0, 32), (9.0, 9), (2.0, 24)]) {
      final flight = await go(tester, 'SadaPay');
      final finger = await pull(tester, by: by, steps: steps);
      final tops = [flight.at.dy];
      final wide = [flight.width];
      await finger.up(timeStamp: frame * steps);
      for (var i = 0; i < 40; i++) {
        await tester.pump(frame);
        tops.add(flight.at.dy);
        wide.add(flight.width);
      }
      final moved = [
        for (var i = 1; i < tops.length; i++) tops[i] - tops[i - 1],
      ];
      // It brakes at once where it has to turn round, by under a point a frame.
      expect(moved.first, moreOrLessEquals(by, epsilon: .5 + by * .25));
      var last = by;
      for (final step in moved) {
        expect((step - last).abs(), lessThan(3), reason: '$by: $moved');
        last = step;
      }
      for (var i = 1; i < wide.length; i++) {
        expect((wide[i] - wide[i - 1]).abs(), lessThan(3));
      }
      await tester.pumpAndSettle();
      if (screen.evaluate().isNotEmpty) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('it can be caught on its way, and brought back', (tester) async {
    await open(tester, height: 900);
    final flight = await go(tester, 'JazzCash');
    await tester.pageBack();
    for (var i = 0; i < 12; i++) {
      await tester.pump(frame);
    }
    expect(flight.settled.value, isFalse);
    final before = flight.at;
    final finger = await tester.startGesture(before + const Offset(100, 60));
    await tester.pump(frame);
    await tester.pump(frame);
    expect((flight.at - before).distance, lessThan(4), reason: 'it stopped');
    for (var i = 1; i < 30; i++) {
      await finger.moveBy(const Offset(0, -8), timeStamp: frame * i);
      await tester.pump(frame);
    }
    await finger.up(timeStamp: frame * 30);
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(flight.settled.value, isTrue);
    // Only touched, and it goes on.
    await tester.pageBack();
    for (var i = 0; i < 12; i++) {
      await tester.pump(frame);
    }
    final touch = await tester.startGesture(flight.at + const Offset(100, 60));
    await tester.pump(frame);
    await touch.up();
    await tester.pumpAndSettle();
    expect(flight.settled.value || screen.evaluate().isEmpty, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the arrow, the phone and the app all bring it down the one way',
    (tester) async {
      await open(tester);
      final was = tester.getRect(face('SadaPay'));
      final ways = <List<double>>[];
      for (final back in <Future<void> Function()>[
        () => tester.pageBack(),
        () async => tester.binding.handlePopRoute(),
        () async => tester.state<NavigatorState>(find.byType(Navigator)).pop(),
      ]) {
        await go(tester, 'SadaPay');
        await back();
        final tops = <double>[];
        for (var i = 0; i < 70; i++) {
          await tester.pump(frame);
          tops.add(tester.getRect(face('SadaPay')).top);
        }
        ways.add(tops);
        await tester.pumpAndSettle();
        expect(screen, findsNothing);
        same(tester.getRect(face('SadaPay')), was);
      }
      for (final other in ways.skip(1)) {
        for (final (i, top) in other.indexed) {
          expect(top, moreOrLessEquals(ways.first[i], epsilon: 8));
        }
      }
    },
  );

  testWidgets('called back before it has arrived, it turns round', (
    tester,
  ) async {
    await open(tester);
    final was = tester.getRect(face('SadaPay'));
    await tester.tap(find.text('SadaPay'));
    for (var i = 0; i < 14; i++) {
      await tester.pump(frame);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    same(tester.getRect(face('SadaPay')), was);
    // And again at once, before the last of it has settled.
    await go(tester, 'SadaPay');
    await tester.pageBack();
    for (var i = 0; i < 34; i++) {
      await tester.pump(frame);
    }
    expect(screen, findsNothing);
    await tester.tap(find.text('SadaPay'));
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('it lands where the wallet has it', () {
    Future<void> lands(WidgetTester tester, String name) async {
      final finger = await pull(tester, by: 5, steps: 30);
      await finger.up(timeStamp: frame * 30);
      final flight = tester.widget<AccountScreen>(screen).flight!;
      // Right up to the end, and with nothing left to put right after it.
      var last = tester.getRect(face(name));
      for (var i = 0; i < 200 && tester.hasRunningAnimations; i++) {
        await tester.pump(frame);
        final now = tester.getRect(face(name));
        expect((now.top - last.top).abs(), lessThan(18));
        last = now;
      }
      await tester.pumpAndSettle();
      same(tester.getRect(face(name)), last);
      same(last, flight.place()!);
      expect(screen, findsNothing);
      expect(tester.takeException(), isNull);
    }

    testWidgets('scrolled, with the savings, and with the cards out', (
      tester,
    ) async {
      await open(tester);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -260),
      );
      await tester.pumpAndSettle();
      var was = tester.getRect(face('Emergency Fund'));
      await go(tester, 'Emergency Fund');
      await lands(tester, 'Emergency Fund');
      same(tester.getRect(face('Emergency Fund')), was);

      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 900),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Take cards out'));
      await tester.pumpAndSettle();
      was = tester.getRect(face('Meezan Current'));
      await go(tester, 'Meezan Current');
      await lands(tester, 'Meezan Current');
      same(tester.getRect(face('Meezan Current')), was);
    });

    testWidgets('with one currency showing', (tester) async {
      await open(
        tester,
        height: 900,
        seed: (ledger) {
          for (final (name, currency) in [
            ('Rupees', 'PKR'),
            ('Dollars', 'USD'),
            ('More dollars', 'USD'),
          ]) {
            ledger.addAccount(
              name: name,
              type: domain.AccountType.bank,
              currency: currency,
              openingBalanceMinor: 100000,
            );
          }
        },
      );
      await tester.tap(find.textContaining('USD').first);
      await tester.pumpAndSettle();
      final was = tester.getRect(face('Dollars'));
      await go(tester, 'Dollars');
      await lands(tester, 'Dollars');
      same(tester.getRect(face('Dollars')), was);
    });

    testWidgets('after its balance has given it another place', (tester) async {
      final model = await open(tester, height: 900);
      final was = tester.getRect(face('SadaPay'));
      await go(tester, 'SadaPay');
      final account = model.accounts.firstWhere((a) => a.name == 'SadaPay');
      await model.setAccountCurrentBalance(
        account.id,
        const MoneyViewData(99900000),
      );
      await tester.pumpAndSettle();
      await lands(tester, 'SadaPay');
      expect(tester.getRect(face('SadaPay')).top, lessThan(was.top - 20));
    });

    testWidgets('and fades where it has no place any more', (tester) async {
      final model = await open(tester, height: 900);
      await go(tester, 'SadaPay');
      final account = model.accounts.firstWhere((a) => a.name == 'SadaPay');
      await model.archiveAccount(account.id);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(face('SadaPay'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('everything may go away while it is flying', (tester) async {
    for (final frames in [5, 40, 60]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await go(tester, 'SadaPay');
      await tester.pageBack();
      for (var i = 0; i < frames; i++) {
        await tester.pump(frame);
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('one tick says that letting go would close it', (tester) async {
    final felt = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        felt.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await open(tester);
    await go(tester, 'Meezan Current');
    felt.clear();
    final finger = await pull(tester, by: 3, steps: 30);
    expect(felt, isEmpty);
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(Offset(0, i.isEven ? 6 : -2));
      await tester.pump(frame);
    }
    expect(felt, ['HapticFeedbackType.selectionClick']);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('less motion fades the page, and a pull still closes it', (
    tester,
  ) async {
    await open(tester, still: true);
    final was = tester.getRect(face('Meezan Current'));
    await tester.tap(find.text('Meezan Current'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    // Nothing flew: the card is whole at the head of its page.
    expect(tester.getRect(head).left, 24);
    var finger = await pull(tester, by: 2, steps: 20);
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up(timeStamp: const Duration(seconds: 1));
    await tester.pump();
    expect(tester.getRect(head).left, 24);
    finger = await pull(tester, by: 5, steps: 30);
    same(tester.getRect(face('Meezan Current')), was);
    await finger.up(timeStamp: frame * 30);
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    same(tester.getRect(face('Meezan Current')), was);
    await go(tester, 'Meezan Current');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
  });

  testWidgets('a screen reader has its ordinary way back', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await go(tester, 'Meezan Current');
    final back = find.byTooltip('Back');
    expect(
      tester
          .getSemantics(back)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    tester.semantics.tap(find.semantics.byLabel('Back'));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    handle.dispose();
  });

  group('a light passes over the snap', () {
    CardPocketState pocket(WidgetTester tester) =>
        tester.state<CardPocketState>(find.byType(CardPocket).first);

    testWidgets('a few times and then never, with nothing run between', (
      tester,
    ) async {
      await open(tester);
      expect(pocket(tester).hinted, 0);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(frame);
      expect(pocket(tester).hinted, 1);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      expect(pocket(tester).hinted, 3);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('until a wallet has been touched, and it is remembered', (
      tester,
    ) async {
      final model = await open(tester);
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(pocket(tester).hinted, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(body: AccountsWallet(viewModel: model)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(pocket(tester).hinted, 0);
    });

    testWidgets('and not at all with less motion', (tester) async {
      await open(tester, still: true);
      await tester.pump(const Duration(minutes: 1));
      expect(pocket(tester).hinted, 0);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('a tap on the leather makes no card again', (tester) async {
    await open(tester);
    final before = tester.widget(face('SadaPay'));
    await tester.tap(leather.first);
    await tester.pump(frame);
    expect(identical(tester.widget(face('SadaPay')), before), isTrue);
    await tester.pumpAndSettle();
  });
}
