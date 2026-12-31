import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/category_tones.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show TransactionKind;
import 'package:sqlite3/sqlite3.dart';

/// Dev, Gaming, Gym, Family and Fines became the app's own after people had
/// made them by hand. The upgrade takes theirs in: what was filed, taught and
/// counted there stays, and nothing about the money is touched.
void main() {
  // The built-in names as 0.12.0 and before wrote them.
  const before = {
    'food': 'Food & dining',
    'groceries': 'Groceries',
    'shopping': 'Shopping',
    'transport': 'Transport',
    'bills': 'Bills & utilities',
    'entertainment': 'Entertainment',
    'subscriptions': 'Subscriptions & digital services',
    'health': 'Health & medical',
    'education': 'Education',
    'travel': 'Travel',
    'personal-care': 'Self care',
    'lent': 'Lent out',
    'borrowed': 'Borrowed',
    'holding': 'Held for someone',
    'home': 'Home',
    'insurance': 'Insurance',
    'gifts-charity': 'Gifts & charity',
    'government-tax': 'Government & taxes',
    'cash': 'Cash withdrawal',
    'fees': 'Fees',
    'income': 'Income',
    'transfer': 'Between your accounts',
    'balance-adjustment': 'Balance adjustment',
    'other': 'Other',
  };
  const byHand = {
    'custom:1': 'Dev',
    'custom:2': 'Gaming',
    'custom:3': 'Gym',
    'custom:4': 'Family',
    'custom:5': 'Fines',
    'custom:6': 'Aquarium',
    'custom:7': 'Zakat',
  };

  Database old(
    String schema, [
    Map<String, String> mine = byHand,
    Map<String, String> kinds = const {},
  ]) {
    final db = sqlite3.openInMemory()
      ..execute(File('test/fixtures/$schema.sql').readAsStringSync())
      ..execute('PRAGMA foreign_keys = ON')
      ..execute(
        "INSERT INTO accounts(id,name,type,currency,created_at) "
        "VALUES ('bank','Northbank','bank','PKR',1)",
      )
      ..execute(
        'INSERT INTO debts(id,direction,counterparty,principal_minor,'
        "currency,opened_at) VALUES ('loan','lent','Sample Friend',500,'PKR',1)",
      );
    for (final key in const [
      'onboarding_complete',
      'clean_payee_names_v5',
      'dedup_ranking_volatile_v1',
      'drop_background_notices_v1',
      'promote_taught_categories_v1',
      'refresh_stored_evidence_v15',
      'rekey_user_category_rules_v1',
    ]) {
      db.execute("INSERT INTO app_settings VALUES (?,'true')", [key]);
    }
    db.execute(
      "INSERT INTO app_settings VALUES ('view_home_categories','all'),"
      "('view_home_currency','PKR'),"
      "('view_subscription_answers','{\"gym\":true}')",
    );
    var at = 1000;
    for (final MapEntry(key: id, value: name) in {...before, ...mine}.entries) {
      final own = id.startsWith('custom:');
      db.execute('INSERT INTO categories VALUES (?,?,?,1,?,?)', [
        id,
        name,
        'label',
        kinds[id] ?? 'expense',
        own ? 0 : 1,
      ]);
      // One the owner locked, one filed by a rule, and one deleted.
      for (final (row, locked, deleted) in [
        ('locked', 1, null),
        ('ruled', 0, null),
        ('gone', 1, 9),
      ]) {
        db.execute(
          'INSERT INTO transactions(id,kind,amount_minor,currency,occurred_at,'
          'account_id,description,needs_review,locked,origin,category,'
          'category_id,category_rule_id,deleted_at,updated_at,debt_id) '
          "VALUES (?,'expense',?,'PKR',?,'bank','A SHOP',0,?,'automatic',"
          '?,?,?,?,77,?)',
          [
            '$id $row', at * 3, ++at, locked, id, id,
            // Unlocked, it is read again at every start and says so.
            id == 'other' ? 'fallback.other' : 'rule $id',
            deleted, id == 'lent' ? 'loan' : null,
          ],
        );
      }
      db
        ..execute("INSERT INTO category_rules VALUES (?,?,?,'user',1000,5,6)", [
          'rule $id',
          'shop $at',
          id,
        ])
        ..execute('INSERT INTO category_confirmations VALUES (?,?,2,?)', [
          'shop $at',
          id,
          at,
        ])
        // One payee filed under everything, so that merged counts collide.
        ..execute('INSERT INTO category_confirmations VALUES (?,?,3,?)', [
          'everywhere',
          id,
          at,
        ]);
    }
    // Reads like several of them, and was never filed.
    db.execute(
      'INSERT INTO transactions(id,kind,amount_minor,currency,occurred_at,'
      'account_id,description,needs_review,locked,origin,category,category_id) '
      "VALUES ('unfiled','expense',5,'PKR',5,'bank','STEAM GYM TRAFFIC FINE "
      "GAMING DEV FAMILY',0,0,'automatic','other','other')",
    );
    return db;
  }

  List<String> read(Database db, String sql) => [
    for (final row in db.select(sql)) row.values.join('|'),
  ];

  const filed =
      'SELECT t.id, c.name FROM transactions t '
      'JOIN categories c ON c.id = t.category_id ORDER BY t.id';
  const taught =
      'SELECT r.id, normalized_match, c.name, source, priority, created_at, '
      'updated_at FROM category_rules r '
      'JOIN categories c ON c.id = r.category_id ORDER BY r.id';
  const counted =
      'SELECT normalized_match, c.name, seen, updated_at '
      'FROM category_confirmations n JOIN categories c ON c.id = n.category_id '
      'ORDER BY 1, 2';

  Map<String, List<String>> named(Database db) => {
    for (final sql in [filed, taught, counted])
      sql: [
        for (final line in read(db, sql))
          line.replaceAll(
            'Subscriptions & digital services',
            'Digital services',
          ),
      ]..sort(),
  };

  List<String> everything(Database db) => [
    for (final table in read(
      db,
      "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY 1",
    ))
      for (final row in read(db, 'SELECT * FROM "$table" ORDER BY 1, 2'))
        '$table $row',
  ];

  for (final schema in ['schema_0_10_3', 'schema_0_11_1']) {
    group('from $schema', () {
      test('every entry, rule and count keeps its category', () {
        final db = old(schema);
        final columns = [
          for (final row in db.select('PRAGMA table_info(transactions)'))
            if (!const {
              'category',
              'category_id',
              'category_rule_id',
            }.contains(row['name']))
              row['name'],
        ].join(',');
        final money = 'SELECT $columns FROM transactions ORDER BY id';
        final rows = read(db, money);
        final settings = read(db, 'SELECT * FROM app_settings');
        final was = named(db);
        final ruled = read(
          db,
          'SELECT id, category_rule_id FROM transactions '
          "WHERE id != 'unfiled' ORDER BY id",
        );

        final ledger = LocalLedger.openForTests(db);
        addTearDown(ledger.close);

        expect(read(db, money), rows);
        expect(named(db), was);
        expect(
          read(
            db,
            'SELECT id, category_rule_id FROM transactions '
            "WHERE id != 'unfiled' ORDER BY id",
          ),
          ruled,
        );
        expect(read(db, 'SELECT * FROM app_settings'), containsAll(settings));
        expect(ledger.transactionCategories()['unfiled'], 'Other');
        expect(
          read(
            db,
            "SELECT id FROM categories WHERE id LIKE 'custom:%' ORDER BY id",
          ),
          ['custom:6', 'custom:7'],
          reason: 'only the five were taken in',
        );
        expect(
          read(db, "SELECT 1 FROM transactions WHERE category != category_id"),
          isEmpty,
        );
        expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      });

      test('a second start changes nothing', () {
        final db = old(schema);
        final ledger = LocalLedger.openForTests(db);
        addTearDown(ledger.close);
        final once = everything(db);
        ledger.rerunMigrationsForTests();
        expect(everything(db), once);
      });
    });
  }

  test('no category changes colour where all five were made by hand', () {
    final names = [
      ...before.values.toList()..sort(),
      ...byHand.values.toList()..sort(),
    ];
    final was = CategoryTones(known: names);
    final ledger = LocalLedger.openForTests(old('schema_0_11_1'));
    addTearDown(ledger.close);
    final now = CategoryTones(
      known: ledger.categories().map((item) => item.name),
    );
    for (final name in names) {
      expect(
        now.slotOf(
          name.startsWith('Subscriptions') ? 'Digital services' : name,
        ),
        was.slotOf(name),
        reason: name,
      );
    }
  });

  test(
    'where none was made, they appear and the built-in ones keep theirs',
    () {
      final ledger = LocalLedger.openForTests(old('schema_0_11_1', const {}));
      addTearDown(ledger.close);
      final names = ledger.categories().map((item) => item.name).toList();
      expect(names.skip(before.length), [
        'Dev',
        'Family',
        'Fines',
        'Gaming',
        'Gym',
      ]);
      expect(
        names[(before.values.toList()..sort()).indexWhere(
          (name) => name.startsWith('Subscriptions'),
        )],
        'Digital services',
      );
    },
  );

  test('two of one name become one, with what both had', () {
    final db = old(
      'schema_0_11_1',
      const {
        'custom:a': 'gym',
        'custom:b': ' GYM ',
        'custom:c': 'Gym',
        // The name the digital one is about to take.
        'custom:d': 'Digital  Services',
      },
      const {'custom:b': 'income'},
    );
    final ledger = LocalLedger.openForTests(db);
    addTearDown(ledger.close);
    final all = ledger.categories();
    expect(all.where((item) => item.id.startsWith('custom:')), isEmpty);
    expect(all.singleWhere((item) => item.name == 'Gym').id, 'gym');
    expect(all.singleWhere((item) => item.id == 'gym').kind, 'both');
    expect(
      read(
        db,
        "SELECT category_id, count(*) FROM transactions "
        "WHERE category_id IN ('gym','subscriptions') GROUP BY 1",
      ),
      ['gym|9', 'subscriptions|6'],
    );
    expect(
      read(
        db,
        'SELECT category_id, seen FROM category_confirmations '
        "WHERE normalized_match = 'everywhere' "
        "AND category_id IN ('gym','subscriptions') ORDER BY 1",
      ),
      ['gym|9', 'subscriptions|6'],
    );
    expect(
      read(db, "SELECT count(*) FROM category_rules WHERE category_id = 'gym'"),
      ['3'],
    );
  });

  test('stopping half way leaves the ledger as it was', () {
    final db = old('schema_0_11_1')
      ..execute(
        'CREATE TEMP TRIGGER stop BEFORE DELETE ON categories '
        "WHEN OLD.id = 'custom:3' BEGIN SELECT RAISE(ABORT, 'died'); END",
      );
    final was = named(db);
    expect(() => LocalLedger.openForTests(db), throwsA(isA<SqliteException>()));
    expect(
      read(db, "SELECT name FROM categories WHERE id LIKE 'custom:%'").toSet(),
      byHand.values.toSet(),
    );
    db.execute('DROP TRIGGER stop');
    final ledger = LocalLedger.openForTests(db);
    addTearDown(ledger.close);
    expect(named(db), was);
  });

  test('they are built in: found by name, and not removable', () {
    final ledger = LocalLedger.openForTests(old('schema_0_11_1'));
    addTearDown(ledger.close);
    expect(ledger.addCategory(' fines ').id, 'fines');
    ledger.removeCategory('fines');
    expect(ledger.transactionCategories()['custom:5 locked'], 'Fines');
    // What was taught still answers.
    final match = ledger
        .classifyDescription(
          text: 'shop ${1000 + (before.length + 3) * 3}',
          kind: TransactionKind.expense,
        )
        .categoryId;
    expect(match, 'gym');
  });
}
