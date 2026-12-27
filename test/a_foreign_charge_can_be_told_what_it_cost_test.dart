import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/period_figures.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    show TransactionViewData, MoneyViewData;
import 'package:spendwise/features/shell/spendwise_view_model.dart' as shell;

/// The one figure a card alert never states.
///
/// A rupee card charged abroad produces this:
///
///     You spent USD 5.00 at A SHOP. Your available balance is PKR 1997.77.
///
/// Two figures, and neither is what the payment cost in rupees. The charge is
/// in dollars; the rupee number is the balance *after* it. SpendWise does not
/// convert currencies and will not guess a rate, so the entry is filed in
/// dollars — correctly — and the rupee account it belongs to does not move
/// until somebody says what it cost. It used to move by five, as though five
/// dollars were five rupees.
///
/// Deriving a rate from two quoted balances was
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

    // Five dollars are not five rupees, so nothing moves and no total counts
    // it until the cost is known.
    final before = ledger.snapshot();
    expect(before.accountBalanceMinor(account.id), 500000);
    expect(before.accountRunningBalances()[id], isNull);
    expect(before.uncountedIds, {id});
    expect(ledger.spendingByCategory(month: DateTime(2026, 11)), isEmpty);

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
    // It used to be replaced outright, and what was charged was gone.
    expect(corrected.other, const Money(minorUnits: 500, currency: 'USD'));
    expect(
      ledger.snapshot().accountBalanceMinor(account.id),
      500000 - 150268,
      reason: 'the account moves by what the owner says it cost',
    );
    final after = ledger.snapshot();
    expect(after.uncountedIds, isEmpty);
    expect(after.accountRunningBalances()[id], {account.id: 349732});
    expect(ledger.spendingByCategory(month: DateTime(2026, 11)).values, [
      150268,
    ]);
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

  test('an account kept in dollars moves by dollars', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    ledger.addAccount(name: 'Rupees', type: AccountType.bank);
    final dollars = ledger.addAccount(
      name: 'Dollars',
      type: AccountType.bank,
      currency: 'USD',
      openingBalanceMinor: 10000,
    );
    ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 500,
      currency: 'USD',
      occurredAt: DateTime.utc(2026, 11, 11, 9),
      accountId: dollars,
      categoryId: 'other',
    );
    final now = ledger.snapshot();
    expect(now.accountBalanceMinor(dollars), 9500);
    expect(now.uncountedIds, isEmpty);
  });

  test(
    'a transfer between currencies moves only the side it is written in',
    () {
      final ledger = LocalLedger.openInMemoryForTests();
      addTearDown(ledger.close);
      final rupees = ledger.addAccount(name: 'Rupees', type: AccountType.bank);
      final dollars = ledger.addAccount(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
        openingBalanceMinor: 10000,
      );
      final id = ledger.addManualTransaction(
        kind: TransactionKind.transfer,
        amountMinor: 500,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 11, 11, 9),
        fromAccountId: dollars,
        toAccountId: rupees,
      );
      final now = ledger.snapshot();
      expect(now.accountBalanceMinor(dollars), 9500);
      expect(now.accountBalanceMinor(rupees), 0);
      expect(now.accountRunningBalances()[id], {dollars: 9500});
      expect(now.uncountedIds, {id});
    },
  );

  test('a month leaves out what nobody has priced', () {
    TransactionViewData spent(int minor, String currency, bool uncounted) =>
        TransactionViewData(
          id: '$minor',
          title: 'A SHOP',
          subtitle: '',
          amount: MoneyViewData(-minor, currency: currency),
          kind: shell.TransactionKind.expense,
          occurredAt: DateTime(2026, 11, 11),
          category: 'Other',
          uncounted: uncounted,
        );
    final figures = periodFigures(
      currency: 'PKR',
      transactions: [spent(500, 'USD', true), spent(90000, 'PKR', false)],
      from: DateTime(2026, 11),
      to: DateTime(2026, 12),
    );
    expect(figures.spent, 90000);
  });
}
