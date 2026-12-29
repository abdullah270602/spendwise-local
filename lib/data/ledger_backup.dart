/// The whole ledger in one locked file, and the way back from it.
///
/// A backup is the SQLCipher ledger itself, copied by `sqlcipher_export` under
/// a key made from the owner's password. Nothing here lists tables, so one
/// added later travels without anybody remembering it. In front of it stands
/// a short plain header: what the file is, and the fingerprint of the rest.
/// That is what lets a file that is not a backup, or arrived in pieces, be
/// told apart from a wrong password, which the cipher alone cannot do.
///
/// Every function here blocks for as long as the cipher takes, and is meant to
/// be called inside `Isolate.run`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// The schema this version writes. A backup with a higher one was made by a
/// newer SpendWise. Raise it with every change to the tables.
const ledgerSchemaVersion = 4;

/// Shorter than this is guessed too quickly to be worth the word "locked".
const backupPasswordLength = 8;

enum BackupProblem {
  notABackup('This is not a SpendWise backup.'),
  damaged('This backup is damaged or incomplete, so it cannot be used.'),
  newer(
    'This backup was made by a newer SpendWise. Update the app, then try '
    'again.',
  ),
  wrongPassword('That is not the password for this backup.'),
  notEmpty(
    'There are already entries here. A backup only comes back into an empty '
    'SpendWise.',
  ),
  shortPassword('Use at least $backupPasswordLength characters.');

  const BackupProblem(this.sentence);
  final String sentence;
}

final class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;

  @override
  String toString() => problem.sentence;
}

/// What a backup holds, counted from the file itself.
typedef BackupContents = ({
  DateTime savedAt,
  int entries,
  int accounts,
  int openLoans,
  int shops,
});

final _magic = ascii.encode('SPENDWISE BACKUP ');
const _format = 0x31; // "1"
final _headerLength = _magic.length + 2 + 32;

/// Settings that belong to the phone and not to the ledger: the PIN and what
/// goes with it. They neither leave with a backup nor arrive with one.
const _lockSettings = r"key LIKE 'view\_lock\_%' ESCAPE '\'";

/// When a backup was made, kept in the backup itself and in the ledger it came
/// from. A view preference, so the screen reads it like any other.
const backupSavedAt = 'backup_saved_at';

void _key(Database db, String key) {
  // PRAGMA takes no parameters, so the quotes are doubled instead.
  db.execute('PRAGMA key = "${key.replaceAll('"', '""')}"');
}

/// The form SQLCipher takes as a key rather than as a password to stretch.
String rawKey(String hex) => "x'$hex'";

void _export(Database from, String to, String key, void Function() then) {
  // An empty key would be written out unlocked.
  if (key.isEmpty) throw const BackupException(BackupProblem.shortPassword);
  from.execute('ATTACH DATABASE ? AS copy KEY ?', [to, key]);
  final version = from.userVersion;
  from.execute('PRAGMA copy.secure_delete = ON');
  // One reading of the whole ledger, even if an alert lands meanwhile.
  from.execute('BEGIN');
  from.select("SELECT sqlcipher_export('copy')");
  from.execute('DELETE FROM copy.app_settings WHERE $_lockSettings');
  then();
  from.execute('PRAGMA copy.user_version = $version');
  from.execute('COMMIT');
  from.execute('DETACH DATABASE copy');
}

/// Writes the ledger at [ledger] to [out], locked with [password], then opens
/// what it wrote and counts it.
BackupContents writeBackup({
  required String ledger,
  required String ledgerKey,
  required String password,
  required String out,
  required DateTime now,
}) {
  if (password.length < backupPasswordLength) {
    throw const BackupException(BackupProblem.shortPassword);
  }
  final body = '$out.body';
  final db = sqlite3.open(ledger);
  final int entries;
  try {
    var counted = 0;
    _key(db, rawKey(ledgerKey));
    db.execute('PRAGMA busy_timeout = 5000');
    _export(db, body, password, () {
      db.execute('INSERT OR REPLACE INTO copy.app_settings VALUES (?,?)', [
        'view_$backupSavedAt',
        now.toUtc().toIso8601String(),
      ]);
      counted = _count(db, _liveEntries);
    });
    entries = counted;
  } finally {
    db.close();
  }
  final bytes = File(body).readAsBytesSync();
  File(out).writeAsBytesSync([
    ..._magic,
    _format,
    0x0A,
    ...sha256.convert(bytes).bytes,
    ...bytes,
  ], flush: true);
  File(body).deleteSync();

  final written = readBackup(file: out, password: password);
  if (written.entries != entries) {
    throw const BackupException(BackupProblem.damaged);
  }
  return written;
}

/// Opens [file] with [password] and says what is in it, changing nothing.
BackupContents readBackup({required String file, required String password}) =>
    _opened(file, password, _contents);

/// Whether [file] is a whole backup this version can read, asked before the
/// password is.
void checkBackup(String file) => _body(File(file));

Uint8List _body(File file) {
  final bytes = file.readAsBytesSync();
  final magic = _magic.length;
  bool starts() {
    for (var i = 0; i < magic; i++) {
      if (bytes[i] != _magic[i]) return false;
    }
    return true;
  }

  if (bytes.length < _headerLength || !starts()) {
    throw const BackupException(BackupProblem.notABackup);
  }
  if (bytes[magic] != _format || bytes[magic + 1] != 0x0A) {
    throw const BackupException(BackupProblem.newer);
  }
  final body = Uint8List.sublistView(bytes, _headerLength);
  final said = bytes.sublist(magic + 2, _headerLength);
  final read = sha256.convert(body).bytes;
  for (var i = 0; i < said.length; i++) {
    if (said[i] != read[i]) throw const BackupException(BackupProblem.damaged);
  }
  return body;
}

T _opened<T>(String file, String password, T Function(Database db) read) {
  final body = _body(File(file));
  final copy = '$file.open';
  File(copy).writeAsBytesSync(body, flush: true);
  final db = sqlite3.open(copy);
  try {
    _key(db, password);
    // The file is somebody else's until it has been checked.
    db.execute('PRAGMA trusted_schema = OFF');
    try {
      db.select('SELECT count(*) FROM sqlite_master');
    } on SqliteException catch (error) {
      if (error.resultCode != SqlError.SQLITE_NOTADB) rethrow;
      throw const BackupException(BackupProblem.wrongPassword);
    }
    if (db.userVersion > ledgerSchemaVersion) {
      throw const BackupException(BackupProblem.newer);
    }
    try {
      _verify(db);
      return read(db);
    } on SqliteException {
      throw const BackupException(BackupProblem.damaged);
    }
  } finally {
    db.close();
    File(copy).deleteSync();
  }
}

/// A ledger is tables and indexes. Anything in the file that could act on its
/// own is refused rather than carried across.
void _verify(Database db) {
  final things = db.select('SELECT type, name, sql FROM sqlite_master');
  final odd = things.any(
    (row) =>
        !const {'table', 'index'}.contains(row['type']) ||
        (row['sql'] as String? ?? '').toUpperCase().contains('VIRTUAL TABLE'),
  );
  final tables = {
    for (final row in things)
      if (row['type'] == 'table') row['name'] as String,
  };
  final whole = tables.containsAll(const {
    'accounts',
    'app_settings',
    'category_rules',
    'debts',
    'debt_settlements',
    'event_candidates',
    'raw_observations',
    'transactions',
  });
  if (odd ||
      !whole ||
      db.select('PRAGMA integrity_check').first.values.first != 'ok') {
    throw const BackupException(BackupProblem.damaged);
  }
}

const _liveEntries =
    'SELECT count(*) FROM transactions WHERE deleted_at IS NULL';

int _count(Database db, String sql) => db.select(sql).first.values.first as int;

BackupContents _contents(Database db) {
  final said = db
      .select(
        "SELECT value FROM app_settings WHERE key = 'view_$backupSavedAt'",
      )
      .firstOrNull?['value'];
  final savedAt = DateTime.tryParse(said as String? ?? '');
  if (savedAt == null) throw const BackupException(BackupProblem.damaged);
  return (
    savedAt: savedAt,
    entries: _count(db, _liveEntries),
    accounts: _count(db, 'SELECT count(*) FROM accounts WHERE archived = 0'),
    openLoans: _count(db, 'SELECT count(*) FROM debts WHERE closed_at IS NULL'),
    shops: _count(
      db,
      "SELECT count(*) FROM category_rules WHERE source = 'user'",
    ),
  );
}

/// Unlocks [file] into [staged], a ledger under this phone's own key.
///
/// [lock] is the PIN this phone already has, if any, which stays.
void stageBackup({
  required String file,
  required String password,
  required String staged,
  required String ledgerKey,
  required Map<String, String> lock,
}) => _opened(file, password, (db) {
  _export(db, staged, rawKey(ledgerKey), () {
    for (final MapEntry(:key, :value) in lock.entries) {
      db.execute('INSERT OR REPLACE INTO copy.app_settings VALUES (?,?)', [
        key,
        value,
      ]);
    }
  });
});

/// The lock's own rows in [db].
Map<String, String> lockSettings(Database db) => {
  for (final row in db.select(
    'SELECT key, value FROM app_settings WHERE $_lockSettings',
  ))
    row['key'] as String: row['value'] as String,
};

/// Where a backup is put together and taken apart, beside [ledger]. Only ever
/// holds locked files, and is emptied whenever the ledger is opened.
Directory backupWorkshop(String ledger) => Directory(
  p.join(p.dirname(ledger), '${p.basenameWithoutExtension(ledger)}-backup'),
);
