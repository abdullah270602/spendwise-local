import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/core/currency.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/accounts/account_mark.dart';
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/accounts/wallet/account_face.dart';
import 'package:spendwise/features/accounts/wallet/accounts_wallet.dart';
import 'package:spendwise/features/accounts/wallet/banknote.dart';
import 'package:spendwise/features/accounts/wallet/card_pocket.dart';
import 'package:spendwise/features/accounts/wallet/card_tint.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/accounts/wallet/wallet_kit.dart';
import 'package:spendwise/widgets/waiting_line.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'support/money.dart';

/// Accounts draws every account as a card in a wallet. A picture has no text
/// to be wrong in, so what it claims is held here.
void main() {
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
            // A Pixel's, not the framework's: less than half as far.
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
    return model;
  }

  CardPocketState pocket(WidgetTester tester) =>
      tester.state<CardPocketState>(find.byType(CardPocket).first);
  Finder card(AccountViewData account) => find.byKey(ValueKey(account.id));

  /// The front of a wallet, which is what opens and closes it.
  final leather = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is WalletFront,
  );
  final takeOut = find.byTooltip(RegExp('^Take cards? out\$'));
  final putBack = find.byTooltip(RegExp('^Put cards? back\$'));

  /// Brings a card up out of the leather, where it can be touched.
  Future<void> reveal(WidgetTester tester, Finder name) async {
    final page = find.byType(SingleChildScrollView);
    final face = find.ancestor(of: name, matching: find.byType(AccountFace));
    await tester.drag(page, const Offset(0, 9000));
    await tester.pumpAndSettle();
    for (var i = 0; i < 60; i++) {
      final box = tester.renderObject(face);
      final at = tester.getCenter(name);
      if (tester
          .hitTestOnBinding(at)
          .path
          .any((entry) => entry.target == box)) {
        return;
      }
      await tester.drag(page, const Offset(0, -80));
      await tester.pumpAndSettle();
    }
    fail('never came up');
  }

  void cards(LocalLedger ledger, int count, {bool saved = false}) {
    for (var i = 0; i < count; i++) {
      ledger.addAccount(
        name: i == 3 ? 'An everyday account with a long name' : 'Account $i',
        type: saved || (i > 3 && i.isEven)
            ? domain.AccountType.savings
            : domain.AccountType.bank,
        accountSuffix: '${4100 + i}',
        openingBalanceMinor: i == 1 ? -210000 : 100000 * i * i * i * i * i,
      );
    }
  }

  for (final ground in Ground.all) {
    for (final text in [1.0, 2.0]) {
      testWidgets('the wallet fits on ${ground.id} at ${text}x', (
        tester,
      ) async {
        for (final count in [1, 2, 6, 12]) {
          await tester.pumpWidget(const SizedBox());
          await open(
            tester,
            ground: ground,
            text: text,
            seed: (ledger) => cards(ledger, count),
          );
          await tester.pumpAndSettle();
          expect(find.text('Account 0'), findsOneWidget);
          if (count > 1) expect(find.text('−2,100'), findsWidgets);
          // Out and in, whichever way round it begins.
          for (var turn = 0; turn < 2; turn++) {
            final was = pocket(tester).out;
            await tester.tap(was == 1 ? putBack : takeOut);
            await tester.pumpAndSettle();
            expect(pocket(tester).out, 1 - was);
          }
          // Closed and open.
          for (final shut in [true, false]) {
            await tester.tap(leather.first);
            await tester.pumpAndSettle();
            expect(pocket(tester).flap, shut ? 0 : 1);
          }
          expect(tester.takeException(), isNull);
        }
      });

      testWidgets('an account page fits on ${ground.id} at ${text}x', (
        tester,
      ) async {
        await open(tester, ground: ground, text: text);
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Meezan Current'));
        await tester.tap(find.text('Meezan Current'));
        await tester.pumpAndSettle();
        for (final setting in [
          'Adjust balance',
          'Edit account',
          'Icon',
          'Notification sources',
          'Remove account',
        ]) {
          await tester.scrollUntilVisible(find.text(setting), 200);
          await tester.pumpAndSettle();
          await tester.tap(find.text(setting));
          await tester.pumpAndSettle();
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('savings are named and totalled above their own pouch', (
    tester,
  ) async {
    await open(tester, height: 900);
    await tester.pumpAndSettle();
    expect(find.text('Available to spend'), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);
    expect(find.byType(CardPocket), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Savings')).dy,
      lessThan(tester.getTopLeft(find.byType(CardPocket).last).dy),
    );
    expect(
      tester.widget<CardPocket>(find.byType(CardPocket).last).savings,
      isTrue,
    );
  });

  testWidgets('savings alone are the answer, and said once', (tester) async {
    await open(
      tester,
      seed: (ledger) {
        cards(ledger, 2, saved: true);
        final cash = ledger.snapshot().accounts.firstWhere(
          (item) => item.type == domain.AccountType.cash,
        );
        ledger.archiveAccount(cash.id);
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Account 0'), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('Available to spend'), findsNothing);
  });

  testWidgets('cash is banknotes at the back, the cards by balance', (
    tester,
  ) async {
    final model = await open(tester);
    await tester.pumpAndSettle();
    final shown = tester
        .widget<CardPocket>(find.byType(CardPocket).first)
        .accounts;
    expect(shown.first.isCash, isTrue);
    final balances = shown.skip(1).map((a) => a.balance.minorUnits).toList();
    expect(balances, [...balances]..sort((a, b) => b.compareTo(a)));
    final notes = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is NotePainter,
    );
    expect(notes, findsOneWidget);
    final cash = model.accounts.firstWhere((a) => a.isCash);
    expect(find.descendant(of: card(cash), matching: notes), findsOneWidget);
    expect(
      find.descendant(of: card(cash), matching: find.text('C')),
      findsNothing,
      reason: 'cash has a mark of its own, not a letter',
    );
  });

  testWidgets('less motion shows the answer at once', (tester) async {
    await open(tester, still: true);
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(takeOut);
    await tester.pump();
    expect(pocket(tester).out, 1);
    // One tap and one frame, either way.
    for (final at in [0.0, 1.0]) {
      await tester.tap(leather.first);
      await tester.pump();
      expect((pocket(tester).flap, pocket(tester).up), (at, at));
      expect(pocket(tester).out, 0);
      expect(tester.hasRunningAnimations, isFalse);
    }
  });

  testWidgets('every account opens with its own card at the head of its page', (
    tester,
  ) async {
    final model = await open(tester);
    await tester.pumpAndSettle();
    for (final account in model.accounts) {
      final name = find
          .descendant(
            of: card(account),
            matching: find.textContaining(account.name),
          )
          .first;
      await reveal(tester, name);
      await tester.tap(name);
      await tester.pumpAndSettle();
      final page = find.byType(AccountScreen);
      expect(tester.widget<AccountScreen>(page).account.id, account.id);
      final face = find.descendant(
        of: page,
        matching: find.byType(AccountFace),
      );
      expect(tester.widget<AccountFace>(face).account.id, account.id);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(name, findsOneWidget, reason: 'the card is back in its place');
    }
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('a dollar charge waits, and is asked about, at ${text}x', (
      tester,
    ) async {
      final model = await open(
        tester,
        text: text,
        seed: (ledger) {
          final id = ledger.addAccount(
            name: 'Card',
            type: domain.AccountType.bank,
            openingBalanceMinor: 5000000,
          );
          ledger.addManualTransaction(
            kind: domain.TransactionKind.expense,
            amountMinor: 2000,
            currency: 'USD',
            occurredAt: DateTime.now(),
            accountId: id,
            description: 'A SHOP',
            categoryId: 'other',
          );
        },
      );
      int held() => model.accounts
          .firstWhere((account) => account.name == 'Card')
          .balance
          .minorUnits;
      await tester.pumpAndSettle();
      expect(held(), 5000000);
      await tester.tap(find.text('Card').first);
      await tester.pumpAndSettle();
      // Under the card, and the sheet is where it was asked.
      final line = find.byType(WaitingLine);
      expect(line, findsOneWidget);
      await tester.ensureVisible(line);
      await tester.tap(line);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '5600');
      await tester.pumpAndSettle();
      final keep = find.textContaining('Count PKR').last;
      await tester.ensureVisible(keep);
      await tester.pumpAndSettle();
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(held(), 4440000);
      expect(model.transactions.single.uncounted, isFalse);
      expect(find.byType(WaitingLine), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the pocket stays in sight however many cards it holds', (
    tester,
  ) async {
    await open(tester, seed: (ledger) => cards(ledger, 12));
    await tester.pumpAndSettle();
    final page = find.byType(SingleChildScrollView);
    // Down past its notch, which is enough to know it by and to touch.
    void seen() => expect(
      tester.getTopLeft(leather.first).dy + 60,
      lessThan(740 - 88),
      reason: 'clear of the bar',
    );
    seen();
    await tester.tap(takeOut);
    await tester.pumpAndSettle();
    seen();
    await tester.drag(page, const Offset(0, -600));
    await tester.pumpAndSettle();
    seen();
    await tester.tapAt(tester.getTopLeft(leather.first) + const Offset(60, 40));
    await tester.pumpAndSettle();
    expect((pocket(tester).out, pocket(tester).flap), (0, 0));
    seen();
  });

  testWidgets('cards on their way out can be turned back', (tester) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(takeOut);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(pocket(tester).out, inExclusiveRange(.1, .9));
    await tester.tap(putBack);
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 0);
  });

  group('the strap', () {
    const frame = Duration(milliseconds: 8);

    /// What was felt, in order.
    List<String> feel(WidgetTester tester) {
      final felt = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            felt.add('${call.arguments}'.split('.').last);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      return felt;
    }

    for (final (width, text) in [(360.0, 1.0), (360.0, 2.0), (411.0, 1.0)]) {
      testWidgets('closes over cards that then say nothing, at $width and '
          '${text}x', (tester) async {
        final handle = tester.ensureSemantics();
        await open(tester, text: text);
        tester.view.physicalSize = Size(width, 740);
        await tester.pumpAndSettle();
        final pack = find.byType(CardPocket).first;
        final before = tester.getSize(pack).height;
        await tester.tap(leather.first);
        await tester.pumpAndSettle();
        expect((pocket(tester).flap, pocket(tester).up), (0, 0));
        expect(tester.getSize(pack).height, lessThan(before - 150));

        final lip = tester.getTopLeft(leather.first).dy;
        final edges = <double>[];
        for (final account in tester.widget<CardPocket>(pack).accounts) {
          // A sliver of it is out, in front of the lining, and its words are
          // not there to be read.
          edges.add(lip - tester.getTopLeft(card(account)).dy);
          final faded = tester.widget<Opacity>(
            find
                .ancestor(
                  of: find.descendant(
                    of: card(account),
                    matching: find.textContaining(account.name),
                  ),
                  matching: find.byType(Opacity),
                )
                .first,
          );
          expect(faded.opacity, 0);
        }
        expect(edges.last, greaterThan(1));
        expect(edges.first, lessThan(WalletCut(width - 48).rim));
        expect(edges, [...edges]..sort((a, b) => b.compareTo(a)));
        expect(find.semantics.byLabel(RegExp('Meezan Current')), findsNothing);

        await tester.tap(leather.first);
        await tester.pumpAndSettle();
        expect(tester.getSize(pack).height, closeTo(before, .5));
        expect(find.semantics.byLabel(RegExp('Meezan Current')), findsOne);
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }

    testWidgets('is off before the cards rise, and they are in before it is '
        'down', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      Future<int> film(bool Function() until) async {
        await tester.tap(leather.first);
        await tester.pump();
        var ms = 0;
        while (tester.hasRunningAnimations) {
          final from = (pocket(tester).flap, pocket(tester).up);
          await tester.pump(frame);
          ms += 8;
          final to = (pocket(tester).flap, pocket(tester).up);
          // Nothing appears somewhere else.
          expect((to.$1 - from.$1).abs(), lessThan(.2));
          expect((to.$2 - from.$2).abs(), lessThan(.2));
          // A strap over the front and cards standing are never both true.
          expect(to.$1 < .7 && to.$2 > .15, isFalse, reason: '$ms ms: $to');
          if (until()) return ms;
        }
        fail('never got there');
      }

      final shut = await film(() => pocket(tester).flap == 0);
      expect(shut, inInclusiveRange(500, 850));
      await tester.pumpAndSettle();
      final opened = await film(() => pocket(tester).up > .97);
      expect(opened, inInclusiveRange(400, 750));
      await tester.pumpAndSettle();
    });

    testWidgets('turns round wherever it is, and nothing jumps', (
      tester,
    ) async {
      await open(tester, height: 860);
      await tester.pumpAndSettle();
      final pack = find.byType(CardPocket).first;
      final first = card(tester.widget<CardPocket>(pack).accounts.first);
      final top = tester.getTopLeft(first).dy;
      final under = find.text('Savings');
      // Called back at every tenth of a second on the way shut.
      for (var wait = 0; wait < 8; wait++) {
        await tester.tap(leather.first);
        await tester.pump();
        for (var i = 0; i < 90; i++) {
          if (i == wait * 12) await tester.tap(leather.first);
          final was = (
            tester.getTopLeft(leather.first).dy,
            tester.getTopLeft(under).dy,
          );
          await tester.pump(frame);
          final now = (
            tester.getTopLeft(leather.first).dy,
            tester.getTopLeft(under).dy,
          );
          expect((now.$1 - was.$1).abs(), lessThan(14));
          expect((now.$2 - was.$2).abs(), lessThan(14));
          expect(
            tester.getTopLeft(first).dy,
            greaterThan(top - 6),
            reason: 'never up over the total',
          );
        }
        await tester.pumpAndSettle();
        expect((pocket(tester).flap, pocket(tester).up), (1, 1));
        expect(tester.getTopLeft(first).dy, closeTo(top, .5));
      }
    });

    /// How much the speed of anything on the screen changes from one frame of a
    /// 120 Hz phone to the next, in points a second. In the film this is after
    /// it is some 125 for a wallet that goes less far. A part that stops dead,
    /// or sets off as if struck, is over a thousand.
    for (final (size, count) in [
      (const Size(411, 923), 11),
      (const Size(360, 740), 11),
      (const Size(360, 740), 3),
    ]) {
      testWidgets('moves without a jolt with $count accounts at ${size.width}', (
        tester,
      ) async {
        await open(
          tester,
          seed: (ledger) {
            // Cash is one of them already.
            for (var i = 1; i < count + 3; i++) {
              ledger.addAccount(
                name: 'Account $i',
                type: i < count
                    ? domain.AccountType.bank
                    : domain.AccountType.savings,
                accountSuffix: '${4100 + i}',
                openingBalanceMinor: 100000 * i,
              );
            }
          },
        );
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final page = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final faces = [
          for (final account
              in tester
                  .widget<CardPocket>(find.byType(CardPocket).first)
                  .accounts)
            card(account),
        ];
        expect(faces, hasLength(count));
        double at(Finder part) => tester.getTopLeft(part).dy;
        List<double> places() => [
          at(leather.first),
          at(leather.last),
          at(find.text('Available to spend')),
          for (final face in faces) at(face),
        ];
        Future<void> tap() => tester.tapAt(
          tester.getTopLeft(leather.first) + const Offset(60, 40),
        );
        Future<void> film(String what, {int turn = -1}) async {
          await tap();
          var was = places();
          var speed = List.filled(was.length, 0.0);
          for (var i = 0; i < 150; i++) {
            if (i == turn) await tap();
            await tester.pump(const Duration(microseconds: 8333));
            final now = places();
            for (var part = 0; part < now.length; part++) {
              final next = (now[part] - was[part]) * 120;
              // The savings, pushed off the foot of the page by cards laid out,
              // have thousands of points to go and nobody to see it.
              final seen = was[part] < size.height || now[part] < size.height;
              expect(
                (next - speed[part]).abs(),
                lessThan(!seen ? double.infinity : (part < 3 ? 300 : 650)),
                reason: '$what, part $part, frame $i',
              );
              speed[part] = next;
            }
            was = now;
          }
          await tester.pumpAndSettle();
        }

        for (final turn in [12, 24, 40, 60]) {
          await film('closing, turned at $turn', turn: turn);
        }
        await film('closing');
        for (final turn in [12, 24, 40, 60]) {
          await film('opening, turned at $turn', turn: turn);
        }
        await film('opening');
        for (final from in [120.0, page.maxScrollExtent]) {
          page.jumpTo(from.clamp(0, page.maxScrollExtent));
          await tester.pumpAndSettle();
          if (at(leather.first) < 0) continue;
          await film('closing from $from');
          await film('opening after it');
        }
        page.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(takeOut);
        await tester.pumpAndSettle();
        await film('closing with the cards out');
        expect((pocket(tester).flap, pocket(tester).out), (0, 0));
      });
    }

    testWidgets('lets a finger have the page, whatever it is doing', (
      tester,
    ) async {
      await open(tester, seed: (ledger) => cards(ledger, 12));
      await tester.pumpAndSettle();
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      page.jumpTo(page.maxScrollExtent);
      await tester.pumpAndSettle();
      final from = page.pixels;
      await tester.tapAt(
        tester.getTopLeft(leather.last) + const Offset(60, 40),
      );
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(frame);
      }
      expect(page.pixels, lessThan(from - 5), reason: 'on its way');
      final finger = await tester.startGesture(const Offset(180, 300));
      // Up the page, past anything the closing wallet will take off its end.
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(const Offset(0, 25));
        await tester.pump(frame);
      }
      final held = page.pixels;
      for (var i = 0; i < 10; i++) {
        await tester.pump(frame);
      }
      expect(page.pixels, closeTo(held, .01));
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('is remembered though the page is left while it moves', (
      tester,
    ) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(leather.first);
      await tester.pump(frame);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(model.viewPreference('wallet_tucked'), 'on');
      expect(model.viewPreference('pouch_closed'), 'off');
    });

    testWidgets('settling is told to nobody, and no card is made again', (
      tester,
    ) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      var told = 0;
      model.addListener(() => told++);
      final before = tester.widgetList(find.byType(AccountFace)).toList();
      expect(before, isNotEmpty);
      for (final (tucked, count) in [('on', 1), ('off', 2)]) {
        await tester.tap(leather.first);
        await tester.pumpAndSettle();
        expect(told, 0, reason: 'nothing outside the wallet draws it');
        expect(model.viewPreference('wallet_tucked'), tucked);
        expect(tester.widgetList(find.byType(AccountFace)).toList(), [
          for (final face in before) same(face),
        ], reason: 'made again on move $count');
      }
    });

    testWidgets('a change elsewhere leaves the cards as they are, and a new '
        'balance does not', (tester) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      Widget face() => tester.widget(find.byType(AccountFace).first);
      final before = face();
      model.setViewPreference('something_else', 'on');
      await tester.pumpAndSettle();
      expect(face(), same(before));
      SpendWiseColors.apply(SpendWisePalette.tide);
      model.setViewPreference('something_else', 'off');
      await tester.pumpAndSettle();
      expect(face(), isNot(same(before)), reason: 'the colours have moved');
      SpendWiseColors.apply(SpendWisePalette.sage);
    });

    testWidgets('is remembered though the app is closed while it moves', (
      tester,
    ) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      await tester.tap(leather.first);
      await tester.pump(frame);
      expect(model.viewPreference('wallet_tucked'), isNot('on'));
      // Closed from the app switcher: this is the last it hears.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(model.viewPreference('wallet_tucked'), 'on');
      expect(model.viewPreference('pouch_closed'), 'off');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(pocket(tester).flap, 0);
    });

    testWidgets('hears every tap, however fast', (tester) async {
      final model = await open(tester);
      await tester.pumpAndSettle();
      for (var taps = 1; taps <= 7; taps++) {
        await tester.tapAt(tester.getCenter(leather.first));
        await tester.pump(const Duration(milliseconds: 45));
      }
      await tester.pumpAndSettle();
      expect((pocket(tester).flap, pocket(tester).up), (0, 0));
      expect(model.viewPreference('wallet_tucked'), 'on');
      expect(find.byType(AccountScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is felt once as it opens and once as it lands', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      final felt = feel(tester);
      await tester.tap(leather.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(felt, isEmpty, reason: 'it has not landed yet');
      await tester.pumpAndSettle();
      expect(felt, ['lightImpact']);
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      expect(felt, ['lightImpact', 'lightImpact']);
      // Called back before it was down, it never landed.
      await tester.tap(leather.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      expect(felt, hasLength(2));
    });

    testWidgets('each wallet has its own, and is left as it was', (
      tester,
    ) async {
      final model = await open(tester, height: 1100);
      await tester.pumpAndSettle();
      List<double> flaps() => [
        for (final state in tester.stateList<CardPocketState>(
          find.byType(CardPocket),
        ))
          state.flap,
      ];
      Future<void> comeBack() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AccountsWallet(viewModel: model)),
          ),
        );
        await tester.pumpAndSettle();
      }

      await tester.tap(leather.last);
      await tester.pumpAndSettle();
      expect(flaps(), [1, 0]);
      await comeBack();
      expect(flaps(), [1, 0]);
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      await tester.tap(leather.last);
      await tester.pumpAndSettle();
      expect(flaps(), [0, 1]);
      await comeBack();
      expect(flaps(), [0, 1]);
    });

    testWidgets('cards left tucked in before there was one are closed', (
      tester,
    ) async {
      await open(
        tester,
        height: 1100,
        seed: (ledger) => ledger
          ..seedDemoData()
          ..setViewPreference('wallet_tucked', 'on'),
      );
      await tester.pumpAndSettle();
      for (final state in tester.stateList<CardPocketState>(
        find.byType(CardPocket),
      )) {
        expect((state.flap, state.up), (0, 0));
      }
      // Opening one does not open the other the next time.
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      expect(pocket(tester).flap, 1);
      final model = tester
          .widget<AccountsWallet>(find.byType(AccountsWallet))
          .viewModel;
      expect(model.uiViewPreference('pouch_closed'), 'on');
    });

    testWidgets('is opened by any part of a closed wallet, and closed by the '
        'leather alone', (tester) async {
      await open(tester, height: 1100);
      await tester.pumpAndSettle();
      final pack = find.byType(CardPocket).first;
      for (final at in [
        const Alignment(0, .1),
        const Alignment(-.8, .6),
        const Alignment(.8, -.8),
        const Alignment(0, -.85),
      ]) {
        await tester.tap(leather.first);
        await tester.pumpAndSettle();
        expect(pocket(tester).flap, 0);
        final box = tester.getRect(pack);
        expect(box.height, greaterThan(150));
        await tester.tapAt(at.withinRect(box));
        await tester.pumpAndSettle();
        expect((pocket(tester).flap, pocket(tester).out), (1, 0));
        expect(find.byType(AccountScreen), findsNothing);
      }
    });

    testWidgets('says how it is, how many are inside, and what a tap does', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        height: 1100,
        seed: (ledger) {
          cards(ledger, 3);
          ledger.addAccount(name: 'Put by', type: domain.AccountType.savings);
        },
      );
      await tester.pumpAndSettle();
      for (final (said, does) in [
        ('open', 'close it'),
        ('closed', 'open it'),
        ('open', 'close it'),
      ]) {
        final node = tester.getSemantics(leather.first);
        expect(node.label, 'Everyday wallet, $said, 4 accounts');
        expect(node.flagsCollection.isButton, isTrue);
        expect(node.hintOverrides?.onTapHint, does);
        expect(
          tester.getSemantics(leather.last).label,
          'Savings wallet, open, 1 account',
        );
        tester.semantics.tap(
          find.semantics.byLabel(RegExp('^Everyday wallet')),
        );
        await tester.pumpAndSettle();
      }
      handle.dispose();
    });

    testWidgets('gives under a finger, and a scroll is not a tap', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      final wide = tester.getRect(leather.first).width;
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final finger = await tester.startGesture(tester.getCenter(leather.first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(leather.first).width, lessThan(wide - 1));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(page.pixels, greaterThan(20));
      expect(pocket(tester).flap, 1);
      expect(tester.getRect(leather.first).width, closeTo(wide, .1));
      // Pulling down on it at the top of the page moves nothing at all.
      page.jumpTo(0);
      await tester.pump();
      await tester.drag(leather.first, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect((pocket(tester).flap, pocket(tester).out), (1, 0));
    });

    testWidgets('comes off on the way to taking the cards out, and closing '
        'puts them back', (tester) async {
      await open(tester, height: 1100);
      await tester.pumpAndSettle();
      for (final one in [leather.last, leather.first]) {
        await tester.tap(one);
        await tester.pumpAndSettle();
      }
      expect(pocket(tester).flap, 0);
      await tester.tap(takeOut);
      await tester.pump();
      while (tester.hasRunningAnimations) {
        await tester.pump(frame);
        expect(pocket(tester).out > .02 && pocket(tester).flap < .9, isFalse);
      }
      expect((pocket(tester).flap, pocket(tester).out), (1, 1));
      await tester.ensureVisible(leather.first);
      await tester.pumpAndSettle();
      await tester.tap(leather.first);
      await tester.pumpAndSettle();
      expect((pocket(tester).flap, pocket(tester).out), (0, 0));
      // The other wallet still has its own out, and the button says so.
      expect(putBack, findsOneWidget);
      await tester.ensureVisible(putBack);
      await tester.pumpAndSettle();
      await tester.tap(putBack);
      await tester.pumpAndSettle();
      expect(takeOut, findsOneWidget);
      expect(pocket(tester).flap, 0, reason: 'putting back opens nothing');
    });
  });

  group('a hand on the wallet', () {
    testWidgets('goes through the cards without turning or opening one', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final rest = (top('Meezan Current'), top('SadaPay'));
      final start = tester.getCenter(find.text('Meezan Current'));
      final finger = await tester.startGesture(start);
      await finger.moveBy(
        const Offset(0, 20),
        timeStamp: const Duration(milliseconds: 200),
      );
      final seen = <int?>{};
      for (var i = 0; i < 24; i++) {
        await finger.moveBy(const Offset(0, 5));
        await tester.pump(const Duration(milliseconds: 16));
        seen.add(pocket(tester).under);
      }
      expect(seen.length, greaterThan(1), reason: 'one card after another');
      expect(page.pixels, 0, reason: 'the page is not being scrolled');
      expect(top('Meezan Current'), lessThan(rest.$1 - 3));
      await finger.up();
      await tester.pumpAndSettle();
      expect(pocket(tester).under, isNull);
      expect(top('Meezan Current'), closeTo(rest.$1, .1));
      expect(top('SadaPay'), closeTo(rest.$2, .1));
      expect(find.byType(AccountScreen), findsNothing);
    });

    for (final (way, name) in [(1.0, 'Meezan Current'), (-1.0, 'SadaPay')]) {
      testWidgets('goes through them slowly, ${way > 0 ? 'down' : 'up'}', (
        tester,
      ) async {
        await open(tester);
        await tester.pumpAndSettle();
        final page = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final finger = await tester.startGesture(
          tester.getCenter(find.text(name)),
        );
        final seen = <int?>{};
        // Never still, and slower than anybody scrolls.
        for (var i = 1; i <= 60; i++) {
          await finger.moveBy(
            Offset(0, way * 1.7),
            timeStamp: Duration(milliseconds: 16 * i),
          );
          await tester.pump(const Duration(milliseconds: 16));
          seen.add(pocket(tester).under);
        }
        expect(page.pixels, 0);
        expect(seen.length, greaterThan(1));
        await finger.up();
        await tester.pumpAndSettle();
        expect(find.byType(AccountScreen), findsNothing);
      });
    }

    testWidgets('still scrolls with a flick', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(page.maxScrollExtent, greaterThan(20));
      await tester.fling(
        find.text('Meezan Current'),
        const Offset(0, -200),
        2400,
      );
      await tester.pumpAndSettle();
      expect(page.pixels, greaterThan(20));
    });

    testWidgets('and with less motion moves nothing under it', (tester) async {
      await open(tester, still: true);
      await tester.pump();
      final finger = await tester.startGesture(
        tester.getCenter(find.text('Meezan Current')),
      );
      await tester.pump();
      expect(pocket(tester).under, isNull);
      await finger.cancel();
    });
  });

  testWidgets('the pouch follows the wallet above it', (tester) async {
    await open(tester, height: 860);
    await tester.pumpAndSettle();
    double lip() =>
        tester.getTopLeft(leather.last).dy -
        tester.getTopLeft(find.byType(CardPocket).last).dy;
    final before = lip();
    await tester.tap(takeOut);
    await tester.pumpAndSettle();
    await tester.tap(putBack);
    await tester.pumpAndSettle();
    expect(lip(), closeTo(before, .5));
  });

  testWidgets('a wallet of one card opens as any other does', (tester) async {
    await open(
      tester,
      height: 900,
      seed: (ledger) {
        cards(ledger, 1);
        final cash = ledger.snapshot().accounts.firstWhere(
          (item) => item.type == domain.AccountType.cash,
        );
        ledger.archiveAccount(cash.id);
      },
    );
    await tester.pumpAndSettle();
    expect((pocket(tester).out, pocket(tester).up), (0, 1));
    expect(find.byTooltip('Take card out'), findsOneWidget);
    await tester.tap(leather);
    await tester.pumpAndSettle();
    await tester.tap(leather);
    await tester.pumpAndSettle();
    expect((pocket(tester).out, pocket(tester).up), (0, 1));
    await tester.tap(find.text('Account 0'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountScreen), findsOneWidget);
  });

  testWidgets('larger type makes room for itself while the pocket is up', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    final before = tester.getSize(find.byType(CardPocket).first).height;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(CardPocket).first).height,
      greaterThan(before),
    );
  });

  testWidgets('a card is one button that says its name and balance', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, seed: (ledger) => cards(ledger, 2));
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.text('Account 1'));
    expect(node.label, contains('−2,100'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(
      tester.getSize(find.byType(CardPocket).first).height,
      greaterThan(3 * 48),
    );
    handle.dispose();
  });

  testWidgets('two accounts of one name are told apart by their digits', (
    tester,
  ) async {
    await open(
      tester,
      seed: (ledger) {
        for (final suffix in ['4100', '7300']) {
          ledger.addAccount(
            name: 'Northbank',
            type: domain.AccountType.bank,
            accountSuffix: suffix,
          );
        }
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Northbank  ··4100'), findsOneWidget);
    expect(find.text('Northbank  ··7300'), findsOneWidget);
  });

  testWidgets('an entry opens from its account, and only a few are shown', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Meezan Current'));
    await tester.tap(find.text('Meezan Current'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('All '), 200);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Al-Fatah'), findsOneWidget);
    expect(find.text('K-Electric bill'), findsNothing, reason: 'only a few');
    await tester.tap(find.textContaining('All '));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('K-Electric bill'), 200);
    await tester.tap(find.text('K-Electric bill'));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
  });

  testWidgets('removing an account closes its page and can be undone', (
    tester,
  ) async {
    final model = await open(tester, height: 1700);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SadaPay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove account').last);
    await tester.pumpAndSettle();

    expect(model.accounts.map((a) => a.name), isNot(contains('SadaPay')));
    expect(find.text('Recent'), findsNothing, reason: 'the page has closed');
    // Both ways back: the undo now, and the line that is there tomorrow.
    expect(find.text('Restore'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.accounts.map((a) => a.name), contains('SadaPay'));
    expect(find.text('SadaPay'), findsOneWidget);
  });

  testWidgets('money held for somebody comes off, and the screen says so', (
    tester,
  ) async {
    final model = await open(
      tester,
      height: 1600,
      seed: (ledger) {
        final bank = ledger.addAccount(
          name: 'Everyday',
          type: domain.AccountType.bank,
          accountSuffix: '4821',
        );
        ledger.addManualTransaction(
          kind: domain.TransactionKind.income,
          amountMinor: 5000000,
          occurredAt: DateTime.now(),
          accountId: bank,
          description: 'From Bilal',
        );
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('50,000'), findsNWidgets(2));

    await model.openDebt(
      transactionId: model.transactions.single.id,
      kind: DebtKind.holding,
      counterparty: 'Bilal',
    );
    await tester.pumpAndSettle();
    expect(find.text('0'), findsWidgets);
    expect(find.text('Without 50,000 held for someone else'), findsOneWidget);
    expect(find.text('Holding for someone'), findsOneWidget);
  });

  testWidgets('a mark is the same circle at any size', (tester) async {
    const cash = AccountViewData(
      id: 'cash',
      name: 'Cash',
      type: 'cash',
      balance: MoneyViewData(0),
    );
    for (final size in [16.0, 25.0, 40.0]) {
      await tester.pumpWidget(Center(child: AccountLetter(cash, size: size)));
      expect(tester.getSize(find.byType(AccountLetter)), Size.square(size));
    }
  });

  test('a balance not in the home currency says so', () {
    const account = AccountViewData(
      id: 'usd',
      name: 'Travel',
      type: 'bank',
      currency: 'USD',
      balance: MoneyViewData(120000, currency: 'USD'),
    );
    String said(int minor, String home) => faceBalance(
      account,
      minor,
      home,
      style: SpendWiseType.figure.copyWith(color: walletInk),
    ).toPlainText();
    expect(said(120000, 'PKR'), joined('USD 1,200'));
    expect(said(-120000, 'PKR'), joined('−USD 1,200'));
    expect(said(120000, 'USD'), '1,200');
    // The code is small and quiet, in the face that carries words.
    final code = faceBalance(
      account,
      120000,
      'PKR',
      style: SpendWiseType.figure.copyWith(color: walletInk),
    ).children!.cast<TextSpan>().firstWhere((s) => s.text!.startsWith('USD'));
    expect(code.style!.fontFamily, SpendWiseType.sans);
    expect(
      code.style!.fontSize,
      lessThan(SpendWiseType.figure.fontSize! * .75),
    );
  });

  test('a yellow bank is not olive, and red with yellow is red', () {
    Uint8List pixels(List<(int, List<int>)> parts) => Uint8List.fromList([
      for (final (count, rgb) in parts)
        for (var i = 0; i < count; i++) ...[...rgb, 255],
    ]);
    const yellow = [255, 210, 0], red = [217, 35, 46], black = [17, 17, 17];
    double hue(Uint8List icon) =>
        HSLColor.fromColor(cardColor(dominant(icon)!)).hue;
    expect(
      hue(pixels([(78, yellow), (22, red)])),
      anyOf(lessThan(12), greaterThan(345)),
    );
    expect(hue(pixels([(78, yellow), (22, black)])), inInclusiveRange(20, 33));
  });

  test('the notes of three currencies are told apart in every palette', () {
    double apart(Color a, Color b) =>
        (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
    for (final palette in SpendWisePalette.all) {
      SpendWiseColors.apply(palette);
      for (final (a, b) in [('PKR', 'USD'), ('PKR', 'SAR'), ('USD', 'SAR')]) {
        for (final colour in [noteTone, noteDisc]) {
          expect(
            apart(colour(a), colour(b)),
            greaterThan(.15),
            reason: '${palette.id} $a $b',
          );
        }
      }
    }
    SpendWiseColors.apply(SpendWisePalette.sage);
  });

  test('the two leathers are told apart, and stand off the ground', () {
    for (final ground in Ground.all) {
      ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark;
      final cream = HSLColor.fromColor(walletLeather);
      final savings = HSLColor.fromColor(savingsLeather);
      expect(cream.lightness - savings.lightness, greaterThan(.15));
      expect(contrastRatio(savingsLeather, ground.bg), greaterThan(2));
      if (!ground.isLight) {
        expect(contrastRatio(walletLeather, ground.bg), greaterThan(3));
      }
    }
    SpendWiseTheme.dark;
  });

  test('any leather that can be chosen stands off the ground', () {
    for (final ground in Ground.all) {
      ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark;
      for (final leather in Leather.values) {
        // Cream on paper is told by its edge and its shadow instead.
        if (ground.isLight && leather == Leather.cream) continue;
        expect(
          contrastRatio(leather.color, ground.bg),
          greaterThan(2),
          reason: '${ground.id} ${leather.name}',
        );
      }
    }
    SpendWiseTheme.dark;
  });

  test('ink reads on every card, disc and note', () {
    for (final ground in Ground.all) {
      ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark;
      for (var hue = 0.0; hue < 360; hue += 15) {
        final card = cardColor(HSVColor.fromAHSV(1, hue, .9, .9).toColor());
        expect(
          contrastRatio(
            Ground.graphite.fg,
            Color.lerp(card, Colors.white, .13)!,
          ),
          greaterThan(4.5),
          reason: '${ground.id} $hue',
        );
      }
      for (final palette in SpendWisePalette.all) {
        SpendWiseColors.apply(palette);
        for (final tone in palette.ramp) {
          // A letter is large and bold for its disc, so 3:1 is its floor.
          final disc = cardColor(tone, depth: .17);
          expect(
            contrastRatio(Colors.white, Color.lerp(disc, Colors.white, .1)!),
            greaterThan(3),
          );
        }
        for (final currency in ledgerCurrencies) {
          for (final ink in [
            noteInk(currency),
            noteInkDim(currency),
            noteGone,
          ]) {
            expect(
              contrastRatio(ink, notePaper(currency)),
              greaterThan(4.5),
              reason: '${ground.id} ${palette.id} $currency',
            );
          }
        }
      }
      SpendWiseColors.apply(SpendWisePalette.sage);
    }
    SpendWiseTheme.dark;
  });
}
