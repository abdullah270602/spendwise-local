import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/core/debt_kind.dart';
import 'package:spendwise/data/ledger_backup.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:sqlite3/sqlite3.dart';

const _password = 'it\'s a "long" one ü';

/// The key is made once for each phone, so a phone here is a folder and a key.
Future<LocalLedger> _phone(Directory at, String key) {
  FlutterSecureStorage.setMockInitialValues({
    'spendwise_sqlcipher_key_v1': key * 32,
  });
  return LocalLedger.openFileForTests(p.join(at.path, 'spendwise.db'));
}

/// Every row of every table, as text.
Map<String, List<String>> _rows(LocalLedger ledger) => {
  for (final MapEntry(:key, :value) in ledger.everyRowForTests().entries)
    key: [for (final row in value) '$row']..sort(),
};

void _fill(LocalLedger ledger) {
  final bank = ledger.addAccount(
    name: 'Everyday',
    type: AccountType.bank,
    openingBalanceMinor: 5000000,
    accountSuffix: '4821',
  );
  ledger.completeOnboarding();
  for (var i = 1; i <= 40; i++) {
    ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 1000 * i,
      occurredAt: DateTime.utc(2026, 9, i % 28 + 1, 9),
      accountId: bank,
      description: 'Valley Mart $i',
      note: 'a note',
    );
  }
  final lent = ledger.addManualTransaction(
    kind: TransactionKind.expense,
    amountMinor: 250000,
    occurredAt: DateTime.utc(2026, 9, 4),
    accountId: bank,
    description: 'To Sana',
  );
  ledger
    ..openDebt(
      transactionId: lent,
      kind: DebtKind.lent,
      counterparty: 'Sana',
      note: 'For the deposit',
    )
    ..setOwnNames(['Sample Owner'])
    ..setViewPreference('palette', 'slate')
    ..setViewPreference('subscription_answers', '{"a":"b"}')
    ..setViewPreference('lock_pin', 'SECRET-PIN-HASH')
    ..setViewPreference('lock_pin_length', '4')
    ..ingestNotification({
      'packageName': 'com.example.bank',
      'notificationKey': 'one',
      'snapshotHash': 'one',
      'title': 'Northbank',
      'text':
          'PKR 900.00 debited from A/C ****4821 at VALLEY MART. '
          'Avl Bal PKR 58,120.00',
      'postedAt': DateTime.utc(2026, 9, 20).millisecondsSinceEpoch,
    });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory room, old, fresh;
  setUp(() {
    room = Directory.systemTemp.createTempSync('spendwise-backup');
    old = Directory(p.join(room.path, 'old'))..createSync();
    fresh = Directory(p.join(room.path, 'fresh'))..createSync();
  });
  tearDown(() => room.deleteSync(recursive: true));

  /// A saved backup of the filled ledger, and that ledger's rows.
  Future<(String, Map<String, List<String>>)> saved() async {
    final ledger = await _phone(old, 'ab');
    _fill(ledger);
    final file = p.join(room.path, 'mine.backup');
    final made = await ledger.backUp(_password, (at) async {
      File(at).copySync(file);
      return true;
    });
    expect(made!.entries, ledger.snapshot().transactions.length);
    final rows = _rows(ledger);
    ledger.close();
    return (file, rows);
  }

  Matcher fails(BackupProblem problem) => throwsA(
    isA<BackupException>().having((it) => it.problem, 'problem', problem),
  );

  /// The same header over other contents, as a crafted file would have it.
  void wrap(String body, String out) {
    final bytes = File(body).readAsBytesSync();
    File(out).writeAsBytesSync([
      ...ascii.encode('SPENDWISE BACKUP 1\n'),
      ...sha256.convert(bytes).bytes,
      ...bytes,
    ]);
  }

  void craft(String out, void Function(Database db) make) {
    final body = p.join(room.path, 'crafted.db');
    final db = sqlite3.open(body);
    db.execute('PRAGMA key = "$_password2"');
    make(db);
    db.close();
    wrap(body, out);
  }

  test('every row of every table comes back on another phone', () async {
    final (file, before) = await saved();
    final phone = await _phone(fresh, 'cd');

    final inside = await phone.lookInto(file, _password);
    expect(inside.entries, 42);
    expect(inside.accounts, 2, reason: 'the bank and the cash pocket');
    expect(inside.openLoans, 1);
    expect(phone.snapshot().transactions, isEmpty, reason: 'only looked at');

    final empty = phone.book;
    await phone.restore(file, _password);
    expect(
      identical(phone.book, empty),
      isFalse,
      reason: 'what Home remembers of the old one is not kept in this one',
    );
    final after = _rows(phone);
    expect(after.keys, before.keys);
    for (final table in before.keys) {
      if (table == 'app_settings') continue;
      expect(after[table], before[table], reason: table);
    }
    expect(phone.ownNames, ['Sample Owner']);
    expect(phone.viewPreference('palette'), 'slate');
    expect(phone.viewPreference('subscription_answers'), '{"a":"b"}');
    expect(
      DateTime.parse(phone.viewPreference(backupSavedAt)!),
      inside.savedAt,
    );
    expect(phone.debts().single.note, 'For the deposit');

    // And it goes on being a ledger, under this phone's own key.
    phone.close();
    final again = await _phone(fresh, 'cd');
    expect(again.snapshot().transactions, hasLength(42));
    again.close();
  });

  test('the app goes on with what came back', () async {
    final old_ = await _phone(old, 'ab');
    _fill(old_);
    final from = SpendWiseController.forTests(old_);
    const documents = MethodChannel('com.spendwise.app/documents');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final file = p.join(room.path, 'mine.backup');
    MethodCall? asked;
    messenger.setMockMethodCallHandler(documents, (call) async {
      asked = call;
      File((call.arguments as Map)['path'] as String).copySync(file);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    expect(from.canRestore, isFalse);
    expect(await from.saveBackup(_password), isNotNull);
    expect((asked!.arguments as Map)['name'], endsWith('.backup'));
    expect(from.viewPreference(backupSavedAt), isNotNull);
    old_.close();

    final phone = await _phone(fresh, 'cd');
    final to = SpendWiseController.forTests(phone);
    addTearDown(phone.close);
    expect(to.canRestore, isTrue);
    expect(to.transactions, isEmpty);
    await to.restoreBackup(file, _password);
    expect(to.transactions, hasLength(42));
    expect(to.onboardingComplete, isTrue);
    expect(to.canRestore, isFalse);
    expect(to.accounts.map((it) => it.name), contains('Everyday'));
  });

  test('the PIN stays on the phone it was set on', () async {
    final (file, _) = await saved();
    final body = p.join(room.path, 'body.db');
    File(body).writeAsBytesSync(File(file).readAsBytesSync().sublist(19 + 32));
    final db = sqlite3.open(body)
      ..execute('PRAGMA key = "${_password.replaceAll('"', '""')}"');
    expect(
      db.select("SELECT key FROM app_settings WHERE key LIKE '%lock%'"),
      isEmpty,
    );
    db.close();

    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    phone.setViewPreference('lock_pin', 'THIS-PHONE');
    await phone.restore(file, _password);
    expect(phone.viewPreference('lock_pin'), 'THIS-PHONE');
    expect(phone.viewPreference('lock_pin_length'), isNull);
  });

  test('nothing is readable in the file, nor left beside the ledger', () async {
    final (file, _) = await saved();
    final text = latin1.decode(File(file).readAsBytesSync());
    for (final word in ['SQLite format', 'Valley', 'VALLEY', 'SECRET-PIN']) {
      expect(text, isNot(contains(word)));
    }
    expect(text, isNot(contains(_password)));
    expect(old.listSync().map((it) => p.basename(it.path)), ['spendwise.db']);
  });

  test('the password it was locked with is the only one', () async {
    final (file, _) = await saved();
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    await expectLater(
      phone.lookInto(file, 'something else'),
      fails(BackupProblem.wrongPassword),
    );
    await expectLater(
      phone.restore(file, 'something else'),
      fails(BackupProblem.wrongPassword),
    );
    expect(phone.isEmpty, isTrue);
    expect(
      backupWorkshop(p.join(fresh.path, 'spendwise.db')).existsSync(),
      isFalse,
    );
  });

  test('a short password is refused before anything is written', () async {
    final ledger = await _phone(old, 'ab');
    addTearDown(ledger.close);
    for (final password in ['', 'seven77']) {
      await expectLater(
        ledger.backUp(password, (_) async => fail('was handed over')),
        fails(BackupProblem.shortPassword),
      );
    }
    expect(ledger.viewPreference(backupSavedAt), isNull);
  });

  test('one that was not kept does not count as saved', () async {
    final ledger = await _phone(old, 'ab');
    addTearDown(ledger.close);
    expect(await ledger.backUp(_password, (_) async => false), isNull);
    await expectLater(
      ledger.backUp(_password, (_) async => throw StateError('full')),
      throwsStateError,
    );
    expect(ledger.viewPreference(backupSavedAt), isNull);
    expect(
      backupWorkshop(p.join(old.path, 'spendwise.db')).existsSync(),
      isFalse,
    );
  });

  test('a file that is no backup, and one that arrived in pieces', () async {
    final (file, _) = await saved();
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    final odd = File(p.join(room.path, 'odd.backup'));
    Future<void> says(List<int> bytes, BackupProblem problem) async {
      odd.writeAsBytesSync(bytes);
      await expectLater(LocalLedger.checkBackupFile(odd.path), fails(problem));
      await expectLater(phone.restore(odd.path, _password), fails(problem));
      expect(phone.isEmpty, isTrue);
    }

    final whole = File(file).readAsBytesSync();
    await says(const [], BackupProblem.notABackup);
    await says(
      utf8.encode('{"format":"spendwise-export"}' * 9),
      BackupProblem.notABackup,
    );
    await says(whole.sublist(0, whole.length - 4096), BackupProblem.damaged);
    await says([...whole]..[whole.length ~/ 2] ^= 1, BackupProblem.damaged);
    await says([...whole]..[17] = 0x32, BackupProblem.newer);
  });

  test('one from a newer SpendWise is not guessed at', () async {
    final out = p.join(room.path, 'newer.backup');
    craft(out, (db) {
      db.execute('CREATE TABLE accounts(id TEXT)');
      db.userVersion = ledgerSchemaVersion + 1;
    });
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    await expectLater(
      phone.restore(out, _password2),
      fails(BackupProblem.newer),
    );
  });

  test('a file with something in it that acts by itself is refused', () async {
    final schema = File('test/fixtures/schema_0_11_1.sql').readAsStringSync();
    for (final odd in [
      'CREATE TRIGGER t AFTER INSERT ON accounts BEGIN '
          'DELETE FROM transactions; END',
      'CREATE VIEW v AS SELECT * FROM accounts',
      'DROP TABLE debt_settlements',
    ]) {
      final out = p.join(room.path, 'crafted.backup');
      craft(out, (db) {
        db
          ..execute(schema)
          ..execute(odd);
      });
      final phone = await _phone(fresh, 'cd');
      await expectLater(
        phone.restore(out, _password2),
        fails(BackupProblem.damaged),
        reason: odd,
      );
      expect(phone.isEmpty, isTrue);
      phone.close();
      File(p.join(room.path, 'crafted.db')).deleteSync();
    }
  });

  test('a backup of an older schema is brought up to date', () async {
    final out = p.join(room.path, 'older.backup');
    craft(out, (db) {
      db
        ..execute(File('test/fixtures/schema_0_11_1.sql').readAsStringSync())
        ..execute(
          'INSERT INTO accounts(id,name,type,currency,created_at) '
          "VALUES ('a','Everyday','bank','PKR',1)",
        )
        ..execute(
          'INSERT INTO transactions(id,kind,amount_minor,currency,occurred_at,'
          'account_id,needs_review,locked,origin) '
          "VALUES ('t','expense',4500,'PKR',2,'a',0,1,'manual')",
        )
        ..execute(
          "INSERT INTO app_settings VALUES ('view_$backupSavedAt',"
          "'2026-12-12T08:00:00.000Z')",
        )
        ..userVersion = 3;
    });
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    await phone.restore(out, _password2);
    expect(phone.snapshot().accountBalanceMinor('a'), -4500);
    expect(
      phone.everyRowForTests()['debt_settlements'],
      isEmpty,
      reason: 'there, and readable',
    );
  });

  test('it never replaces a ledger with an entry or a loan in it', () async {
    final (file, _) = await saved();
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    final bank = phone.addAccount(name: 'Mine', type: AccountType.bank);
    expect(phone.isEmpty, isTrue, reason: 'an account alone is no history');
    final id = phone.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 100,
      occurredAt: DateTime.utc(2026, 9, 1),
      accountId: bank,
    );
    await expectLater(
      phone.restore(file, _password),
      fails(BackupProblem.notEmpty),
    );
    phone.deleteTransaction(id);
    await expectLater(
      phone.restore(file, _password),
      fails(BackupProblem.notEmpty),
      reason: 'its undo may still be on screen',
    );
    expect(phone.snapshot().accounts.map((it) => it.name), contains('Mine'));
  });

  test('alerts read on the new phone are kept', () async {
    final (file, _) = await saved();
    final phone = await _phone(fresh, 'cd');
    addTearDown(phone.close);
    phone.ingestNotification({
      'packageName': 'com.example.bank',
      'notificationKey': 'two',
      'snapshotHash': 'two',
      'title': 'Northbank',
      'text': 'PKR 750.00 debited from A/C ****4821 at CORNER BAKERY.',
      'postedAt': DateTime.utc(2026, 10, 2).millisecondsSinceEpoch,
    });
    expect(phone.isEmpty, isTrue, reason: 'no account to put it on yet');
    await phone.restore(file, _password);
    expect(phone.snapshot().transactions, hasLength(43));
    expect(
      phone.snapshot().transactions.map((it) => it.amount.minorUnits),
      contains(75000),
    );
  });

  test(
    'dying before the last step leaves the old ledger, and no scraps',
    () async {
      final (file, _) = await saved();
      final phone = await _phone(fresh, 'cd');
      phone.addAccount(name: 'Mine', type: AccountType.bank);
      phone.close();
      final path = p.join(fresh.path, 'spendwise.db');
      // Everything up to the rename, and then nothing.
      final folder = backupWorkshop(path)..createSync();
      stageBackup(
        file: file,
        password: _password,
        staged: p.join(folder.path, 'staged.db'),
        ledgerKey: 'cd' * 32,
        lock: const {},
      );
      expect(folder.listSync(), isNotEmpty);

      final again = await _phone(fresh, 'cd');
      addTearDown(again.close);
      expect(again.snapshot().accounts.map((it) => it.name), contains('Mine'));
      expect(folder.existsSync(), isFalse);
    },
  );

  test(
    'a ledger that cannot be moved into place leaves the old one open',
    () async {
      final (file, _) = await saved();
      final phone = await _phone(fresh, 'cd');
      addTearDown(phone.close);
      phone.addAccount(name: 'Mine', type: AccountType.bank);
      // Windows will not rename over a file somebody is reading.
      final held = File(p.join(fresh.path, 'spendwise.db')).openSync();
      await expectLater(phone.restore(file, _password), throwsA(anything));
      held.closeSync();
      expect(phone.snapshot().accounts.map((it) => it.name), contains('Mine'));
    },
    skip: Platform.isWindows ? false : 'needs a file that cannot be replaced',
  );
}

const _password2 = 'another password';
