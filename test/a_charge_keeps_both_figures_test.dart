import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/ledger_exporter.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';

/// Twenty dollars on a rupee card is two figures: what was charged and what it
/// cost. Saying the second used to erase the first, and there are four ways to
/// count that money twice while saying it.
void main() {
  const usd20 = Money(minorUnits: 2000, currency: 'USD');
  const cost = Money(minorUnits: 560000);

  ({LocalLedger ledger, String card, String wallet}) book() {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    ledger.setViewPreference('home_currency', 'PKR');
    ledger.rememberAndroidSources([
      for (final name in ['north', 'wallet'])
        {'packageName': 'com.example.$name', 'label': name, 'configured': true},
    ]);
    String source(String name) => ledger
        .sources()
        .firstWhere((it) => it.packageName == 'com.example.$name')
        .id;
    final card = ledger.addAccount(
      name: 'Northbank',
      type: AccountType.bank,
      accountSuffix: '9001',
      openingBalanceMinor: 10000000,
      sourceIds: [source('north')],
    );
    final wallet = ledger.addAccount(
      name: 'Wallet',
      type: AccountType.wallet,
      currency: 'USD',
      accountSuffix: '9002',
      openingBalanceMinor: 100000,
      sourceIds: [source('wallet')],
    );
    ledger.setOwnNames(['Sample Owner']);
    return (ledger: ledger, card: card, wallet: wallet);
  }

  final day = DateTime(2026, 11, 10, 12);

  void alert(
    LocalLedger ledger,
    String app,
    String text,
    DateTime at, {
    String again = '',
  }) => ledger.ingestNotification({
    'notificationKey': '$app-$at-$text$again',
    'snapshotHash': '$app-$at-$text$again',
    'packageName': 'com.example.$app',
    'postedAt': at.millisecondsSinceEpoch,
    'title': app,
    'text': text,
  });

  const charged = 'You spent USD 20.00 at A SHOP with your card xxx9001.';

  /// The charge as the bank reports it.
  String chargeOn(LocalLedger ledger) {
    alert(ledger, 'north', charged, day);
    return ledger.snapshot().transactions.single.id;
  }

  CanonicalTransaction find(LocalLedger ledger, String id) =>
      ledger.snapshot().transactions.firstWhere((item) => item.id == id);

  String adjust(LocalLedger ledger, String account, int by, DateTime at) =>
      ledger.addManualTransaction(
        kind: by < 0 ? TransactionKind.expense : TransactionKind.income,
        amountMinor: by.abs(),
        occurredAt: at,
        accountId: account,
        description: 'Balance adjustment',
        categoryId: 'balance-adjustment',
      );

  test('the cost moves the account and the charge stays beside it', () {
    final (:ledger, :card, wallet: _) = book();
    final id = chargeOn(ledger);
    expect(ledger.snapshot().uncountedIds, {id});

    ledger.priceTransaction(id, cost);
    final now = ledger.snapshot();
    final entry = find(ledger, id);
    expect((entry.amount, entry.other), (cost, usd20));
    expect(entry.locked, isTrue);
    expect(now.accountBalanceMinor(card), 10000000 - 560000);
    expect(now.uncountedIds, isEmpty);
    expect(now.accountRunningBalances()[id], {card: 9440000});

    // Said again, it replaces the cost and not the charge.
    ledger.priceTransaction(id, const Money(minorUnits: 571200));
    expect(find(ledger, id).amount.minorUnits, 571200);
    expect(find(ledger, id).other, usd20);
  });

  test('the same alert again changes nothing', () {
    final (:ledger, :card, wallet: _) = book();
    final id = chargeOn(ledger);
    ledger.priceTransaction(id, cost);
    alert(ledger, 'north', charged, day);
    alert(ledger, 'north', 'PKR 900.00 debited at B SHOP A/C xxx9001', day);
    ledger.reconcilePendingEvidence();
    final now = ledger.snapshot();
    expect(now.transactions, hasLength(2));
    expect((find(ledger, id).amount, find(ledger, id).other), (cost, usd20));
    expect(now.accountBalanceMinor(card), 10000000 - 560000 - 90000);
  });

  test('undo puts back the figure and the lock it had', () {
    final (:ledger, :card, wallet: _) = book();
    final id = chargeOn(ledger);
    expect(find(ledger, id).locked, isFalse);
    final undo = ledger.priceTransaction(id, cost);
    undo();
    final entry = find(ledger, id);
    expect((entry.amount, entry.other, entry.locked), (usd20, null, false));
    expect(ledger.snapshot().accountBalanceMinor(card), 10000000);

    // And one that had been locked goes back to being locked.
    ledger.confirmTransaction(id);
    ledger.priceTransaction(id, cost)();
    expect(find(ledger, id).locked, isTrue);

    ledger.priceTransaction(id, cost);
    expect(find(ledger, id).amount, cost, reason: 'and it can be said again');
  });

  test('a deleted answered charge stays deleted when its alert returns', () {
    final (:ledger, card: _, wallet: _) = book();
    final id = chargeOn(ledger);
    ledger.priceTransaction(id, cost);
    ledger.deleteTransaction(id);
    // Captured again under another key, so it has another id.
    alert(ledger, 'north', charged, day, again: ' again');
    expect(ledger.snapshot().transactions, isEmpty);

    ledger.restoreTransaction(id);
    expect(ledger.snapshot().transactions.single.amount, cost);
  });

  group('a cost already in the balance', () {
    test('is only offered when the balance was corrected afterwards', () {
      final (:ledger, :card, wallet: _) = book();
      final id = chargeOn(ledger);
      adjust(ledger, card, -100, day.subtract(const Duration(days: 1)));
      expect(ledger.previewCost(id, cost).hasCorrection, isFalse);
      expect(
        () => ledger.priceTransaction(id, cost, alreadyInBalance: true),
        throwsStateError,
      );
      adjust(ledger, card, -558000, day.add(const Duration(days: 2)));
      final preview = ledger.previewCost(id, cost);
      expect(preview.hasCorrection, isTrue);
      expect(preview.balances.single.beforeMinor, 10000000 - 558100);
      expect(preview.balances.single.afterMinor, 10000000 - 558100 - 560000);
    });

    for (final (by, left) in [
      (-900000, -340000), // it held the cost and something else
      (-560000, 0), // it was the cost
      (-300000, 260000), // smaller than the cost, so it turns round
      (50000, 610000), // money in, so more of it
    ]) {
      test('comes out of a correction of $by, leaving $left', () {
        final (:ledger, :card, wallet: _) = book();
        final id = chargeOn(ledger);
        final fix = adjust(ledger, card, by, day.add(const Duration(days: 2)));
        // A later one is about something else.
        adjust(ledger, card, -77, day.add(const Duration(days: 9)));
        final before = ledger.snapshot().accountBalanceMinor(card);

        final undo = ledger.priceTransaction(id, cost, alreadyInBalance: true);
        final now = ledger.snapshot();
        expect(now.accountBalanceMinor(card), before);
        expect(find(ledger, id).amount, cost);
        final entry = now.transactions
            .where((item) => item.id == fix)
            .firstOrNull;
        expect(entry == null ? 0 : now.effectOn(entry, card), left);

        undo();
        final back = ledger.snapshot();
        expect(back.accountBalanceMinor(card), before);
        expect(back.effectOn(find(ledger, fix), card), by);
        expect(find(ledger, id).amount, usd20);
      });
    }
  });

  group('the same purchase reported twice', () {
    test('is found by its exact amount within thirty five days', () {
      final (:ledger, :card, wallet: _) = book();
      final id = chargeOn(ledger);
      String spend(int minor, int days) => ledger.addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: minor,
        occurredAt: day.add(Duration(days: days)),
        accountId: card,
        description: 'Card settlement',
        categoryId: 'other',
      );
      spend(560001, 3);
      spend(560000, 36);
      spend(560000, -2);
      expect(ledger.previewCost(id, cost).matchIds, isEmpty);
      final match = spend(560000, 35);
      expect(ledger.previewCost(id, cost).matchIds, [match]);
      // Newest first, and never more than somebody can choose between.
      final more = [for (var day = 1; day <= 3; day++) spend(560000, day)];
      expect(ledger.previewCost(id, cost).matchIds, [match, more[2], more[1]]);
    });

    test('and is joined even after a guess was given for it', () {
      final (:ledger, :card, wallet: _) = book();
      final id = chargeOn(ledger);
      ledger.priceTransaction(id, const Money(minorUnits: 550000));
      final bank = ledger.addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: 560000,
        occurredAt: day.add(const Duration(days: 1)),
        accountId: card,
        description: 'Card settlement',
        categoryId: 'other',
      );
      expect(ledger.previewCost(id, cost).matchIds, [bank]);
      final undo = ledger.joinTransactions(id, bank);
      final entry = ledger.snapshot().transactions.single;
      expect((entry.id, entry.amount, entry.other), (bank, cost, usd20));
      expect(ledger.snapshot().accountBalanceMinor(card), 9440000);
      undo();
      expect(ledger.snapshot().transactions, hasLength(2));
      expect(find(ledger, id).amount, const Money(minorUnits: 550000));
    });

    test('and becomes one entry that neither alert can undo', () {
      final (:ledger, :card, wallet: _) = book();
      final id = chargeOn(ledger);
      const settled = 'PKR 5,600.00 debited at A SHOP A/C xxx9001';
      final later = day.add(const Duration(days: 3));
      alert(ledger, 'north', settled, later);
      final bank = ledger.previewCost(id, cost).matchIds.single;

      final undo = ledger.joinTransactions(id, bank);
      void one() {
        final entry = ledger.snapshot().transactions.single;
        expect(entry.id, bank);
        expect((entry.amount, entry.other), (cost, usd20));
        expect(entry.evidenceIds, hasLength(2));
        expect(ledger.snapshot().accountBalanceMinor(card), 9440000);
      }

      one();
      ledger.reconcilePendingEvidence();
      one();
      alert(ledger, 'north', charged, day, again: ' again');
      expect(ledger.snapshot().transactions, hasLength(1));

      undo();
      expect(ledger.snapshot().transactions, hasLength(2));
      expect(find(ledger, id).evidenceIds, hasLength(1));
      expect(find(ledger, bank).locked, isFalse);
      ledger.reconcilePendingEvidence();
      expect(find(ledger, id).amount, usd20);
    });
  });

  group('a move between two currencies', () {
    const sent = 'USD 500.00 sent to SAMPLE OWNER from your A/C xxx9002';
    const landed =
        'PKR 137,500.00 received from SAMPLE OWNER in your A/C xxx9001';

    test('holds what left and what arrived, and each account its own', () {
      final (:ledger, :card, :wallet) = book();
      final id = ledger.addManualTransaction(
        kind: TransactionKind.transfer,
        amountMinor: 50000,
        occurredAt: day,
        fromAccountId: wallet,
        toAccountId: card,
      );
      expect(find(ledger, id).amount.currency, 'USD');
      expect(ledger.snapshot().asks(find(ledger, id)), 'PKR');
      ledger.priceTransaction(id, const Money(minorUnits: 13750000));
      final now = ledger.snapshot();
      expect(now.accountBalanceMinor(wallet), 50000);
      expect(now.accountBalanceMinor(card), 23750000);
      expect(now.uncountedIds, isEmpty);
      for (final account in now.accounts) {
        expect(
          now.accountRunningBalances()[id]![account.id],
          now.accountBalanceMinor(account.id),
        );
      }
    });

    test('is written with what left first, whichever was said first', () {
      final (:ledger, :card, :wallet) = book();
      final id = ledger.addManualTransaction(
        kind: TransactionKind.transfer,
        amountMinor: 10000,
        currency: 'USD',
        occurredAt: day,
        fromAccountId: card,
        toAccountId: wallet,
      );
      ledger.priceTransaction(id, const Money(minorUnits: 2800000));
      final entry = find(ledger, id);
      expect(entry.amount, const Money(minorUnits: 2800000));
      expect(entry.other, const Money(minorUnits: 10000, currency: 'USD'));
    });

    test('takes in the second bank when it writes late', () {
      final (:ledger, :card, :wallet) = book();
      alert(ledger, 'wallet', sent, day);
      final id = ledger.snapshot().transactions.single.id;
      ledger.updateTransaction(
        id: id,
        kind: TransactionKind.transfer,
        description: 'To my bank',
        occurredAt: day,
        amountMinor: 50000,
        currency: 'USD',
        fromAccountId: wallet,
        toAccountId: card,
      );
      ledger.priceTransaction(id, const Money(minorUnits: 13750000));
      alert(ledger, 'north', landed, day.add(const Duration(hours: 5)));
      final now = ledger.snapshot();
      expect(now.transactions.single.id, id);
      expect(now.transactions.single.evidenceIds, hasLength(2));
      expect(now.accountBalanceMinor(card), 23750000);
    });

    test('finds the income that already arrived, and joins it', () {
      final (:ledger, :card, :wallet) = book();
      final id = ledger.addManualTransaction(
        kind: TransactionKind.transfer,
        amountMinor: 50000,
        occurredAt: day,
        fromAccountId: wallet,
        toAccountId: card,
      );
      final income = ledger.addManualTransaction(
        kind: TransactionKind.income,
        amountMinor: 13750000,
        occurredAt: day.add(const Duration(days: 2)),
        accountId: card,
      );
      const arrived = Money(minorUnits: 13750000);
      expect(ledger.previewCost(id, arrived).matchIds, [income]);
      ledger.joinTransactions(id, income);
      final now = ledger.snapshot();
      expect(now.transactions.single.id, id);
      expect(now.accountBalanceMinor(card), 23750000);
      expect(now.accountBalanceMinor(wallet), 50000);
    });

    test('is made of two alerts by hand, and stays one', () {
      final (:ledger, :card, :wallet) = book();
      alert(ledger, 'wallet', sent, day);
      alert(ledger, 'north', landed, day.add(const Duration(hours: 1)));
      final [into, out] = ledger.snapshot().transactions;
      final undo = ledger.joinTransactions(into.id, out.id);
      void one() {
        final now = ledger.snapshot();
        final entry = now.transactions.single;
        expect(entry.kind, TransactionKind.transfer);
        expect((entry.fromAccountId, entry.toAccountId), (wallet, card));
        expect(entry.amount.currency, 'USD');
        expect(entry.other!.minorUnits, 13750000);
        expect(now.accountBalanceMinor(card), 23750000);
        expect(now.accountBalanceMinor(wallet), 50000);
      }

      one();
      ledger.reconcilePendingEvidence();
      one();
      undo();
      expect(ledger.snapshot().transactions.map((item) => item.kind), [
        into.kind,
        out.kind,
      ]);
    });
  });

  test('two entries that are not the same money are refused', () {
    final (:ledger, :card, :wallet) = book();
    String add(TransactionKind kind, int minor, String account) =>
        ledger.addManualTransaction(
          kind: kind,
          amountMinor: minor,
          occurredAt: day,
          accountId: account,
        );
    final rupees = add(TransactionKind.expense, 100, card);
    final more = add(TransactionKind.income, 100, card);
    final dollars = add(TransactionKind.expense, 100, wallet);
    for (final (a, b) in [
      (rupees, more),
      (rupees, dollars),
      (rupees, rupees),
    ]) {
      expect(() => ledger.joinTransactions(a, b), throwsFormatException);
    }
    expect(ledger.snapshot().transactions, hasLength(3));
  });

  group('an account in the wrong currency', () {
    test('can be put right when every entry has a figure in the new one', () {
      final (:ledger, card: _, wallet: _) = book();
      final wrong = ledger.addAccount(
        name: 'Pay wallet',
        type: AccountType.wallet,
        openingBalanceMinor: 12345,
      );
      final waiting = ledger.addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: 2000,
        currency: 'USD',
        occurredAt: day,
        accountId: wrong,
      );
      final priced = ledger.addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: 1000,
        currency: 'USD',
        occurredAt: day,
        accountId: wrong,
      );
      ledger.priceTransaction(priced, const Money(minorUnits: 280000));
      expect(ledger.entriesWithout(wrong, 'USD'), 0);
      ledger.changeAccountCurrency(
        id: wrong,
        currency: 'USD',
        balanceMinor: 45000,
      );
      final now = ledger.snapshot();
      expect(now.accountBalanceMinor(wrong), 45000);
      expect(now.uncountedIds, isEmpty);
      expect(find(ledger, waiting).amount.minorUnits, 2000);
      expect(find(ledger, priced).amount.currency, 'USD');
      expect(find(ledger, priced).other, const Money(minorUnits: 280000));
      expect(now.homeCurrency, 'PKR');
    });

    test('and is refused otherwise, saying how many stand in the way', () {
      final (:ledger, :card, wallet: _) = book();
      for (var i = 1; i < 4; i++) {
        ledger.addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: i * 100,
          occurredAt: day,
          accountId: card,
        );
      }
      expect(
        () => ledger.changeAccountCurrency(
          id: card,
          currency: 'USD',
          balanceMinor: 1,
        ),
        throwsA(
          isA<FormatException>().having(
            (it) => it.message,
            'message',
            startsWith('3 entries have no USD figure'),
          ),
        ),
      );
      expect(ledger.snapshot().accountBalanceMinor(card), 10000000 - 600);
    });
  });

  test('an answered charge follows the account it is moved to', () {
    final (:ledger, card: _, :wallet) = book();
    final id = chargeOn(ledger);
    ledger.priceTransaction(id, cost);
    ledger.routeTransactions([id], wallet);
    expect(find(ledger, id).amount, usd20);
    expect(ledger.snapshot().accountBalanceMinor(wallet), 98000);
  });

  test('a rupee figure restated in dollars was misread, not a cost', () {
    final (:ledger, :card, wallet: _) = book();
    final id = ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 2000,
      occurredAt: day,
      accountId: card,
    );
    ledger.updateTransaction(
      id: id,
      kind: TransactionKind.expense,
      description: 'A SHOP',
      occurredAt: day,
      amountMinor: 2000,
      currency: 'USD',
      accountId: card,
    );
    expect((find(ledger, id).amount, find(ledger, id).other), (usd20, null));
  });

  test('a balance is corrected in the currency the account keeps', () {
    final (:ledger, card: _, :wallet) = book();
    ledger.setAccountCurrentBalance(
      id: wallet,
      currentBalanceMinor: 100000,
      targetBalanceMinor: 90000,
    );
    final now = ledger.snapshot();
    expect(now.accountBalanceMinor(wallet), 90000);
    expect(now.uncountedIds, isEmpty);
  });

  test('both figures are in what is exported', () {
    final (:ledger, card: _, wallet: _) = book();
    ledger.priceTransaction(chargeOn(ledger), cost);
    final exporter = LedgerExporter(ledger);
    const all = LedgerExportFilter();
    final json = jsonDecode(utf8.decode(exporter.jsonBackup(all))) as Map;
    final row = (json['transactions'] as List).single as Map;
    expect(
      [row['amountMinor'], row['otherAmountMinor'], row['otherCurrency']],
      [560000, 2000, 'USD'],
    );
    final csv = utf8.decode(exporter.csv(all));
    expect(csv, contains('Other amount minor units'));
    expect(csv, contains('560000,PKR,2000,USD'));
  });

  group('cash', () {
    void draw(LocalLedger ledger, String app, String text) => alert(
      ledger,
      app,
      text,
      DateTime.now().add(const Duration(minutes: 1)),
    );

    test('from an account in dollars is dollars in another pocket', () {
      final (:ledger, card: _, :wallet) = book();
      ledger.completeOnboarding();
      draw(ledger, 'wallet', 'USD 100.00 cash withdrawal at ATM A/C xxx9002');
      draw(ledger, 'north', 'PKR 5,000.00 cash withdrawal at ATM A/C xxx9001');
      final now = ledger.snapshot();
      final pockets = {
        for (final item in now.accounts)
          if (item.type == AccountType.cash)
            item.name: now.accountBalanceMinor(item.id),
      };
      expect(pockets, {'Cash': 500000, 'USD Cash': 10000});
      expect(now.accountBalanceMinor(wallet), 90000);
      expect(now.uncountedIds, isEmpty);
    });

    test('drawn abroad on a rupee card waits, in the rupee pocket', () {
      final (:ledger, :card, wallet: _) = book();
      ledger.completeOnboarding();
      draw(ledger, 'north', 'SAR 500.00 cash withdrawal at ATM A/C xxx9001');
      final id = ledger.snapshot().transactions.single.id;
      expect(ledger.snapshot().uncountedIds, {id});
      ledger.priceTransaction(id, const Money(minorUnits: 3750000));
      final now = ledger.snapshot();
      final pocket = now.accounts.firstWhere(
        (item) => item.type == AccountType.cash,
      );
      expect(now.accountBalanceMinor(pocket.id), 3750000);
      expect(now.accountBalanceMinor(card), 10000000 - 3750000);
    });
  });
}
