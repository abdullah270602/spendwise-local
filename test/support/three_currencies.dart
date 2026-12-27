import 'dart:io';

import 'package:spendwise/core/debt_kind.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';

/// Everything a month can hold, once for each currency asked for: a bank, a
/// savings account and a pocket, money in and out, money put away, a loan made
/// and half repaid, a borrowing handed back in part, and money held for
/// somebody else.
///
/// Each currency's figures are of their own size -- thousands of rupees,
/// hundreds of thousands of dollars, tens of millions of riyals -- so one that
/// strays into another's total does not look like a rounding error there.
LocalLedger threeCurrencies({
  List<String> only = const ['PKR', 'USD', 'SAR'],
  String home = 'PKR',
  DateTime? month,
}) {
  final now = month ?? DateTime.now();
  final ledger = LocalLedger.openInMemoryForTests()
    ..setViewPreference('home_currency', home);
  for (final currency in only) {
    final scale = scaleOf(currency);
    final names = accountNames(currency);
    // Accounts stand in the order they were added, which two added in the same
    // millisecond have not got.
    void next() => sleep(const Duration(milliseconds: 2));
    next();
    final bank = ledger.addAccount(
      name: names.bank,
      type: AccountType.bank,
      currency: currency,
      openingBalanceMinor: 700000 * scale,
    );
    next();
    final savings = ledger.addAccount(
      name: names.savings,
      type: AccountType.savings,
      currency: currency,
      openingBalanceMinor: 90000 * scale,
    );
    next();
    final cash = ledger.addAccount(
      name: names.cash,
      type: AccountType.cash,
      currency: currency,
    );
    var minute = 0;
    String add(
      TransactionKind kind,
      int minor, {
      String? account,
      String? to,
      String category = 'other',
      String title = 'A SHOP',
    }) => ledger.addManualTransaction(
      kind: kind,
      amountMinor: minor * scale,
      occurredAt: DateTime(now.year, now.month, 1, 0, minute++),
      accountId: to == null ? account ?? bank : null,
      fromAccountId: to == null ? null : account ?? bank,
      toAccountId: to,
      categoryId: to == null ? category : 'transfer',
      description: '$title $currency',
    );
    const expense = TransactionKind.expense, income = TransactionKind.income;
    const transfer = TransactionKind.transfer;

    add(income, 300000, category: 'income');
    add(expense, 41000, category: 'groceries');
    add(expense, 7300, category: 'transport');
    add(transfer, 20000, to: cash);
    add(expense, 1100, account: cash);
    add(transfer, 50000, to: savings);
    add(transfer, 9000, account: savings, to: bank);

    void owed(DebtKind kind, String who, int took, int gave) {
      final lent = kind == DebtKind.lent;
      final debt = ledger.openDebt(
        transactionId: add(lent ? expense : income, took, title: who),
        kind: kind,
        counterparty: '$who $currency',
      );
      ledger.settleDebt(
        debtId: debt.id,
        amountMinor: gave * scale,
        currency: currency,
        transactionId: add(lent ? income : expense, gave, title: who),
      );
    }

    owed(DebtKind.lent, 'Sample Friend', 60000, 25000);
    owed(DebtKind.borrowed, 'Sample Cousin', 30000, 5000);
    owed(DebtKind.holding, 'Sample Neighbour', 80000, 12000);
  }
  return ledger;
}

({String bank, String savings, String cash}) accountNames(String currency) => (
  bank: '$currency Bank',
  savings: '$currency Savings',
  cash: '$currency Cash',
);

/// How many times a rupee account's figures this one's are.
int scaleOf(String currency) => switch (currency) {
  'PKR' => 1,
  'USD' => 10007,
  _ => 10000019,
};
