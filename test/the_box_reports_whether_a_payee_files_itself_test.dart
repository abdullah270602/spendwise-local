import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';

/// A checkbox that states a fact, rather than one that does a thing.
///
/// The decision "should this payee file itself from now on" used to be an
/// action offered after the save, for six seconds, over a different screen.
/// It is a checkbox on the correction sheet now, and that move only works if
/// the box reports **the state of the rule**: a box that reports what is true
/// can be read, while one that only ever means "do something" has to be
/// remembered.
///
/// Which makes unticking it meaningful in both directions. Ticking a false
/// thing writes the rule; unticking a true one has to retire it, or the box
/// is lying about what it says.
void main() {
  LocalLedger seeded() {
    final ledger = LocalLedger.openInMemoryForTests();
    ledger.addAccount(
      name: 'Everyday',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );
    return ledger;
  }

  String file(
    LocalLedger ledger,
    String payee,
    String categoryId, {
    bool? remember = true,
  }) {
    final account = ledger.snapshot().accounts.single;
    final id = ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 50000,
      occurredAt: DateTime.utc(2026, 11, 12, 9),
      accountId: account.id,
      description: payee,
      categoryId: 'other',
    );
    ledger.updateTransaction(
      id: id,
      kind: TransactionKind.expense,
      description: payee,
      occurredAt: DateTime.utc(2026, 11, 12, 9),
      amountMinor: 50000,
      accountId: account.id,
      categoryId: categoryId,
      payeeAuthored: true,
      rememberCategory: remember,
    );
    return id;
  }

  test('nothing files itself until something is filed', () {
    final ledger = seeded();
    addTearDown(ledger.close);
    expect(ledger.filesItself('Corner Grocer'), isFalse);
  });

  test('one filing makes it true, and the box can say so', () {
    final ledger = seeded();
    addTearDown(ledger.close);
    file(ledger, 'Corner Grocer', 'groceries');
    expect(ledger.filesItself('Corner Grocer'), isTrue);
  });

  test('filing with the box unticked teaches nothing', () {
    final ledger = seeded();
    addTearDown(ledger.close);
    file(ledger, 'Corner Grocer', 'groceries', remember: false);
    expect(
      ledger.filesItself('Corner Grocer'),
      isFalse,
      reason: '"this payment, not this payee" has to mean exactly that',
    );
  });

  test('unticking a true box retires the rule it was reporting', () {
    final ledger = seeded();
    addTearDown(ledger.close);
    file(ledger, 'Corner Grocer', 'groceries');
    expect(ledger.filesItself('Corner Grocer'), isTrue);

    // Reopening the sheet shows the box ticked. Unticking it and saving is
    // the owner saying "stop doing that" -- the only reading of the gesture
    // that matches what the box claims to be.
    file(ledger, 'Corner Grocer', 'groceries', remember: false);
    expect(ledger.filesItself('Corner Grocer'), isFalse);
  });

  test('an edit that says nothing about the category leaves the rule', () {
    // An entry filed as an exception to its payee's rule, then opened again to
    // fix only its amount. The rule has to survive, still pointing where it did.
    final ledger = seeded();
    addTearDown(ledger.close);
    file(ledger, 'Corner Grocer', 'groceries');
    file(ledger, 'Corner Grocer', 'transport', remember: null);
    expect(ledger.filesItself('Corner Grocer'), isTrue);
    expect(
      ledger
          .classifyDescription(
            text: 'Corner Grocer',
            kind: TransactionKind.expense,
          )
          .categoryId,
      'groceries',
    );
  });

  test('the rule is keyed on the readable name, not the bank spelling', () {
    // The same shop reaches the ledger spelled differently by every bank
    // that reports it. If the box is to report a fact, it has to be the same
    // fact whichever alert the entry came from.
    final ledger = seeded();
    addTearDown(ledger.close);
    file(ledger, 'A PLUS PHARMACY (MBL AC', 'health');
    expect(ledger.filesItself('A PLUS PHARMACY* MEEZAN BANK LIMITED'), isTrue);
    expect(ledger.filesItself('A PLUS PHARMACY'), isTrue);
  });

  test('a rule taught under the old untrimmed spelling is carried over', () {
    // Trimming payee names fixed the spelling and orphaned every rule keyed
    // on the old one: the key says "a plus pharmacy mbl ac" and nothing
    // arriving will ever say that again. Months of corrections would have
    // gone quiet without a word, which is the failure this area has already
    // had twice.
    final ledger = seeded();
    addTearDown(ledger.close);

    // The shop as it exists in the ledger today, after the trim. This is
    // what the migration has to recognise the old key as a longer spelling
    // of; without an entry naming the payee there is nothing to re-key onto,
    // which is the right outcome -- a rule for a payee who has never been
    // seen is not worth guessing about.
    file(ledger, 'A PLUS PHARMACY', 'other', remember: false);

    ledger.seedUserCategoryRuleForTests(
      rawMatch: 'A PLUS PHARMACY (MBL AC',
      categoryId: 'health',
    );
    expect(
      ledger.filesItself('A PLUS PHARMACY'),
      isFalse,
      reason: 'the orphaned state this migration exists to fix',
    );
    ledger.resetCategoryRuleRekeyForTests();
    ledger.rerunMigrationsForTests();

    expect(ledger.filesItself('A PLUS PHARMACY'), isTrue);
  });
}
