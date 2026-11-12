import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';

/// The bug that made every parser fix since look like it had not worked.
///
/// `parser_definitions` is seeded from the shipped built-ins, and the re-seed
/// is careful: it writes only when the code carries a *newer version of the
/// same id*, so a definition the owner switched off stays off and a row
/// nobody touched still picks up a fix. That matching-on-id is the whole
/// problem. A built-in that has been **replaced** rather than revised has an
/// id the shipped code no longer mentions, so nothing in the re-seed ever
/// looks at it, and it sits in the table enabled forever.
///
/// One real ledger had `pakistan.generic.notification` in it, from a build
/// months old. Definitions are tried in order and the parser takes the first
/// rule that matches, so every alert on that phone was still being read by
/// code that had not existed for months. The evidence said so plainly —
/// every one of 191 captures recorded that parser id — and nothing in the
/// app surfaced it, because from the outside a stale definition that still
/// parses looks exactly like a working one.
///
/// What makes it expensive is that it is silent and it compounds: each
/// release adds improvements that cannot take effect, and the ledger gets
/// further from what the code says it should be.
void main() {
  test('a built-in the code no longer ships is removed on open', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);

    // A definition from a release that has since been replaced. Note the id:
    // nothing in the shipped set is called this, which is exactly why the
    // re-seed could never reach it.
    ledger.upsertParserDefinition(
      id: 'pakistan.generic.notification',
      version: 1,
      name: 'Retired generic reader',
      country: 'PK',
      institution: null,
      sourceMatch: const {'packageNames': <String>[], 'senders': <String>[]},
      rules: const [
        {
          'id': 'retired',
          'pattern': r'(?<amount>PKR\s*[\d,]+)',
          'caseSensitive': false,
          'direction': 'debit',
          'type': 'purchase',
          'amountGroup': 'amount',
          'referenceGroup': 'reference',
          'counterpartyGroup': 'counterparty',
          'confidence': 0.9,
        },
      ],
      isBuiltin: true,
    );
    expect(
      ledger.parserRegistry.definitions.map((d) => d.id),
      contains('pakistan.generic.notification'),
      reason:
          'the fixture has to be in the registry for the test to mean '
          'anything',
    );

    ledger.rerunMigrationsForTests();

    expect(
      ledger.parserRegistry.definitions.map((d) => d.id),
      isNot(contains('pakistan.generic.notification')),
    );
  });

  test('but a definition somebody wrote themselves is left alone', () {
    // The clean-up is scoped to built-ins on purpose. A release does not know
    // about a rule the owner added for their own bank, and deleting what it
    // does not recognise is how an upgrade eats somebody's work.
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);

    ledger.upsertParserDefinition(
      id: 'mine.local.bank',
      version: 1,
      name: 'My own bank',
      country: 'PK',
      institution: 'Sample Bank',
      sourceMatch: const {'packageNames': <String>[], 'senders': <String>[]},
      rules: const [
        {
          'id': 'mine',
          'pattern': r'(?<amount>PKR\s*[\d,]+)\s+debited',
          'caseSensitive': false,
          'direction': 'debit',
          'type': 'purchase',
          'amountGroup': 'amount',
          'referenceGroup': 'reference',
          'counterpartyGroup': 'counterparty',
          'confidence': 0.9,
        },
      ],
    );

    ledger.rerunMigrationsForTests();

    expect(
      ledger.parserRegistry.definitions.map((d) => d.id),
      contains('mine.local.bank'),
    );
  });
}
