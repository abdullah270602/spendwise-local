import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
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

  /// Brings a card up out of the leather, where it can be touched.
  Future<void> reveal(WidgetTester tester, Finder name) async {
    final page = find.byType(SingleChildScrollView);
    final face = find.ancestor(of: name, matching: find.byType(AccountFace));
    await tester.drag(page, const Offset(0, 9000));
    await tester.pumpAndSettle();
    for (var i = 0; i < 60; i++) {
      final box = tester.renderObject(face);
      final at = tester.getTopLeft(face) + const Offset(60, 24);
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
            await tester.tap(
              find.textContaining(was == 1 ? ' back' : ' out').first,
            );
            await tester.pumpAndSettle();
            expect(pocket(tester).out, 1 - was);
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
    await tester.tap(find.text('Take cards out').first);
    await tester.pump();
    expect(pocket(tester).out, 1);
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
    void seen(String words) => expect(
      tester.getRect(find.text(words).first).bottom,
      lessThan(740 - 88),
      reason: 'clear of the bar',
    );
    seen('Take cards out');
    await tester.tap(find.text('Take cards out').first);
    await tester.pumpAndSettle();
    seen('Put cards back');
    await tester.drag(page, const Offset(0, -600));
    await tester.pumpAndSettle();
    seen('Put cards back');

    await tester.tap(find.text('Put cards back').first);
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 0);
    seen('Take cards out');
  });

  testWidgets('the cards can be turned back half way, and pulled by hand', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take cards out').first);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(pocket(tester).out, inExclusiveRange(.1, .9));
    await tester.tap(find.text('Put cards back').first);
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 0);

    await tester.drag(find.text('Take cards out').first, const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 1);
  });

  group('a hand on the wallet', () {
    for (final text in [1.0, 2.0]) {
      testWidgets('tucks the cards down to edges that say nothing, at $text', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final model = await open(tester, text: text);
        await tester.pumpAndSettle();
        final pack = find.byType(CardPocket).first;
        final before = tester.getSize(pack).height;
        await tester.tap(find.byTooltip('Tuck cards in'));
        await tester.pumpAndSettle();
        expect(pocket(tester).tuck, 1);
        expect(tester.getSize(pack).height, lessThan(before - 150));

        final shown = tester.widget<CardPocket>(pack).accounts;
        for (final (i, account) in shown.indexed) {
          // Its edge is there, and its words are not.
          final front = i + 1 < shown.length
              ? tester.getTopLeft(card(shown[i + 1])).dy
              : tester.getTopLeft(find.text('Show cards').first).dy;
          expect(front - tester.getTopLeft(card(account)).dy, greaterThan(8));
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
        expect(find.semantics.byLabel(RegExp('Meezan Current')), findsNothing);

        // Somewhere else and back.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AccountsWallet(viewModel: model)),
          ),
        );
        await tester.pumpAndSettle();
        expect(pocket(tester).tuck, 1);
        await tester.tap(find.byTooltip('Show cards'));
        await tester.pumpAndSettle();
        expect(tester.getSize(pack).height, closeTo(before, .5));
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }

    testWidgets('brings them back by the edges or by the leather', (
      tester,
    ) async {
      await open(tester);
      await tester.pumpAndSettle();
      final edges = tester.getTopLeft(find.byType(CardPocket).first);
      for (final touch in [
        () => tester.tapAt(edges + const Offset(80, 24)),
        () => tester.tap(find.text('Show cards').first),
      ]) {
        await tester.tap(find.byTooltip('Tuck cards in'));
        await tester.pumpAndSettle();
        expect(pocket(tester).tuck, 1);
        await touch();
        await tester.pumpAndSettle();
        expect((pocket(tester).tuck, pocket(tester).out), (0, 0));
        expect(find.byType(AccountScreen), findsNothing);
      }
      // From laid out whole, and turned back half way.
      await tester.tap(find.text('Take cards out').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tuck cards in'));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Show cards'));
      await tester.pumpAndSettle();
      expect((pocket(tester).tuck, pocket(tester).out), (0, 0));
    });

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
      await tester.tap(find.byTooltip('Tuck cards in'));
      await tester.pump();
      expect(pocket(tester).tuck, 1);
    });
  });

  testWidgets('the pouch follows the wallet above it', (tester) async {
    await open(tester, height: 860);
    await tester.pumpAndSettle();
    double lip() =>
        tester.getTopLeft(find.text('Take cards out').last).dy -
        tester.getTopLeft(find.byType(CardPocket).last).dy;
    final before = lip();
    await tester.tap(find.text('Take cards out').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Put cards back').first);
    await tester.pumpAndSettle();
    expect(lip(), closeTo(before, .5));
  });

  testWidgets('one card is out from the start, and many are not', (
    tester,
  ) async {
    await open(tester, height: 900, seed: (ledger) => cards(ledger, 1));
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 1);
    expect(find.text('Put cards back'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, height: 900, seed: (ledger) => cards(ledger, 4));
    await tester.pumpAndSettle();
    expect(pocket(tester).out, 0);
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

  test('ink reads on every card, disc, note and leather', () {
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
        for (final leather in [walletLeather, savingsLeather]) {
          expect(contrastRatio(walletInk, leather), greaterThan(4.5));
        }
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
