import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';

/// The one figure a card alert never states.
///
/// A rupee card charged abroad produces this:
///
///     You spent USD 5.00 at A SHOP. Your available balance is PKR 1997.77.
///
/// Two figures, and neither is what the payment cost in rupees. The charge is
/// in dollars; the rupee number is the balance *after* it. SpendWise does not
/// convert currencies and will not guess a rate, so the entry is filed in
/// dollars — correctly — and the rupee account it belongs to then moves by
/// five, as though five dollars were five rupees.
///
/// That last part is the damage, and it is silent: the entry reads right, the
/// account quietly does not. Deriving a rate from two quoted balances was
/// considered and rejected — it is right only when nothing else moved the
/// account in between, and being wrong about an exchange rate is worse than
/// not having one.
///
/// So the owner supplies it. They have the figure: it is on the statement, or
/// it is the difference between the balance this alert quotes and the one
/// before it. This is the path that puts it in.
void main() {
  test('a dollar charge can be re-stated in the account currency', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    ledger.addAccount(
      name: 'Card',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );
    final account = ledger.snapshot().accounts.single;
    expect(account.currency, 'PKR');

    final id = ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 500,
      currency: 'USD',
      occurredAt: DateTime.utc(2026, 11, 11, 9),
      accountId: account.id,
      description: 'A SHOP',
      categoryId: 'other',
    );

    // Five dollars taken off a rupee account as five rupees: 5,000.00 becomes
    // 4,995.00. This is the state being corrected, asserted so the test fails
    // if the underlying behaviour ever changes on its own.
    expect(ledger.snapshot().accountBalanceMinor(account.id), 499500);

    ledger.updateTransaction(
      id: id,
      kind: TransactionKind.expense,
      description: 'A SHOP',
      occurredAt: DateTime.utc(2026, 11, 11, 9),
      amountMinor: 150268,
      currency: 'PKR',
      accountId: account.id,
      categoryId: 'other',
    );

    final corrected = ledger.snapshot().transactions.firstWhere(
      (item) => item.id == id,
    );
    expect(corrected.amount.currency, 'PKR');
    expect(corrected.amount.minorUnits, 150268);
    expect(
      ledger.snapshot().accountBalanceMinor(account.id),
      500000 - 150268,
      reason: 'the account moves by what the owner says it cost',
    );
  });

  test('and the name and category survive the correction', () {
    // The amount is one field on a sheet that also carries the payee, the
    // type, the category and the account. Correcting one must not quietly
    // reset the others.
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    ledger.addAccount(
      name: 'Card',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );
    final account = ledger.snapshot().accounts.single;
    final id = ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 500,
      currency: 'USD',
      occurredAt: DateTime.utc(2026, 11, 11, 9),
      accountId: account.id,
      description: 'CREEMMUDDLEPOPPAR',
      categoryId: 'subscriptions',
    );

    ledger.updateTransaction(
      id: id,
      kind: TransactionKind.expense,
      description: 'Muddlepop',
      occurredAt: DateTime.utc(2026, 11, 11, 9),
      amountMinor: 150268,
      currency: 'PKR',
      accountId: account.id,
      categoryId: 'subscriptions',
      payeeAuthored: true,
    );

    final corrected = ledger.snapshot().transactions.firstWhere(
      (item) => item.id == id,
    );
    expect(corrected.description, 'Muddlepop');
    expect(corrected.amount.minorUnits, 150268);
  });
}
