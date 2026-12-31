import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/core/debt_kind.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalLedger ledger;
  late SpendWiseController app;

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    ledger.rememberAndroidSources([
      {'packageName': 'pk.bank.app', 'label': 'Bank', 'configured': true},
    ]);
    ledger.addAccount(
      name: 'Everyday',
      type: AccountType.bank,
      openingBalanceMinor: 0,
      sourceIds: [ledger.sources().single.id],
    );
    app = SpendWiseController.forTests(ledger);
    addTearDown(app.dispose);
  });

  String pay(String who, int nth) {
    ledger.ingestNotification({
      'id': '$who-$nth',
      'packageName': 'pk.bank.app',
      'notificationKey': '$who-$nth',
      'snapshotHash': '$who-$nth',
      'title': 'Transaction alert',
      'text': 'Rs. ${1000 + nth} debited from your account sent to $who',
      'postedAt': 1700000000000 + nth * 86400000,
      'capturedAt': 1700000000000 + nth * 86400000,
    });
    return ledger
        .snapshot()
        .transactions
        .firstWhere((item) => item.amount.minorUnits == (1000 + nth) * 100)
        .id;
  }

  Map<String, String> filed() => ledger.transactionCategories();
  String? of(String id) => filed()[id];
  List<(String, int, bool, bool)> facts() => [
    for (final it in ledger.snapshot().transactions)
      (it.id, it.amount.minorUnits, it.locked, it.needsReview),
  ];

  test(
    'filing changes the category and nothing else, and comes back',
    () async {
      final ids = [pay('TOY HOUSE', 1), pay('LAMP SHOP', 2)];
      pay('OTHER PLACE', 3);
      final before = filed(), was = facts();

      final (filed: count, :undo) = await app.fileEntries(ids, 'Education');
      expect(count, 2);
      expect([for (final id in ids) filed()[id]], ['Education', 'Education']);
      expect(
        [for (final it in facts()) (it.$1, it.$2, it.$4)],
        [for (final it in was) (it.$1, it.$2, it.$4)],
      );
      expect(ledger.filesItself('TOY HOUSE'), isFalse);

      await undo();
      expect(filed(), before);
      expect(facts(), was);
    },
  );

  test(
    'learning files the rest and the next one, and undo unlearns it',
    () async {
      final one = pay('TOY HOUSE', 1), two = pay('TOY HOUSE', 2);
      final before = filed();
      final (filed: _, :undo) = await app.fileEntries(
        [one],
        'Education',
        learn: true,
      );
      expect(filed()[two], 'Education', reason: 'it was waiting under Other');
      expect(of(pay('TOY HOUSE', 3)), 'Education');

      await undo();
      expect({for (final id in before.keys) id: filed()[id]}, before);
      expect(ledger.filesItself('TOY HOUSE'), isFalse);
    },
  );

  test('undo gives back the rule that was replaced', () async {
    final one = pay('TOY HOUSE', 1);
    await app.fileEntries([one], 'Education', learn: true);
    final (filed: _, :undo) = await app.fileEntries(
      [one],
      'Shopping',
      learn: true,
    );
    expect(of(pay('TOY HOUSE', 2)), 'Shopping');
    await undo();
    expect(filed()[one], 'Education');
    expect(of(pay('TOY HOUSE', 3)), 'Education');
  });

  test('undo leaves alone what was moved again since', () async {
    final one = pay('TOY HOUSE', 1), two = pay('LAMP SHOP', 2);
    final (filed: _, :undo) = await app.fileEntries([one, two], 'Education');
    await app.fileEntries([two], 'Travel');
    await undo();
    expect(filed()[one], 'Other');
    expect(filed()[two], 'Travel');
  });

  test('a loan and the wrong direction are left out', () async {
    final loan = pay('A FRIEND', 1), shop = pay('TOY HOUSE', 2);
    ledger.openDebt(
      transactionId: loan,
      kind: DebtKind.lent,
      counterparty: 'A Friend',
    );
    final was = filed()[loan];
    final all = await app.fileEntries([loan, shop], 'Education');
    expect(all.filed, 1);
    expect(filed()[loan], was);
    expect((await app.fileEntries([shop], 'Income')).filed, 0);
    await expectLater(app.fileEntries([shop], 'Lent out'), throwsA(anything));
  });
}
