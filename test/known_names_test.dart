import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/known_names.dart';

/// What the Add sheet knows about a name. Every name here is invented.
void main() {
  late LocalLedger ledger;
  late Map<String, String> ids;

  setUp(() {
    ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    for (final (name, currency) in [
      ('Everyday', 'PKR'),
      ('Pocket', 'PKR'),
      ('Travel', 'USD'),
    ]) {
      ledger.addAccount(
        name: name,
        type: domain.AccountType.bank,
        openingBalanceMinor: 1000000,
        currency: currency,
      );
    }
    ids = {for (final it in ledger.snapshot().accounts) it.name: it.id};
  });

  void paid(
    String name,
    String account, {
    String? category,
    int day = 1,
    domain.TransactionKind kind = domain.TransactionKind.expense,
  }) => ledger.addManualTransaction(
    kind: kind,
    amountMinor: 10000 + day,
    currency: account == 'Travel' ? 'USD' : 'PKR',
    occurredAt: DateTime(2026, 9, day),
    accountId: ids[account],
    description: name,
    categoryId: category,
  );

  List<KnownName> known(
    String typed, {
    String currency = 'PKR',
    TransactionKind kind = TransactionKind.expense,
  }) => knownNames(
    SpendWiseController.forTests(ledger),
    typed,
    kind: kind,
    currency: currency,
  );

  test('it gives the usual category and account, latest name first', () {
    paid('Green Valley Mart', 'Pocket', category: 'groceries', day: 1);
    paid('green  valley mart', 'Pocket', category: 'groceries', day: 2);
    paid('Green Valley Mart', 'Everyday', category: 'shopping', day: 3);
    paid('Old Green Garage', 'Everyday', category: 'transport', day: 9);

    final found = known('gre');
    expect(found.map((it) => it.name), [
      'Old Green Garage',
      'Green Valley Mart',
    ]);
    expect(found.last.category, 'Groceries');
    expect(found.last.accountId, ids['Pocket']);
    expect(known('g'), isEmpty);
    expect(known('een'), isEmpty, reason: 'the middle of a word');
    expect(known('gre', kind: TransactionKind.income), isEmpty);
    expect(known('gre', kind: TransactionKind.transfer), isEmpty);
  });

  test('the account keeps the currency being typed in', () {
    paid('Sample Cloud', 'Travel', day: 1);
    paid('Sample Cloud', 'Travel', day: 2);
    expect(known('sample').single.accountId, isNull);
    expect(known('sample', currency: 'USD').single.accountId, ids['Travel']);
    paid('Sample Cloud', 'Everyday', day: 3);
    expect(known('sample').single.accountId, ids['Everyday']);
  });

  test('a new name is read by the rules a bank alert is', () {
    final model = SpendWiseController.forTests(ledger);
    expect(
      model.guessCategory('Hillside Pharmacy', TransactionKind.expense),
      'Health & medical',
    );
    expect(model.guessCategory('Zzyzx', TransactionKind.expense), isNull);

    paid('Zzyzx Works', 'Pocket');
    final entry = ledger.snapshot().transactions.single;
    ledger.updateTransaction(
      id: entry.id,
      kind: entry.kind,
      description: 'Zzyzx Works',
      occurredAt: entry.occurredAt,
      amountMinor: entry.amount.minorUnits,
      accountId: entry.accountId,
      categoryId: 'education',
    );
    expect(
      model.guessCategory('Zzyzx Works', TransactionKind.expense),
      'Education',
      reason: 'the owner has taught this one',
    );
    expect(
      model.guessCategory('Zzyzx Works', TransactionKind.income),
      isNot('Education'),
      reason: 'a category for spending is not one for income',
    );
  });
}
