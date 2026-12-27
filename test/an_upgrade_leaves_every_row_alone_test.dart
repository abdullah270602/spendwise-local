import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:sqlite3/sqlite3.dart';

/// What opening a 0.10.3 ledger does to what is already in it: nothing.
///
/// There is no restore. A backup can be written and nothing reads one back, so
/// a migration that rewrites a row has no way of being undone. The fixture is
/// the schema 0.10.3 wrote, statement for statement, holding one of every kind
/// of row it could hold.
void main() {
  final schema = File('test/fixtures/schema_0_10_3.sql').readAsStringSync();

  // One-time passes a 0.10.3 ledger had long since run.
  const ran = [
    'clean_payee_names_v5',
    'dedup_ranking_volatile_v1',
    'drop_background_notices_v1',
    'promote_taught_categories_v1',
    'refresh_stored_evidence_v15',
    'rekey_user_category_rules_v1',
  ];

  Database old({bool onboarded = true, bool cash = true}) {
    final db = sqlite3.openInMemory()..execute(schema);
    for (final key in ran) {
      db.execute("INSERT INTO app_settings VALUES (?, 'true')", [key]);
    }
    if (onboarded) {
      db.execute(
        "INSERT INTO app_settings VALUES ('onboarding_complete','true')",
      );
    }
    db.execute(
      'INSERT INTO categories VALUES '
      "('other','Other','category',1,'both',1),"
      "('income','Income','trending_up',1,'income',1)",
    );
    void account(
      String id,
      String type,
      String currency,
      int at, {
      int archived = 0,
      int opening = 0,
    }) => db.execute(
      'INSERT INTO accounts(id,name,type,currency,archived,created_at,'
      'opening_balance_minor) VALUES (?,?,?,?,?,?,?)',
      [id, id, type, currency, archived, at, opening],
    );
    account('closed', 'bank', 'USD', 1, archived: 1, opening: 40000);
    account('everyday', 'bank', 'PKR', 10, opening: 5000000);
    account('second', 'bank', 'PKR', 11);
    account('savings', 'savings', 'PKR', 12, opening: 900000);
    if (cash) account('pocket', 'cash', 'PKR', 5);

    db.execute(
      'INSERT INTO debts(id,direction,counterparty,principal_minor,currency,'
      "opened_at) VALUES ('loan','lent','Sample Friend',250000,'PKR',1000)",
    );
    void row(
      String id,
      String kind,
      int minor, {
      String currency = 'PKR',
      String? account = 'everyday',
      String? from,
      String? to,
      String origin = 'automatic',
      int locked = 0,
      int review = 0,
      int? deleted,
      String? debt,
      // As 0.10.3 files it: it reads unlocked rows again at every start.
      String category = 'other',
    }) => db.execute(
      'INSERT INTO transactions(id,kind,amount_minor,currency,occurred_at,'
      'account_id,from_account_id,to_account_id,description,needs_review,'
      'locked,origin,category,deleted_at,confidence,reconcile_state,note,'
      'debt_id,category_id,category_rule_id) '
      'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id, kind, minor, currency, 100000 + minor, account, from, to, //
        'A SHOP', review, locked, origin, category, deleted, 75,
        review == 1 ? 'needsReview' : 'probable', 'a note', debt, category,
        locked == 1 ? null : 'fallback.$category',
      ],
    );
    row('manual', 'expense', 1100, origin: 'manual', locked: 1);
    row('automatic', 'income', 2200, category: 'income');
    row('asking', 'expense', 3300, review: 1);
    row('locked', 'expense', 4400, locked: 1);
    row('deleted', 'expense', 5500, locked: 1, deleted: 777);
    row('lent', 'expense', 250000, locked: 1, debt: 'loan');
    row(
      'move',
      'transfer',
      6600,
      account: null,
      from: 'everyday',
      to: 'second',
      locked: 1,
    );
    row(
      'saved',
      'transfer',
      7700,
      account: null,
      from: 'everyday',
      to: 'savings',
      locked: 1,
    );
    row('waiting', 'expense', 2000, currency: 'USD', locked: 1);
    // Charged in dollars and answered before the charge was kept beside it.
    row('priced', 'expense', 560000, locked: 1);
    row(
      'abroad',
      'expense',
      900,
      currency: 'USD',
      account: 'closed',
      locked: 1,
    );
    db.execute(
      "INSERT INTO deleted_transactions VALUES ('deleted',"
      "'expense|everyday||5500|105500',777)",
    );
    return db;
  }

  const tables = [
    'accounts',
    'transactions',
    'debts',
    'deleted_transactions',
    'app_settings',
  ];

  /// Every old column of every old row, as it is on disk.
  Map<String, List<Map<String, Object?>>> read(
    Database db,
    Map<String, List<String>> columns,
  ) => {
    for (final table in tables)
      table: [
        for (final row in db.select(
          'SELECT ${columns[table]!.join(',')} FROM $table ORDER BY 1',
        ))
          Map.of(row),
      ],
  };
  Map<String, List<String>> columnsOf(Database db) => {
    for (final table in tables)
      table: [
        for (final row in db.select('PRAGMA table_info($table)'))
          row['name'] as String,
      ],
  };

  void unchanged(
    Map<String, List<Map<String, Object?>>> before,
    Map<String, List<Map<String, Object?>>> after,
  ) {
    for (final table in tables) {
      if (table == 'app_settings') {
        // One setting is written, and none that was there is touched.
        for (final row in before[table]!) {
          expect(after[table], contains(equals(row)));
        }
        continue;
      }
      expect(after[table], before[table], reason: table);
    }
  }

  test('opening it, twice, changes no column of any row', () {
    final db = old();
    final columns = columnsOf(db);
    final before = read(db, columns);

    final ledger = LocalLedger.openForTests(db);
    addTearDown(ledger.close);
    unchanged(before, read(db, columns));

    ledger.rerunMigrationsForTests();
    unchanged(before, read(db, columns));
    expect(
      db.select(
        'SELECT 1 FROM transactions '
        'WHERE other_amount_minor IS NOT NULL OR other_currency IS NOT NULL',
      ),
      isEmpty,
      reason: 'no old row says two figures, and none is given a second',
    );
  });

  test('stopping between the two new columns is finished next time', () {
    final db = old();
    final columns = columnsOf(db);
    final before = read(db, columns);
    db.execute(
      'ALTER TABLE transactions ADD COLUMN other_amount_minor INTEGER',
    );
    final ledger = LocalLedger.openForTests(db);
    addTearDown(ledger.close);
    unchanged(before, read(db, columns));
    expect(columnsOf(db)['transactions'], contains('other_currency'));
  });

  test('every balance is what those rows always came to', () {
    final ledger = LocalLedger.openForTests(old());
    addTearDown(ledger.close);
    final now = ledger.snapshot();
    expect(
      now.accountBalanceMinor('everyday'),
      5000000 - 1100 + 2200 - 3300 - 4400 - 250000 - 6600 - 7700 - 560000,
    );
    expect(now.accountBalanceMinor('second'), 6600);
    expect(now.accountBalanceMinor('savings'), 907700);
    expect(now.uncountedIds, {'waiting'});
  });

  group('which currency leads', () {
    String? stamped(Database db) {
      final ledger = LocalLedger.openForTests(db);
      addTearDown(ledger.close);
      return ledger.viewPreference('home_currency');
    }

    test('is read off the oldest bank account still in use, once', () {
      // The oldest of all is closed and in dollars, and the pocket is older
      // than the bank it was filled from.
      final db = old();
      expect(stamped(db), 'PKR');
    });

    test('and is dollars where that account keeps dollars', () {
      final db = old()
        ..execute("UPDATE accounts SET currency = 'USD' WHERE id = 'everyday'");
      expect(stamped(db), 'USD');
    });

    test('is left alone half way through setting up', () {
      expect(stamped(old(onboarded: false, cash: false)), isNull);
    });

    test('and is not guessed with no account to read it from', () {
      final db = old(cash: false)
        ..execute('DELETE FROM transactions')
        ..execute('DELETE FROM accounts');
      expect(stamped(db), isNull);
    });

    test('does not move when that account is put away', () {
      final db = old();
      final ledger = LocalLedger.openForTests(db);
      addTearDown(ledger.close);
      ledger.addAccount(
        name: 'Dollars',
        type: AccountType.bank,
        currency: 'USD',
      );
      final before = ledger.snapshot().uncountedIds;
      for (final id in ['everyday', 'second', 'savings']) {
        ledger.archiveAccount(id);
      }
      ledger.rerunMigrationsForTests();
      expect(ledger.homeCurrency, 'PKR');
      expect(ledger.snapshot().uncountedIds, before);
    });
  });
}
