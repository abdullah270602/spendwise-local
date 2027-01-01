import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../core/now.dart';
import '../core/debt_kind.dart';
import '../core/notification_noise.dart';
import '../core/perf.dart';
import '../domain/domain.dart';
import '../domain/parsing/parser_definition_codec.dart';
import 'bank_check.dart';
import 'ledger_backup.dart';
import 'parser_health.dart';

final class StoredSource {
  const StoredSource({
    required this.id,
    required this.kind,
    required this.displayName,
    required this.enabled,
    this.packageName,
    this.senderPattern,
    this.institutionName,
    this.iconPng,
    this.lastEventAt,
  });

  final String id;
  final String kind;
  final String displayName;
  final bool enabled;
  final String? packageName;
  final String? senderPattern;
  final String? institutionName;
  final Uint8List? iconPng;
  final DateTime? lastEventAt;
}

final class StoredCategory {
  const StoredCategory({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    required this.kind,
  });

  final String id;
  final String name;
  final String iconKey;
  final int colorValue;
  final String kind;
}

final class StoredEvidence {
  const StoredEvidence({
    required this.id,
    required this.observedAt,
    required this.sourceName,
    required this.sourceKind,
    required this.rawTitle,
    required this.rawBody,
    required this.parserId,
    required this.parserVersion,
    required this.confidence,
    required this.reasonCodes,
    required this.payloadJson,
    this.reference,
  });

  final String id;
  final DateTime observedAt;
  final String sourceName;
  final String sourceKind;
  final String? rawTitle;
  final String rawBody;
  final String parserId;
  final int parserVersion;
  final int confidence;
  final List<String> reasonCodes;
  final String payloadJson;
  final String? reference;
}

/// Why a captured notification never became a transaction, grouped so the
/// user can act on it. A single "N observations need setup" total says
/// nothing about which app to fix.
final class UnparsedSourceSummary {
  const UnparsedSourceSummary({
    required this.packageName,
    required this.displayName,
    required this.count,
    required this.needsAccount,
    this.reason,
  });

  final String? packageName;
  final String displayName;
  final int count;

  /// The most common parser explanation for this group, so the card can say
  /// what actually went wrong instead of only how many.
  final String? reason;

  /// True when the source has no account attached, which the user can fix in
  /// one step. Otherwise the text simply isn't a transaction SpendWise can
  /// read, and dismissing is the honest option.
  final bool needsAccount;
}

/// One captured notification, exactly as it arrived. Review can summarise
/// alerts into rules, but the user must always be able to read the raw text
/// SpendWise made its decision from.
/// One amount that moved on a loan: what it began with, or something since.
final class DebtMove {
  const DebtMove({
    required this.at,
    required this.amountMinor,
    required this.wentToThem,
    required this.began,
    required this.byHand,
    this.transactionId,
  });

  /// When the money moved, which for an entry is the entry's own date and not
  /// the day it was attached.
  final DateTime at;
  final int amountMinor;
  final bool wentToThem;
  final bool began;

  /// Typed in as an amount, for cash, with no entry behind it.
  final bool byHand;

  /// The entry, while it is still there.
  final String? transactionId;
}

/// Money that left but is still yours, or arrived but is not.
///
/// A loan is the one thing a ledger built on bank alerts cannot see: the alert
/// for "PKR 20,000 sent to a friend" is identical to the alert for buying a
/// phone. Only the person knows which it was, so this is marked by hand -- and
/// once marked, it stops counting as spending, because it is coming back.
final class StoredDebt {
  const StoredDebt({
    required this.id,
    required this.kind,
    required this.counterparty,
    required this.principalMinor,
    required this.settledMinor,
    this.settledByHandMinor = 0,
    required this.currency,
    required this.openedAt,
    this.note,
    this.closedAt,
    this.openingTransactionId,
    this.isTotal = false,
    this.handNetMinor = 0,
  });

  final String id;

  /// Whether this is one running total for a person, that amounts have been
  /// joined to, and not a single loan with repayments.
  ///
  /// Money goes both ways in one. [principalMinor] is then whichever side is
  /// larger and [settledMinor] the other, so what is left between them is what
  /// is owed, and [kind] says by whom: it turns over when the total crosses
  /// zero.
  final bool isTotal;

  /// What was recorded on a total by hand: positive went to them, negative
  /// came from them. Nought on an ordinary loan, which has
  /// [settledByHandMinor].
  final int handNetMinor;

  /// Whose money it was and which way it moved. Replaced a bool that could
  /// only say "lent or borrowed", which had no room for money the user is
  /// merely holding for somebody else.
  final DebtKind kind;

  /// True when the user lent the money out. Kept because most of the app only
  /// ever asked this one question of a debt.
  bool get lent => kind.owedToUser;

  /// True when the money is in the account but is not the user's to spend.
  bool get isHeld => kind == DebtKind.holding;
  final String counterparty;
  final int principalMinor;

  /// How much has come back (or been repaid), across any number of payments.
  final int settledMinor;

  /// How much of [settledMinor] was recorded as a bare amount, with no entry
  /// behind it.
  ///
  /// That is the right record for cash, which sends no alert. It is the wrong
  /// one for money that arrived in an account, because the entry is still
  /// sitting in the ledger being counted as income -- the loan says the money
  /// came home and the month says it was earned. This is what makes that
  /// correctable after the fact.
  final int settledByHandMinor;
  final String currency;
  final DateTime openedAt;
  final String? note;
  final DateTime? closedAt;
  final String? openingTransactionId;

  int get outstandingMinor {
    final left = principalMinor - settledMinor;
    return left < 0 ? 0 : left;
  }

  bool get isSettled => closedAt != null || outstandingMinor == 0;
}

final class StoredAlert {
  const StoredAlert({
    required this.id,
    required this.observedAt,
    required this.title,
    required this.body,
    required this.sourceLabel,
    required this.packageName,
    required this.status,
    this.reason,
    this.accountId,
    this.accountName,
  });

  final String id;
  final DateTime observedAt;
  final String title;
  final String body;
  final String sourceLabel;
  final String? packageName;

  /// 'parsed', 'review', 'error' or 'ignored'.
  final String status;
  final String? reason;
  final String? accountId;
  final String? accountName;

  bool get reachedLedger => status == 'parsed';
}

/// What a correction taught the app, so the app can say so.
///
/// Filing the same payee under the same category three times writes a
/// standing rule and every filing after that is automatic. That has been
/// true since the feature shipped and nothing on screen has ever mentioned
/// it: the counter was read by no view model and no widget, so a person
/// correcting the same shop for months had no way to tell whether it was
/// landing. It was not — a parser bug was dropping the payee — and the
/// silence is why that went unnoticed for months.
final class CategoryLesson {
  const CategoryLesson({
    required this.merchant,
    required this.categoryName,
    required this.seen,
    required this.needed,
  });

  /// Who the rule is about, or null when the alert named nobody and there is
  /// therefore nothing to key a rule on. Worth saying out loud rather than
  /// failing quietly, which is the shape the original fault took.
  final String? merchant;

  final String categoryName;

  /// Corrections recorded against this payee and category, including this
  /// one, and how many it takes.
  final int seen;
  final int needed;

  bool get learned => merchant != null && seen >= needed;
}

final class LedgerSnapshot {
  const LedgerSnapshot({
    required this.accounts,
    required this.transactions,
    required this.openingBalances,
    required this.unparsedCount,
    required this.onboardingComplete,
    required this.currencies,
    required this.homeCurrency,
  });

  final List<Account> accounts;
  final List<CanonicalTransaction> transactions;
  final Map<String, int> openingBalances;
  final int unparsedCount;
  final bool onboardingComplete;

  /// The currency every account keeps, archived ones included: putting an
  /// account away does not change what its entries were counted in.
  final Map<String, String> currencies;

  /// The currency that leads. A choice the owner made, or the one stamped for
  /// them, and never read back from whichever account happens to come first.
  final String homeCurrency;

  int get reviewCount =>
      unparsedCount + transactions.where((item) => item.needsReview).length;

  /// What the live accounts keeping [currency] hold between them: all of them,
  /// or only the savings, or only the rest. Never two currencies in one sum.
  int balanceIn(String currency, {bool? savings}) => accounts
      .where(
        (account) =>
            account.currency == currency &&
            (savings == null ||
                savings == (account.type == AccountType.savings)),
      )
      .fold(0, (sum, account) => sum + accountBalanceMinor(account.id));

  int get netWorthMinor => balanceIn(homeCurrency);
  int get spendableBalanceMinor => balanceIn(homeCurrency, savings: false);
  int get savingsBalanceMinor => balanceIn(homeCurrency, savings: true);

  /// What each account held immediately after each entry that touched it,
  /// keyed by entry id and then by account id.
  ///
  /// The point of it is checking. Every figure in this app is derived, and
  /// after enough derivations somebody reasonably stops believing them; a
  /// balance printed beside each entry is the one thing an owner can verify
  /// against their bank without trusting a single sum this app makes.
  ///
  /// Built by walking the entries oldest-first from each account's opening
  /// balance, so the last value for an account is [accountBalanceMinor] by
  /// construction rather than by coincidence -- a test holds those two
  /// together, and if they ever part it is this that is wrong, not the
  /// balance.
  ///
  /// Entries sharing one timestamp are ordered by the same tiebreak the
  /// query uses. Their intermediate values depend on that order; the total
  /// after all of them does not.
  Map<String, Map<String, int>> accountRunningBalances() {
    final running = <String, int>{...openingBalances};
    final result = <String, Map<String, int>>{};
    // `transactions` arrives newest-first, so this reads it from the far end.
    for (final item in transactions.reversed) {
      for (final id in _touched(item)) {
        final effect = effectOn(item, id);
        if (effect == null) continue;
        final now = (running[id] ?? 0) + effect;
        running[id] = now;
        (result[item.id] ??= <String, int>{})[id] = now;
      }
    }
    return result;
  }

  static Set<String> _touched(CanonicalTransaction item) => {
    for (final id
        in item.kind == TransactionKind.transfer
            ? [item.fromAccountId, item.toAccountId]
            : [item.accountId])
      ?id,
  };

  /// What [item] did to one account it touched, or null while nobody has said.
  ///
  /// Five dollars are not five rupees. There is no rate to convert them with
  /// and none is guessed, so an account only moves by a figure in the currency
  /// it keeps; the rest wait for the owner to say what they cost.
  int? effectOn(CanonicalTransaction item, String accountId) {
    final figure = item
        .amountIn(currencies[accountId] ?? homeCurrency)
        ?.minorUnits;
    if (figure == null) return null;
    return switch (item.kind) {
      TransactionKind.expense => item.accountId == accountId ? -figure : 0,
      TransactionKind.income => item.accountId == accountId ? figure : 0,
      TransactionKind.transfer =>
        (item.toAccountId == accountId ? figure : 0) -
            (item.fromAccountId == accountId ? figure : 0),
    };
  }

  /// The currency [item] still needs a figure in, or null when every account
  /// it touched has moved. An entry on no account is held to the home one.
  String? asks(CanonicalTransaction item) {
    final touched = _touched(item);
    final keeps = touched.isEmpty
        ? [homeCurrency]
        : touched.map((id) => currencies[id] ?? homeCurrency);
    return keeps.where((it) => item.amountIn(it) == null).firstOrNull;
  }

  /// Entries whose cost, in the currency of the account they touched, nobody
  /// has said yet. No balance and no total may include one.
  Set<String> get uncountedIds => {
    for (final item in transactions)
      if (asks(item) != null) item.id,
  };

  int accountBalanceMinor(String accountId) => transactions.fold(
    openingBalances[accountId] ?? 0,
    (sum, item) => sum + (effectOn(item, accountId) ?? 0),
  );
}

/// What a cost would do to one account it touches.
///
/// [correctionId] is the first balance correction made on that account after
/// the charge, if there was one: the entry that may already hold the cost.
typedef BalanceMove = ({
  String accountId,
  String currency,
  int beforeMinor,
  int afterMinor,
  String? correctionId,
});

/// What there is to know before a cost is saved.
final class CostPreview {
  const CostPreview({required this.balances, this.matchIds = const []});

  /// Empty when the figure changes no balance.
  final List<BalanceMove> balances;

  /// Entries of exactly this amount already on the same account, newest first
  /// and at most three. One of them is probably the bank's own alert for the
  /// same money.
  final List<String> matchIds;

  bool get hasCorrection => balances.any((it) => it.correctionId != null);
}

/// Why an account cannot keep [currency] instead.
String refusalToKeep(String currency, int entries) =>
    '$entries ${entries == 1 ? 'entry has' : 'entries have'} no $currency '
    'figure, so this account cannot become a $currency one. '
    'Add a $currency account instead.';

/// The ledger is on disk but its key is not where it was left.
///
/// Thrown rather than recovered from, because every recovery available here
/// is worse than stopping: a new key would overwrite the old one and take the
/// database with it, and an unencrypted fallback would defeat the point of
/// the app. The owner is told, and the file stays exactly as it is.
final class LedgerKeyMissingException implements Exception {
  const LedgerKeyMissingException();

  @override
  String toString() =>
      'The ledger is on this device but its encryption key is not. '
      'SpendWise will not replace the key, because that would make the '
      'ledger unreadable for good.';
}

/// The single encrypted, on-device source of truth for SpendWise.
final class LocalLedger {
  LocalLedger._(this._db, this._path);

  static const _keyName = 'spendwise_sqlcipher_key_v1';
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _ids = Uuid();

  /// Replaced once in a ledger's life at most, by [restore].
  Database _db;
  final String _path;

  /// Which ledger is open. Another one once a backup has taken its place.
  Object get book => _db;

  static Future<LocalLedger> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return _openFile(p.join(directory.path, 'spendwise.db'));
  }

  /// As [open], for a ledger a test keeps in a folder of its own.
  @visibleForTesting
  static Future<LocalLedger> openFileForTests(String path) => _openFile(path);

  static Future<LocalLedger> _openFile(String path) async {
    // Whatever a backup or a restore was in the middle of when the app died.
    _clearWorkshop(path);
    final key = await _loadOrCreateKey(
      hasExistingLedger: File(path).existsSync(),
    );
    return _openWith(path, key);
  }

  static LocalLedger _openWith(String path, String key) {
    final db = sqlite3.open(path);
    try {
      // SQLCipher requires keying before any read, including schema inspection.
      db.execute("PRAGMA key = \"x'$key'\"");
      final cipher = db.select('PRAGMA cipher_version');
      if (cipher.isEmpty || cipher.first.values.firstOrNull == null) {
        throw StateError(
          'SQLCipher is unavailable; refusing an unencrypted ledger.',
        );
      }
      db.execute('PRAGMA cipher_memory_security = ON');
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA busy_timeout = 5000');
      db.execute('PRAGMA secure_delete = ON');
      final ledger = LocalLedger._(db, path);
      timed('migrate', ledger._migrate);
      return ledger;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// Test-only in-memory store. Production always uses [open] and verifies
  /// SQLCipher before creating any schema.
  static LocalLedger openInMemoryForTests() {
    final ledger = LocalLedger._(sqlite3.openInMemory(), ':memory:');
    ledger._db.execute('PRAGMA foreign_keys = ON');
    ledger._migrate();
    return ledger;
  }

  /// Opens a database somebody else built, so a test can hand this one the
  /// schema an older release wrote and see what opening it does.
  @visibleForTesting
  static LocalLedger openForTests(Database db) {
    db.execute('PRAGMA foreign_keys = ON');
    return LocalLedger._(db, ':memory:').._migrate();
  }

  @visibleForTesting
  void rerunMigrationsForTests() => _migrate();

  /// Every row there is, by table, so a test can say that none was lost
  /// without keeping a list of tables of its own.
  @visibleForTesting
  Map<String, List<Map<String, Object?>>> everyRowForTests() => {
    for (final table in _db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
    ))
      table['name'] as String: [
        for (final row in _db.select('SELECT * FROM "${table['name']}"'))
          Map.of(row),
      ],
  };

  /// When a transaction row was last written, so a test can tell a row that
  /// was left alone from one that was rebuilt to say the same thing.
  @visibleForTesting
  int? updatedAtForTest(String id) {
    final rows = _db.select(
      'SELECT updated_at FROM transactions WHERE id = ? LIMIT 1',
      [id],
    );
    return rows.isEmpty ? null : rows.first['updated_at'] as int?;
  }

  @visibleForTesting
  void resetDedupMigrationForTests() => _db.execute(
    "DELETE FROM app_settings WHERE key = 'dedup_ranking_volatile_v1'",
  );

  @visibleForTesting
  void resetEvidenceRefreshForTests() => _db.execute(
    "DELETE FROM app_settings WHERE key = 'refresh_stored_evidence_v15'",
  );

  @visibleForTesting
  void resetBackgroundNoticeCleanupForTests() => _db.execute(
    "DELETE FROM app_settings WHERE key = 'drop_background_notices_v1'",
  );

  /// Stores a notice the way builds before the capture filter did, so the
  /// cleanup migration has something to clean up.
  @visibleForTesting
  bool ingestNoticeBypassingFilterForTests(Map<String, Object?> envelope) =>
      _ingestNotification(envelope, reconcile: true, filterNoise: false);

  T runAtomic<T>(T Function() operation) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = operation();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// The key to the ledger, made once and never remade.
  ///
  /// [hasExistingLedger] is the guard, and it is the whole point of this
  /// function. Secure storage can come back empty for reasons that have
  /// nothing to do with the owner: a keystore reset by a system update, a
  /// restore onto a new device, storage the platform decides it can no longer
  /// read. Minting a fresh key in that moment and writing it over the old one
  /// destroys the only key to a database that is still sitting on disk, and
  /// the only copy may be a backup nobody made -- so the money is gone, and
  /// nothing about the app looks broken while it happens.
  ///
  /// A key is therefore only ever made when there is no database to lose.
  /// When there is one and the key has gone missing, this refuses rather than
  /// papers over it: an error the owner can be told about is recoverable by
  /// somebody who still has the file, and an overwrite never is.
  static Future<String> _loadOrCreateKey({
    required bool hasExistingLedger,
  }) async {
    final existing = await _secureStorage.read(key: _keyName);
    if (existing != null && existing.length == 64) return existing;
    if (hasExistingLedger) {
      throw const LedgerKeyMissingException();
    }
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final key = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await _secureStorage.write(key: _keyName, value: key);
    return key;
  }

  void _migrate() {
    _migrateSchema();
    // Cash exists from the moment setup is done, rather than appearing when
    // the first withdrawal arrives. Notes in a pocket are money somebody has
    // whether or not a bank has mentioned them lately, and waiting meant the
    // one place to record cash spending did not exist until an ATM said so.
    //
    // Not before setup, though. Seven places in the app ask whether the owner
    // has any accounts yet -- onboarding's "add your first one" among them --
    // and a cash bucket present from the first launch makes every one of
    // those answers "yes" forever, so a new arrival would never be asked for
    // their bank at all.
    //
    // Creating it changes no figure: an account with nothing in it holds
    // nothing. What decides whether history is rewritten is the routing
    // stamp, which is deliberately a separate thing.
    if (_onboardingComplete()) {
      _stampHomeCurrency();
      _ensureCashAccount(homeCurrency);
    }
  }

  void _migrateSchema() {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        currency TEXT NOT NULL,
        source_package TEXT UNIQUE,
        archived INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS raw_observations (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        external_id TEXT NOT NULL,
        source_package TEXT,
        account_id TEXT REFERENCES accounts(id),
        observed_at INTEGER NOT NULL,
        title TEXT,
        body TEXT NOT NULL,
        parse_status TEXT NOT NULL,
        parse_error TEXT,
        UNIQUE(kind, external_id)
      );
      CREATE TABLE IF NOT EXISTS event_candidates (
        id TEXT PRIMARY KEY,
        observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id),
        direction TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        counterparty TEXT,
        reference TEXT,
        description TEXT,
        confidence REAL NOT NULL
      );
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        account_id TEXT REFERENCES accounts(id),
        from_account_id TEXT REFERENCES accounts(id),
        to_account_id TEXT REFERENCES accounts(id),
        description TEXT,
        needs_review INTEGER NOT NULL,
        locked INTEGER NOT NULL,
        origin TEXT NOT NULL,
        category TEXT,
        deleted_at INTEGER
      );
      -- Deletions the user made, kept apart from the rows themselves.
      -- Reconcile rebuilds automatic transactions from their evidence, so a
      -- marker stored on the row cannot survive it; this can. Ids are derived
      -- from the evidence, so the same alert arriving again lands on the same
      -- id and stays deleted.
      CREATE TABLE IF NOT EXISTS deleted_transactions (
        id TEXT PRIMARY KEY,
        fingerprint TEXT,
        deleted_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS transaction_evidence (
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id),
        PRIMARY KEY(transaction_id, observation_id)
      );
      CREATE TABLE IF NOT EXISTS debts (
        id TEXT PRIMARY KEY,
        direction TEXT NOT NULL CHECK(direction IN ('lent','borrowed')),
        counterparty TEXT NOT NULL,
        principal_minor INTEGER NOT NULL CHECK(principal_minor > 0),
        currency TEXT NOT NULL,
        opened_at INTEGER NOT NULL,
        opening_transaction_id TEXT REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT,
        closed_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS debt_settlements (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
        transaction_id TEXT REFERENCES transactions(id) ON DELETE SET NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        settled_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS raw_status_idx ON raw_observations(parse_status, observed_at);
      CREATE INDEX IF NOT EXISTS candidate_match_idx ON event_candidates(currency, amount_minor, occurred_at);
      CREATE INDEX IF NOT EXISTS transaction_date_idx ON transactions(occurred_at DESC);
    ''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS sources (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK(kind IN ('androidApp','smsSender','csv','manual')),
        display_name TEXT NOT NULL,
        package_name TEXT,
        sender_pattern TEXT,
        institution_name TEXT,
        icon_png BLOB,
        enabled INTEGER NOT NULL DEFAULT 1,
        last_event_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(package_name, sender_pattern)
      );
      CREATE TABLE IF NOT EXISTS account_sources (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
        parser_definition_id TEXT,
        priority INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        PRIMARY KEY(account_id, source_id)
      );
      CREATE TABLE IF NOT EXISTS raw_notification_snapshots (
        id TEXT PRIMARY KEY,
        raw_observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id) ON DELETE CASCADE,
        notification_key TEXT NOT NULL,
        snapshot_sequence INTEGER NOT NULL,
        content_hash TEXT NOT NULL,
        posted_at INTEGER NOT NULL,
        captured_at INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        UNIQUE(notification_key, content_hash)
      );
      CREATE TABLE IF NOT EXISTS financial_evidence (
        id TEXT PRIMARY KEY,
        raw_observation_id TEXT NOT NULL REFERENCES raw_observations(id) ON DELETE CASCADE,
        source_id TEXT REFERENCES sources(id),
        account_id TEXT REFERENCES accounts(id),
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        direction TEXT NOT NULL CHECK(direction IN ('debit','credit')),
        transaction_type TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        counterparty TEXT,
        reference_id TEXT,
        description TEXT,
        parser_id TEXT NOT NULL,
        parser_version INTEGER NOT NULL,
        confidence INTEGER NOT NULL CHECK(confidence BETWEEN 0 AND 100),
        reason_codes_json TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(raw_observation_id, parser_id, parser_version)
      );
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        icon_key TEXT NOT NULL,
        color_value INTEGER NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('expense','income','both')),
        is_system INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS category_rules (
        id TEXT PRIMARY KEY,
        normalized_match TEXT NOT NULL UNIQUE,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
        source TEXT NOT NULL CHECK(source IN ('user','system')),
        priority INTEGER NOT NULL DEFAULT 100,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      -- How often the user has filed a given counterparty under a given
      -- category. Filing something once is a decision about that payment;
      -- doing it repeatedly is a habit, and only a habit earns the right to
      -- answer for transactions the user has not seen yet.
      CREATE TABLE IF NOT EXISTS category_confirmations (
        normalized_match TEXT NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
        seen INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY(normalized_match, category_id)
      );
      CREATE TABLE IF NOT EXISTS parser_definitions (
        id TEXT PRIMARY KEY,
        version INTEGER NOT NULL,
        name TEXT NOT NULL,
        country TEXT,
        institution TEXT,
        source_match_json TEXT NOT NULL,
        rules_json TEXT NOT NULL,
        is_builtin INTEGER NOT NULL DEFAULT 0,
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(id, version)
      );
      CREATE TABLE IF NOT EXISTS import_batches (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        file_sha256 TEXT NOT NULL,
        account_id TEXT NOT NULL REFERENCES accounts(id),
        source_id TEXT REFERENCES sources(id),
        mapping_id TEXT,
        mapping_json TEXT NOT NULL,
        status TEXT NOT NULL,
        row_count INTEGER NOT NULL,
        imported_count INTEGER NOT NULL DEFAULT 0,
        error_count INTEGER NOT NULL DEFAULT 0,
        duplicate_count INTEGER NOT NULL DEFAULT 0,
        started_at INTEGER NOT NULL,
        completed_at INTEGER,
        UNIQUE(file_sha256, account_id)
      );
      CREATE TABLE IF NOT EXISTS import_rows (
        id TEXT PRIMARY KEY,
        batch_id TEXT NOT NULL REFERENCES import_batches(id) ON DELETE CASCADE,
        row_number INTEGER NOT NULL,
        raw_json TEXT NOT NULL,
        normalized_json TEXT,
        status TEXT NOT NULL,
        error_message TEXT,
        raw_observation_id TEXT REFERENCES raw_observations(id),
        UNIQUE(batch_id, row_number)
      );
      CREATE TABLE IF NOT EXISTS csv_mappings (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        account_id TEXT REFERENCES accounts(id) ON DELETE CASCADE,
        header_fingerprint TEXT NOT NULL,
        delimiter TEXT NOT NULL,
        mapping_json TEXT NOT NULL,
        date_format TEXT NOT NULL,
        amount_sign_convention TEXT,
        last_used_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(account_id, header_fingerprint)
      );
      CREATE TABLE IF NOT EXISTS reconciliation_decisions (
        id TEXT PRIMARY KEY,
        decision_type TEXT NOT NULL,
        evidence_ids_json TEXT NOT NULL,
        transaction_id TEXT REFERENCES transactions(id),
        reason TEXT,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS demo_entities (
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        PRIMARY KEY(entity_type, entity_id)
      );
      CREATE INDEX IF NOT EXISTS source_package_idx ON sources(package_name, enabled);
      CREATE INDEX IF NOT EXISTS account_source_idx ON account_sources(source_id, account_id);
      CREATE INDEX IF NOT EXISTS raw_snapshot_key_idx ON raw_notification_snapshots(notification_key, posted_at);
      CREATE INDEX IF NOT EXISTS evidence_match_idx ON financial_evidence(currency, amount_minor, direction, occurred_at);
      CREATE INDEX IF NOT EXISTS import_hash_idx ON import_batches(file_sha256, account_id);
      CREATE INDEX IF NOT EXISTS category_rule_match_idx ON category_rules(priority DESC, normalized_match);
      CREATE INDEX IF NOT EXISTS debt_open_idx ON debts(closed_at, opened_at DESC);
      CREATE INDEX IF NOT EXISTS debt_settlement_idx ON debt_settlements(debt_id);
    ''');

    _addColumn('accounts', 'institution_name', 'TEXT');
    _addColumn('accounts', 'account_suffix', 'TEXT');
    _addColumn(
      'accounts',
      'opening_balance_minor',
      'INTEGER NOT NULL DEFAULT 0',
    );
    _addColumn('accounts', 'updated_at', 'INTEGER');
    _addColumn('raw_observations', 'source_id', 'TEXT REFERENCES sources(id)');
    _addColumn('raw_observations', 'content_hash', 'TEXT');
    _addColumn(
      'raw_observations',
      'import_batch_id',
      'TEXT REFERENCES import_batches(id)',
    );
    _addColumn('raw_observations', 'import_row_number', 'INTEGER');
    _addColumn(
      'raw_observations',
      'payload_json',
      "TEXT NOT NULL DEFAULT '{}'",
    );
    _addColumn(
      'event_candidates',
      'candidate_type',
      "TEXT NOT NULL DEFAULT 'unknown'",
    );
    _addColumn(
      'event_candidates',
      'parser_id',
      "TEXT NOT NULL DEFAULT 'legacy'",
    );
    _addColumn(
      'event_candidates',
      'parser_version',
      'INTEGER NOT NULL DEFAULT 1',
    );
    _addColumn(
      'event_candidates',
      'reasons_json',
      "TEXT NOT NULL DEFAULT '[]'",
    );
    _addColumn('transactions', 'category_id', 'TEXT REFERENCES categories(id)');
    _addColumn('transactions', 'confidence', 'INTEGER NOT NULL DEFAULT 100');
    _addColumn(
      'transactions',
      'reconcile_state',
      "TEXT NOT NULL DEFAULT 'confirmed'",
    );
    _addColumn(
      'transactions',
      'match_reasons_json',
      "TEXT NOT NULL DEFAULT '[]'",
    );
    _addColumn('transactions', 'updated_at', 'INTEGER');
    _addColumn('transactions', 'category_rule_id', 'TEXT');
    _addColumn('transactions', 'note', 'TEXT');
    // The same movement in a second currency. Both or neither, and nothing
    // fills them in for a row that is already here: no old row says two.
    _addColumn('transactions', 'other_amount_minor', 'INTEGER');
    _addColumn('transactions', 'other_currency', 'TEXT');
    // The link that takes a transaction out of the spending figures: it is
    // either the moment a loan was made, or a payment against one.
    _addColumn(
      'transactions',
      'debt_id',
      'TEXT REFERENCES debts(id) ON DELETE SET NULL',
    );
    // Whether the money was ever the user's. A column rather than a third
    // `direction` value because widening that CHECK means rebuilding the
    // debts table, and transactions.debt_id cascades on delete -- a botched
    // rebuild would take real financial history with it. It is also the
    // truer shape: direction is which way the money went, this is whose it
    // was, and the two vary independently.
    _addColumn('debts', 'held', 'INTEGER NOT NULL DEFAULT 0');
    // What the alert says was left in the account. Empty for every alert read
    // before there was anywhere to put it.
    _addColumn('event_candidates', 'stated_balance_minor', 'INTEGER');
    _addColumn('event_candidates', 'stated_balance_currency', 'TEXT');
    // Which way an amount on somebody's running total went: 1 to them, 0 from
    // them. Empty on every repayment of an ordinary loan, whose direction says
    // it, so a loan is a running total once any of its rows has this.
    _addColumn('debt_settlements', 'went_out', 'INTEGER');

    _seedCategories();
    _db.execute('''
      INSERT OR IGNORE INTO sources(
        id,kind,display_name,package_name,enabled,created_at,updated_at
      )
      SELECT 'legacy:' || source_package,'androidApp',source_package,source_package,1,created_at,created_at
      FROM accounts WHERE source_package IS NOT NULL;

      INSERT OR IGNORE INTO account_sources(account_id,source_id,created_at)
      SELECT id,'legacy:' || source_package,created_at
      FROM accounts WHERE source_package IS NOT NULL;
    ''');
    _seedBuiltinParserDefinitions();
    _recategorizeAutomaticTransactions();
    _dedupeRankingVolatileNotificationDuplicates();
    _dropStoredBackgroundNotices();
    _refreshStoredEvidence();
    _repairMachineryInPayeeNames();
    _rekeyUserCategoryRules();
    _promoteTaughtCategories();
    _db.execute('PRAGMA user_version = $ledgerSchemaVersion');
  }

  /// Writes the built-in categories, taking in any the owner had already made
  /// under the same name.
  ///
  /// The owner's becomes the built-in one: what was filed there, what was
  /// learned and how often are moved onto the fixed id, so nothing but the id
  /// differs. The names are unique, which is why theirs steps aside first, and
  /// why all of it happens or none does.
  void _seedCategories() => _atOnce(() {
    String plain(Object? name) =>
        (name as String).trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    const names = {
      'dev': 'dev',
      'gaming': 'gaming',
      'gym': 'gym',
      'family': 'family',
      'fines': 'fines',
      'digital services': 'subscriptions',
    };
    final theirs = [
      for (final row in _db.select(
        "SELECT id, name, kind FROM categories WHERE id LIKE 'custom:%'",
      ))
        if (names[plain(row['name'])] case final into?)
          (id: row['id'] as String, kind: row['kind'] as String, into: into),
    ];
    for (final (:id, kind: _, into: _) in theirs) {
      _db.execute('UPDATE categories SET name = id WHERE id = ?', [id]);
    }
    _db.execute('''
      INSERT OR IGNORE INTO categories(id,name,icon_key,color_value,kind,is_system) VALUES
        ('food','Food & dining','restaurant',4283215696,'expense',1),
        ('groceries','Groceries','shopping_cart',4283215696,'expense',1),
        ('shopping','Shopping','shopping_bag',4294198070,'expense',1),
        ('transport','Transport','directions_car',4280391411,'expense',1),
        ('bills','Bills & utilities','receipt',4294940672,'expense',1),
        ('entertainment','Entertainment','movie',4286208615,'expense',1),
        ('subscriptions','$digitalServices','subscriptions',4288585374,'expense',1),
        ('dev','Dev','terminal',4280391411,'expense',1),
        ('gaming','Gaming','sports_esports',4286208615,'expense',1),
        ('gym','Gym','fitness_center',4283215696,'expense',1),
        ('family','Family','family_restroom',4286208615,'expense',1),
        ('fines','Fines','gavel',4294198070,'expense',1),
        ('health','Health & medical','medical_services',4283215696,'expense',1),
        ('education','Education','school',4280391411,'expense',1),
        ('travel','Travel','flight',4286208615,'expense',1),
        ('personal-care','Self care','self_care',4294198070,'expense',1),
        ('lent','Lent out','call_made',4283215696,'both',1),
        ('borrowed','Borrowed','call_received',4294940672,'both',1),
        ('holding','Held for someone','swap_horiz',4286141768,'both',1),
        ('home','Home','home',4288585374,'expense',1),
        ('insurance','Insurance','verified_user',4280391411,'expense',1),
        ('gifts-charity','Gifts & charity','volunteer_activism',4286208615,'expense',1),
        ('government-tax','Government & taxes','account_balance',4294940672,'expense',1),
        ('cash','Cash withdrawal','payments',4286141768,'expense',1),
        ('fees','Fees','account_balance',4294198070,'expense',1),
        ('income','Income','trending_up',4283215696,'income',1),
        ('transfer','Transfer','swap_horiz',4280391411,'both',1),
        ('balance-adjustment','Balance adjustment','tune',4286141768,'both',1),
        ('other','Other','category',4288585374,'both',1);

      UPDATE categories SET name = 'Between your accounts'
      WHERE id = 'transfer' AND is_system = 1;

      UPDATE categories SET name = 'Self care'
      WHERE id = 'personal-care' AND is_system = 1;

      UPDATE categories SET name = '$digitalServices'
      WHERE id = 'subscriptions' AND is_system = 1;
    ''');
    for (final (:id, :kind, :into) in theirs) {
      // One made while filing income has to go on being offered there.
      _db.execute(
        "UPDATE categories SET kind = 'both' WHERE id = ? AND kind != ?",
        [into, kind],
      );
      for (final column in ['category_id', 'category']) {
        _db.execute('UPDATE transactions SET $column = ? WHERE $column = ?', [
          into,
          id,
        ]);
      }
      _db.execute(
        'UPDATE category_rules SET category_id = ? WHERE category_id = ?',
        [into, id],
      );
      _db.execute(
        '''
        INSERT INTO category_confirmations(
          normalized_match,category_id,seen,updated_at
        ) SELECT normalized_match,?,seen,updated_at
        FROM category_confirmations WHERE category_id = ?
        ON CONFLICT(normalized_match,category_id) DO UPDATE SET
          seen=category_confirmations.seen+excluded.seen,
          updated_at=MAX(category_confirmations.updated_at,excluded.updated_at)
        ''',
        [into, id],
      );
      // Takes the counts just copied with it.
      _db.execute('DELETE FROM categories WHERE id = ?', [id]);
    }
    if (theirs.isNotEmpty) _categoryRulesChanged();
  });

  /// One-time refresh of stored evidence with the current parser.
  ///
  /// A candidate's confidence is recorded when it is first parsed, so parser
  /// improvements never reached evidence already captured. Everything taken
  /// in by the earlier generic parser was recorded just below the threshold
  /// that posts a transaction without asking, which sent every single capture
  /// to the Review inbox. Re-deriving those candidates applies the current
  /// reading — including counterparty and reference extraction the earlier
  /// parser lacked, which also helps transfer matching. Confirmed work is
  /// safe: reconciliation preserves locked and manual transactions.
  void _refreshStoredEvidence() =>
      timed('refreshStoredEvidence', _refreshStoredEvidenceInner);

  void _refreshStoredEvidenceInner() {
    final done = _db.select(
      "SELECT 1 FROM app_settings WHERE key = 'refresh_stored_evidence_v15'",
    );
    if (done.isNotEmpty) return;
    var refreshed = 0;
    var rerouted = 0;
    final profiles = _accountProfiles();
    // Includes captures the old parser could not read: it rejected any text
    // carrying a second amount, which is every bank SMS that quotes a
    // running balance. Deliberately skips 'ignored' — the user dismissed
    // those, and retrying them would undo that.
    // Unrouted rows are included now: a shared source deliberately leaves the
    // account empty rather than guessing, and this pass is the chance to route
    // them from their own text.
    for (final row in _db.select('''
      SELECT * FROM raw_observations
      WHERE kind = 'notification'
        AND parse_status IN ('parsed', 'review', 'error')
      ''')) {
      // Re-attribute first. History was filed by delivering app, so every
      // bank's SMS sat on one account; the transactions built from it were
      // on the wrong account, and same-owner transfers between two real
      // accounts could never pair because both legs looked like one account.
      final routed = const AccountRouter().route(
        text: row['body'] as String? ?? '',
        sender: _storedSender(row['payload_json'] as String?),
        accounts: profiles,
      );
      // Same rule as on ingest: an app attached to a single account keeps
      // its own alerts unless the text names a different account by number.
      // Without this the pass re-attributes every wallet top-up to the bank
      // the wallet happens to mention, and does it again on each upgrade.
      final attached = _singleAccountForSource(row['source_id'] as String?);
      final reroute =
          routed != null && (attached == null || routed.namesAccountNumber);
      final accountId =
          (reroute ? routed.accountId : attached) ??
          row['account_id'] as String?;
      if (reroute && routed.accountId != row['account_id']) {
        _db.execute('UPDATE raw_observations SET account_id = ? WHERE id = ?', [
          routed.accountId,
          row['id'],
        ]);
        rerouted++;
      }
      if (accountId == null) {
        // Nothing to parse against yet, but the text can still be classified,
        // so adverts and codes do not sit in the routing queue forever.
        final triage = _parser.parseDetailed(
          _rawFromRow(row, accountOverride: 'probe'),
        );
        if (triage.status == ParseStatus.unsupported) {
          _db.execute(
            "UPDATE raw_observations SET parse_status = 'ignored', "
            'parse_error = ? WHERE id = ?',
            [triage.reasons.join(' '), row['id']],
          );
        }
        continue;
      }
      final result = _parser.parseDetailed(
        _rawFromRow(row, accountOverride: accountId),
      );
      final candidate = result.candidate;
      if (candidate == null) {
        // A row that used to parse but is now recognised as an advert or a
        // verification code must lose the transaction it produced, or the
        // reclassification would be cosmetic.
        if (result.status == ParseStatus.unsupported) {
          _db.execute(
            'DELETE FROM financial_evidence WHERE raw_observation_id = ?',
            [row['id']],
          );
          _db.execute('DELETE FROM event_candidates WHERE observation_id = ?', [
            row['id'],
          ]);
          refreshed++;
        }
        // Retire alerts that carry no amount at all: they were never
        // transactions, and listing them as "needs setup" buried the few
        // entries that genuinely needed a decision. Keep the explanation
        // current for whatever remains.
        _db.execute(
          'UPDATE raw_observations SET parse_error = ?, parse_status = ? WHERE id = ?',
          [
            result.reasons.join(' '),
            result.status == ParseStatus.unsupported
                ? 'ignored'
                : row['parse_status'],
            row['id'],
          ],
        );
        continue;
      }
      if (row['parse_status'] != 'parsed') {
        _db.execute(
          "UPDATE raw_observations SET parse_status = 'parsed', parse_error = NULL WHERE id = ?",
          [row['id']],
        );
      }
      _insertCandidate(candidate);
      refreshed++;
    }
    debugPrint('SpendWisePerf: rerouted $rerouted observation(s) by content');
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key,value) VALUES ('refresh_stored_evidence_v15','done')",
    );
    if (refreshed > 0) _reconcile();
  }

  /// Clears out background-service notices captured before they were being
  /// filtered. Without this the ones already on file keep asking their
  /// non-question, and the user has no way to make them stop -- dismissing
  /// them was exactly what did not work.
  /// Takes the machinery back out of names already written down.
  ///
  /// Entries arrived called "S.Karim PK00BANKxx001 as RAAST payment": the
  /// payee, an account number and the name of the payment rail, in the place
  /// a person's name goes. Re-reading the alerts fixes what the parser will
  /// do next, but it cannot fix these, because an entry the owner has
  /// confirmed or filed is locked and reconcile is right never to rewrite
  /// it. So the rows are repaired directly, and only where the stored name
  /// still carries an account number or a description of the rail -- a name
  /// somebody typed themselves is not of that shape and is left alone.
  void _repairMachineryInPayeeNames() {
    // v2 re-runs it. The trim learned four more separators -- a star, a
    // bracket, a fixed-width column and a long run of digits -- and the rows
    // this pass had already cleaned under v1 still carried all four.
    const key = 'clean_payee_names_v5';
    if (_db.select('SELECT 1 FROM app_settings WHERE key = ?', [
      key,
    ]).isNotEmpty) {
      return;
    }
    var repaired = 0;
    for (final row in _db.select(
      "SELECT id, description FROM transactions WHERE description IS NOT NULL "
      "AND TRIM(description) != ''",
    )) {
      final stored = row['description'] as String;
      final clean = NotificationParser.readableName(stored);
      if (clean == null || clean.isEmpty || clean == stored) continue;
      _db.execute('UPDATE transactions SET description = ? WHERE id = ?', [
        clean,
        row['id'],
      ]);
      repaired++;
    }
    repaired += _repairNamesTakenFromTheAlertTitle();
    _db.execute('INSERT OR REPLACE INTO app_settings(key,value) VALUES (?,?)', [
      key,
      '$repaired',
    ]);
  }

  /// Entries named after the bank that sent the alert.
  ///
  /// When no payee could be read, the entry falls back to the notification's
  /// title -- which for a bank SMS is the bank. In one real ledger that was
  /// nineteen separate payments all called "Sample Bank", because the shapes
  /// they were written in ("debited as X", a payee with a bracket after it)
  /// had no reader. They do now, and the fix is invisible on these rows
  /// because reconcile is right never to rewrite an entry the owner has
  /// confirmed.
  ///
  /// So the alert is read again, and **only the name is taken from it**. Not
  /// the amount, not the direction, not the category, not the account -- all
  /// of those are either already right or already the owner's. The row is
  /// touched at all only when the stored name is still exactly the title the
  /// fallback used, which is what says nobody has since named it themselves.
  int _repairNamesTakenFromTheAlertTitle() {
    var repaired = 0;
    for (final row in _db.select('''
      SELECT t.id AS id, t.description AS description,
             t.account_id AS account_id, r.body AS body, r.title AS title
      FROM transactions t
      JOIN transaction_evidence link ON link.transaction_id = t.id
      JOIN raw_observations r ON r.id = link.observation_id
      WHERE t.description IS NOT NULL AND r.title IS NOT NULL
        AND (TRIM(t.description) = TRIM(r.title)
             OR INSTR(r.body, TRIM(t.description)) > 0)
      ''')) {
      final body = row['body'] as String? ?? '';
      final accountId = row['account_id'] as String?;
      if (body.isEmpty || accountId == null) continue;
      final candidate = _parser.parse(
        RawObservation(
          id: 'repair',
          kind: ObservationKind.notification,
          observedAt: DateTime.now().toUtc(),
          body: body,
          accountId: accountId,
        ),
      );
      final name = NotificationParser.readableName(candidate?.counterparty);
      if (name == null || name.isEmpty) continue;
      final stored = (row['description'] as String).trim();
      if (name == stored) continue;
      // Beyond the fallback case this also puts back a name an earlier,
      // blunter trim cut short: "ASLAM CASH AND CARRY" reaches the alert
      // already truncated by the bank to "ASLAM CASH AND", and a trim that
      // stripped the conjunction left "ASLAM CASH" in the ledger. Only ever
      // lengthens, and only when the shorter one is a prefix of what the
      // alert says now -- anything else is a different name, and a different
      // name is the owner's to choose.
      if (stored != (row['title'] as String? ?? '').trim() &&
          !name.startsWith(stored)) {
        continue;
      }
      _db.execute('UPDATE transactions SET description = ? WHERE id = ?', [
        name,
        row['id'],
      ]);
      repaired++;
    }
    return repaired;
  }

  @visibleForTesting
  void resetPayeeNameRepairForTests() => _db.execute(
    "DELETE FROM app_settings WHERE key = 'clean_payee_names_v5'",
  );

  void _dropStoredBackgroundNotices() {
    const key = 'drop_background_notices_v1';
    if (_db.select('SELECT 1 FROM app_settings WHERE key = ?', [
      key,
    ]).isNotEmpty) {
      return;
    }
    final rows = _db.select('''
      SELECT r.id AS id, s.payload_json AS payload
      FROM raw_observations r
      JOIN raw_notification_snapshots s ON s.raw_observation_id = r.id
      WHERE r.parse_status IN ('review', 'error', 'ignored')
    ''');
    var removed = 0;
    for (final row in rows) {
      final decoded = jsonDecode(row['payload'] as String);
      if (decoded is! Map) continue;
      if (!isBackgroundServiceNotice(decoded.cast<String, Object?>())) continue;
      _db.execute('DELETE FROM raw_observations WHERE id = ?', [row['id']]);
      removed++;
    }
    _db.execute('INSERT OR REPLACE INTO app_settings(key,value) VALUES (?,?)', [
      key,
      '$removed',
    ]);
  }

  /// One-time cleanup for a fixed bug: the native capture path used to hash
  /// Android's volatile per-notification ranking data into the dedup key, so
  /// re-scanning the same still-visible notification kept inserting it again
  /// as "new" evidence instead of recognizing the duplicate. This removes the
  /// extra copies content-identical duplicates left behind, keeping the
  /// earliest raw_observation per (source, title, body, observed_at) group.
  void _dedupeRankingVolatileNotificationDuplicates() {
    final done = _db.select(
      "SELECT 1 FROM app_settings WHERE key = 'dedup_ranking_volatile_v1'",
    );
    if (done.isNotEmpty) return;
    final groups = _db.select('''
      SELECT source_package, title, body, observed_at, MIN(id) AS keep_id
      FROM raw_observations
      WHERE kind = 'notification'
      GROUP BY source_package, title, body, observed_at
      HAVING COUNT(*) > 1
    ''');
    var removed = 0;
    for (final group in groups) {
      final duplicates = _db.select(
        '''
        SELECT id FROM raw_observations
        WHERE kind = 'notification' AND source_package IS ? AND title IS ?
          AND body = ? AND observed_at = ? AND id != ?
        ''',
        [
          group['source_package'],
          group['title'],
          group['body'],
          group['observed_at'],
          group['keep_id'],
        ],
      );
      for (final row in duplicates) {
        final id = row['id'] as String;
        _db.execute(
          'DELETE FROM transaction_evidence WHERE observation_id = ?',
          [id],
        );
        _db.execute('DELETE FROM raw_observations WHERE id = ?', [id]);
        removed++;
      }
    }
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key, value) VALUES ('dedup_ranking_volatile_v1', ?)",
      ['$removed'],
    );
    if (removed > 0) _reconcile();
  }

  void _recategorizeAutomaticTransactions() {
    final transactions = _db
        .select(
          "SELECT * FROM transactions WHERE origin='automatic' AND locked=0 AND (category_id IS NULL OR category_id='other')",
        )
        .map(_transactionFromRow)
        .toList(growable: false);
    for (final transaction in transactions) {
      final classification = _automaticCategory(transaction);
      _db.execute(
        'UPDATE transactions SET category_id=?,category=?,category_rule_id=? WHERE id=?',
        [
          classification.categoryId,
          classification.categoryId,
          classification.ruleId,
          transaction.id,
        ],
      );
    }
  }

  void _addColumn(String table, String column, String definition) {
    final exists = _db
        .select('PRAGMA table_info($table)')
        .any((row) => row['name'] == column);
    if (!exists) {
      _db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  LedgerSnapshot snapshot() => timed('snapshot', _snapshotInner);

  LedgerSnapshot _snapshotInner() {
    final accounts = _db
        .select(
          'SELECT * FROM accounts WHERE archived = 0 ORDER BY created_at, name',
        )
        .map(_accountFromRow)
        .toList(growable: false);
    final openingBalances = {
      for (final row in _db.select(
        'SELECT id, opening_balance_minor FROM accounts WHERE archived = 0',
      ))
        row['id'] as String: row['opening_balance_minor'] as int,
    };
    final evidence = _evidenceByTransaction();
    final transactions = _db
        .select(
          'SELECT * FROM transactions WHERE deleted_at IS NULL ORDER BY occurred_at DESC, id',
        )
        .map((row) => _transactionFromRow(row, evidence: evidence))
        .toList(growable: false);
    final unparsed =
        _db
                .select(
                  "SELECT COUNT(*) AS count FROM raw_observations WHERE parse_status IN ('review', 'error')",
                )
                .first['count']
            as int;
    final onboarding = _db.select(
      "SELECT value FROM app_settings WHERE key = 'onboarding_complete'",
    );
    return LedgerSnapshot(
      accounts: accounts,
      transactions: transactions,
      openingBalances: openingBalances,
      unparsedCount: unparsed,
      onboardingComplete:
          onboarding.isNotEmpty && onboarding.first['value'] == 'true',
      currencies: {
        for (final row in _db.select('SELECT id, currency FROM accounts'))
          row['id'] as String: row['currency'] as String,
      },
      homeCurrency: homeCurrency,
    );
  }

  /// Captured notifications that never produced a transaction, grouped by the
  /// app they came from and split by whether mapping an account would fix it.
  /// Apps that carry more than one institution's alerts. A messaging app
  /// relays every bank's SMS and a mail client every bank's statement, so
  /// binding one to a single account files all of them into whichever account
  /// it happens to be attached to. These route by what the alert says instead.
  static const sharedSourcePackages = <String>{
    'com.google.android.apps.messaging',
    'com.samsung.android.messaging',
    'com.android.mms',
    'com.android.messaging',
    'com.moez.QKSMS',
    'com.textra',
    'com.truecaller',
    'com.google.android.gm',
    'com.microsoft.office.outlook',
    'com.yahoo.mobile.client.android.mail',
  };

  /// The account a source speaks for, or null when it speaks for none or for
  /// several. A source attached to exactly one account is the user saying
  /// where its alerts belong.
  String? _singleAccountForSource(String? sourceId) {
    if (sourceId == null || sourceId.isEmpty) return null;
    final rows = _db.select(
      '''
      SELECT s.package_name AS package_name,
             COUNT(DISTINCT a.account_id) AS accounts,
             MIN(a.account_id) AS account_id
      FROM sources s
      JOIN account_sources a ON a.source_id = s.id
      WHERE s.id = ?
      GROUP BY s.id
      ''',
      [sourceId],
    );
    if (rows.isEmpty || (rows.first['accounts'] as int) != 1) return null;
    if (isSharedSource(rows.first['package_name'] as String?)) return null;
    return rows.first['account_id'] as String?;
  }

  /// Shared by declaration, or shared in practice: a source the user has
  /// attached to two or more accounts is telling us the same thing.
  bool isSharedSource(String? packageName) {
    if (packageName == null || packageName.isEmpty) return false;
    if (sharedSourcePackages.contains(packageName)) return true;
    final rows = _db.select(
      '''
      SELECT COUNT(DISTINCT a.account_id) AS accounts
      FROM sources s
      JOIN account_sources a ON a.source_id = s.id
      WHERE s.package_name = ?
      ''',
      [packageName],
    );
    return rows.isNotEmpty && (rows.first['accounts'] as int) > 1;
  }

  /// Writes the definitions that ship with the app into the table the
  /// schema has always had for them.
  ///
  /// Until now `parser_definitions` was declared and never touched, and the
  /// parser built its registry from a hardcoded Dart list — so teaching the
  /// app one more bank meant a code change, a release, and waiting for
  /// people to install it. A definition is data; this is where it starts
  /// being stored like data.
  ///
  /// Built-ins are re-seeded only when the code carries a *newer* version of
  /// the same id, so a definition the owner has switched off stays off, and
  /// a row nobody has touched still picks up a fix.
  void _seedBuiltinParserDefinitions() {
    const codec = ParserDefinitionCodec();
    // A built-in the shipped code no longer carries is not an old version of
    // anything; it is a definition from a release that has been replaced, and
    // the re-seed above can never reach it because it matches on id.
    //
    // One real ledger had `pakistan.generic.notification` sitting in this
    // table, enabled, from a build months earlier. It sorts before every
    // definition that replaced it and the parser takes the first rule that
    // matches, so every alert on that phone was still being read by code that
    // had not existed for months -- and every improvement since looked, from
    // the outside, like it had simply not worked.
    //
    // Scoped to built-ins on purpose. A definition somebody wrote themselves
    // is theirs, and is never cleaned up by a release that does not know
    // about it.
    final shipped = pakistanParserDefinitions.map((d) => d.id).toList();
    _db.execute(
      'DELETE FROM parser_definitions WHERE is_builtin = 1 '
      'AND id NOT IN (${List.filled(shipped.length, '?').join(',')})',
      shipped,
    );
    for (final definition in pakistanParserDefinitions) {
      final existing = _db.select(
        'SELECT version, enabled FROM parser_definitions WHERE id = ?',
        [definition.id],
      );
      if (existing.isNotEmpty &&
          (existing.first['version'] as int) >= definition.version) {
        continue;
      }
      _db.execute(
        '''
        INSERT INTO parser_definitions(
          id,version,name,country,institution,source_match_json,rules_json,
          is_builtin,enabled,created_at,updated_at
        ) VALUES (?,?,?,?,NULL,?,?,1,?,?,?)
        ON CONFLICT(id) DO UPDATE SET
          version=excluded.version,
          name=excluded.name,
          country=excluded.country,
          source_match_json=excluded.source_match_json,
          rules_json=excluded.rules_json,
          updated_at=excluded.updated_at
        ''',
        [
          definition.id,
          definition.version,
          definition.id,
          // Everything shipped today is Pakistani. Recorded rather than
          // assumed, so a second country is a row and not a rewrite.
          'PK',
          codec.encodeSourceMatchJson(definition),
          codec.encodeRulesJson(definition),
          // A built-in the owner switched off stays off.
          existing.isEmpty ? 1 : existing.first['enabled'],
          _now,
          _now,
        ],
      );
    }
    _parserRegistry = null;
  }

  /// Adds or replaces one parser definition.
  ///
  /// The public way to teach the app a bank. Takes plain maps rather than
  /// a `ParserDefinition` so a definition can arrive from a file, a row or a
  /// screen without first being turned into Dart objects — which is the
  /// whole point of the table.
  ///
  /// [keepEnabledState] preserves an existing row's enabled flag, so an
  /// upgrade carrying a newer built-in does not quietly switch back on
  /// something the owner turned off.
  void upsertParserDefinition({
    required String id,
    required int version,
    required String name,
    required String? country,
    required String? institution,
    required Map<String, Object?> sourceMatch,
    required List<Map<String, Object?>> rules,
    bool isBuiltin = false,
    bool keepEnabledState = false,
  }) {
    final existing = _db.select(
      'SELECT enabled FROM parser_definitions WHERE id = ?',
      [id],
    );
    final enabled = keepEnabledState && existing.isNotEmpty
        ? existing.first['enabled']
        : 1;
    _db.execute(
      '''
      INSERT INTO parser_definitions(
        id,version,name,country,institution,source_match_json,rules_json,
        is_builtin,enabled,created_at,updated_at
      ) VALUES (?,?,?,?,?,?,?,?,?,?,?)
      ON CONFLICT(id) DO UPDATE SET
        version=excluded.version,
        name=excluded.name,
        country=excluded.country,
        institution=excluded.institution,
        source_match_json=excluded.source_match_json,
        rules_json=excluded.rules_json,
        is_builtin=excluded.is_builtin,
        enabled=excluded.enabled,
        updated_at=excluded.updated_at
      ''',
      [
        id,
        version,
        name,
        country,
        institution,
        jsonEncode(sourceMatch),
        jsonEncode(rules),
        isBuiltin ? 1 : 0,
        enabled,
        _now,
        _now,
      ],
    );
    _parserRegistry = null;
  }

  /// Turns one definition on or off without deleting it, so a rule that is
  /// misreading a bank can be stopped and later restored.
  void setParserDefinitionEnabled(String id, bool enabled) {
    _db.execute(
      'UPDATE parser_definitions SET enabled = ?, updated_at = ? WHERE id = ?',
      [enabled ? 1 : 0, _now, id],
    );
    _parserRegistry = null;
  }

  /// Every stored definition, exactly as held.
  List<Map<String, Object?>> parserDefinitionRows() => [
    for (final row in _db.select(
      'SELECT id, version, name, country, institution, source_match_json, '
      'rules_json, is_builtin, enabled FROM parser_definitions ORDER BY id',
    ))
      {for (final key in row.keys) key: row[key]},
  ];

  ParserRegistry? _parserRegistry;
  final _refusedParserRules = <String>[];

  /// Rules the app declined to run, and why. Read by the reading-accuracy
  /// report: a definition silently doing nothing is the hardest kind of
  /// failure to notice.
  List<String> get refusedParserRules => List.unmodifiable(_refusedParserRules);

  /// The enabled definitions, compiled once and held.
  ///
  /// Built per ledger rather than per alert: compiling a dozen regexes for
  /// every notification in a 200-alert backlog is work the drain cannot
  /// afford.
  ParserRegistry get parserRegistry {
    final cached = _parserRegistry;
    if (cached != null) return cached;
    const codec = ParserDefinitionCodec();
    final definitions = <ParserDefinition>[];
    _refusedParserRules.clear();
    for (final row in _db.select(
      'SELECT id, version, source_match_json, rules_json, is_builtin '
      'FROM parser_definitions WHERE enabled = 1',
    )) {
      final decoded = codec.decode(
        id: row['id'] as String,
        version: row['version'] as int,
        sourceMatchJson: row['source_match_json'] as String,
        rulesJson: row['rules_json'] as String,
      );
      _refusedParserRules.addAll(decoded.refusals);
      final definition = decoded.definition;
      if (definition != null) definitions.add(definition);
    }
    // In the order the code ships them, not alphabetically by id.
    //
    // The parser takes the first rule that matches, so this ordering is the
    // priority: `pk.ibft` is the most specific reader and has to be tried
    // before the two-word generic ones. Sorting by id put it LAST on the
    // device -- after `pk.card.purchase`, `pk.generic.credit` and
    // `pk.generic.debit` -- while the tests, which build a registry straight
    // from the shipped list, tried it first.
    //
    // So the phone and the suite were running different parsers, and a test
    // of a shaped rule proved nothing about either. That is how a direction
    // bug lived on a real ledger with a green suite.
    //
    // Anything the owner wrote themselves keeps its place after the
    // built-ins: a rule for their own bank should win over nothing, but it
    // should not displace the specific readers.
    final shipped = [for (final d in pakistanParserDefinitions) d.id];
    definitions.sort((a, b) {
      final left = shipped.indexOf(a.id);
      final right = shipped.indexOf(b.id);
      if (left == right) return a.id.compareTo(b.id);
      if (left < 0) return 1;
      if (right < 0) return -1;
      return left.compareTo(right);
    });
    // An empty table would silently disable every rule the app has. That
    // should never happen -- the seed runs on migration -- but "should never
    // happen" is how a ledger stops reading anything at all, so the shipped
    // list stands in.
    return _parserRegistry = ParserRegistry(
      definitions.isEmpty ? pakistanParserDefinitions : definitions,
    );
  }

  /// Every currency the owner holds an account in.
  ///
  /// This is what settles a shared marker. "Rs" names four currencies in
  /// general and exactly one for somebody with a single Pakistani account,
  /// and there is nothing in the text that could tell them apart -- only the
  /// ledger knows.
  Set<String> get heldCurrencies => {
    for (final row in _db.select(
      'SELECT DISTINCT currency FROM accounts WHERE archived = 0',
    ))
      row['currency'] as String,
  };

  /// The currency that leads: the one chosen, or stamped, or -- before either
  /// has happened -- whatever the first account was opened in.
  String get homeCurrency {
    final chosen = viewPreference('home_currency');
    if (chosen != null) return chosen;
    final first = _db.select(
      "SELECT currency FROM accounts ORDER BY archived, type = 'cash', "
      'created_at, name LIMIT 1',
    );
    return first.isEmpty ? 'PKR' : first.first['currency'] as String;
  }

  /// Writes down which currency leads, once, from the oldest account in use.
  ///
  /// Nobody is asked: the ledger already says. Written down rather than read
  /// off the accounts each time because putting that first account away would
  /// otherwise change which currency leads and which entries count.
  void _stampHomeCurrency() {
    if (viewPreference('home_currency') != null) return;
    final oldest = _db.select(
      "SELECT currency FROM accounts WHERE archived = 0 AND type != 'cash' "
      'ORDER BY created_at, name LIMIT 1',
    );
    if (oldest.isEmpty) return;
    setViewPreference('home_currency', oldest.first['currency'] as String);
  }

  /// The parser, carrying whatever definitions the table holds and whatever
  /// currencies the ledger is denominated in.
  NotificationParser get _parser => NotificationParser(
    registry: parserRegistry,
    currencies: heldCurrencies.isEmpty ? {homeCurrency} : heldCurrencies,
  );

  /// What the parser is managing, per source.
  ///
  /// Read from `raw_observations` and `financial_evidence`, both of which
  /// have recorded all of this since the first release. Nothing new is
  /// stored to answer the question; it was only never asked.
  ///
  /// Sources with nothing captured are included, because a source the user
  /// enabled that has produced no alerts at all is itself the finding --
  /// usually a bank whose app posts nothing, or a sender pattern that never
  /// matches.
  ParserHealth parserHealth() {
    final counts = _db.select('''
      SELECT s.id AS source_id,
             s.display_name AS label,
             s.package_name AS package_name,
             s.institution_name AS institution,
             r.parse_status AS status,
             COUNT(*) AS tally,
             MIN(r.observed_at) AS first_seen,
             MAX(r.observed_at) AS last_seen
      FROM raw_observations r
      LEFT JOIN sources s ON s.id = r.source_id
      WHERE r.kind = 'notification'
      GROUP BY s.id, r.parse_status
    ''');

    final parsers = _db.select('''
      SELECT r.source_id AS source_id,
             e.parser_id AS parser_id,
             COUNT(*) AS tally
      FROM financial_evidence e
      JOIN raw_observations r ON r.id = e.raw_observation_id
      GROUP BY r.source_id, e.parser_id
    ''');

    // The parser's own sentence about why it stopped, which is far more use
    // than a status. Trimmed to the leading sentence so ten phrasings of one
    // gap do not read as ten gaps.
    final reasons = _db.select('''
      SELECT source_id AS source_id,
             parse_error AS reason,
             COUNT(*) AS tally
      FROM raw_observations
      WHERE kind = 'notification'
        AND parse_status IN ('review', 'error')
        AND parse_error IS NOT NULL AND parse_error != ''
      GROUP BY source_id, parse_error
    ''');

    final byParser = <String?, Map<String, int>>{};
    for (final row in parsers) {
      byParser
          .putIfAbsent(row['source_id'] as String?, () => <String, int>{})
          .update(
            row['parser_id'] as String,
            (value) => value + (row['tally'] as int),
            ifAbsent: () => row['tally'] as int,
          );
    }

    final byReason = <String?, Map<String, int>>{};
    for (final row in reasons) {
      final text = (row['reason'] as String).trim();
      final stop = text.indexOf('. ');
      final headline = stop > 0 ? text.substring(0, stop + 1) : text;
      byReason
          .putIfAbsent(row['source_id'] as String?, () => <String, int>{})
          .update(
            headline,
            (value) => value + (row['tally'] as int),
            ifAbsent: () => row['tally'] as int,
          );
    }

    final tallies = <String?, Map<String, int>>{};
    final labels = <String?, List<String?>>{};
    final spans = <String?, List<int>>{};
    for (final row in counts) {
      final id = row['source_id'] as String?;
      tallies.putIfAbsent(id, () => <String, int>{})[row['status'] as String] =
          row['tally'] as int;
      labels[id] = [
        row['label'] as String?,
        row['package_name'] as String?,
        row['institution'] as String?,
      ];
      final first = row['first_seen'] as int;
      final last = row['last_seen'] as int;
      final span = spans[id];
      spans[id] = span == null
          ? [first, last]
          : [
              first < span[0] ? first : span[0],
              last > span[1] ? last : span[1],
            ];
    }

    // Enabled sources that have never produced an alert. Absent from the
    // join above precisely because they have nothing, which is the one case
    // a report built only from captured rows would never show.
    for (final row in _db.select(
      'SELECT id, display_name, package_name, institution_name FROM sources '
      'WHERE enabled = 1',
    )) {
      final id = row['id'] as String;
      if (tallies.containsKey(id)) continue;
      tallies[id] = const {};
      labels[id] = [
        row['display_name'] as String?,
        row['package_name'] as String?,
        row['institution_name'] as String?,
      ];
    }

    final sources = <SourceCoverage>[];
    for (final entry in tallies.entries) {
      final id = entry.key;
      final label = labels[id] ?? const [null, null, null];
      final span = spans[id];
      final reasonCounts =
          (byReason[id] ?? const <String, int>{}).entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
      sources.add(
        SourceCoverage(
          sourceId: id,
          // An alert whose source row was deleted still happened, and hiding
          // it would quietly shrink the denominator.
          label: label[0] ?? label[1] ?? 'Unattached',
          packageName: label[1],
          institution: label[2],
          parsed: entry.value['parsed'] ?? 0,
          review: entry.value['review'] ?? 0,
          error: entry.value['error'] ?? 0,
          ignored: entry.value['ignored'] ?? 0,
          parsers: Map.unmodifiable(byParser[id] ?? const <String, int>{}),
          reasons: List.unmodifiable([
            for (final item in reasonCounts) ReasonCount(item.key, item.value),
          ]),
          firstSeen: span == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(span[0], isUtc: true),
          lastSeen: span == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(span[1], isUtc: true),
        ),
      );
    }

    // Worst first: this list is a queue of work, not a league table.
    sources.sort((a, b) {
      final unread = (b.review + b.error).compareTo(a.review + a.error);
      if (unread != 0) return unread;
      return b.total.compareTo(a.total);
    });
    return ParserHealth(sources: List.unmodifiable(sources));
  }

  /// Alerts a source sent that the app decided were not about money.
  ///
  /// The counterpart to the reading-accuracy report. That report can say a
  /// source sent twenty-one alerts and none of them were money; it cannot
  /// say whether that is right. Only the alerts themselves can, and until
  /// now nothing showed them: Review lists what is still unanswered, and a
  /// skipped alert is by definition answered.
  ///
  /// Reads, never writes. Nothing here re-files anything.
  List<StoredAlert> skippedAlerts({String? packageName, int limit = 100}) =>
      _alertQuery(
        where: "r.parse_status = 'ignored'",
        packageName: packageName,
        limit: limit,
      );

  /// Alerts that look like money but never reached an account, newest first.
  /// These are the ones a shared source produces when the text names no
  /// institution SpendWise recognises -- answerable, not unreadable.
  List<StoredAlert> unroutedAlerts({String? packageName, int limit = 200}) =>
      _alertQuery(
        where: "r.account_id IS NULL AND r.parse_status IN ('review','error')",
        packageName: packageName,
        limit: limit,
      );

  /// Every captured alert, for the reader behind each Review rule.
  List<StoredAlert> alerts({
    String? packageName,
    bool onlyUnresolved = true,
    int limit = 200,
  }) => _alertQuery(
    where: onlyUnresolved ? "r.parse_status IN ('review','error')" : '1 = 1',
    packageName: packageName,
    limit: limit,
  );

  /// The `sources` row for an app, whether or not any account uses it.
  String? _sourceIdForPackage(String packageName) {
    final rows = _db.select(
      'SELECT id FROM sources WHERE package_name = ? '
      'ORDER BY sender_pattern IS NOT NULL, created_at LIMIT 1',
      [packageName],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  List<StoredAlert> _alertQuery({
    required String where,
    String? packageName,
    required int limit,
  }) {
    final rows = _db.select(
      '''
      SELECT r.id, r.observed_at, r.title, r.body, r.parse_status, r.parse_error,
             r.source_package, r.account_id,
             COALESCE(s.display_name, r.source_package, 'Unknown app') AS label,
             acc.name AS account_name
      FROM raw_observations r
      LEFT JOIN sources s ON s.id = r.source_id
      LEFT JOIN accounts acc ON acc.id = r.account_id
      WHERE $where
        AND (? IS NULL OR r.source_package = ?)
      ORDER BY r.observed_at DESC
      LIMIT ?
      ''',
      [packageName, packageName, limit],
    );
    return [
      for (final row in rows)
        StoredAlert(
          id: row['id'] as String,
          observedAt: DateTime.fromMillisecondsSinceEpoch(
            row['observed_at'] as int,
            isUtc: true,
          ),
          title: (row['title'] as String?) ?? '',
          body: (row['body'] as String?) ?? '',
          sourceLabel: row['label'] as String,
          packageName: row['source_package'] as String?,
          status: row['parse_status'] as String,
          reason: row['parse_error'] as String?,
          accountId: row['account_id'] as String?,
          accountName: row['account_name'] as String?,
        ),
    ];
  }

  /// Files a batch of raw alerts onto one account and re-reads them. This is
  /// the answer to a shared source that could not name its own institution:
  /// the text was always readable, it just had nowhere to go.
  /// Files alerts the parser could read but could not place, once the user
  /// has said which way the money went.
  ///
  /// Review used to offer only "not transactions — drop them". When the
  /// alerts plainly *were* transactions there was nowhere to go, so the one
  /// button on offer destroyed real money. This is the other answer.
  ///
  /// The direction is a hint, not an override: an alert whose wording is
  /// already clear keeps the reading it had, and the parser still supplies
  /// the amount, counterparty and reference. The account is the same shape of
  /// answer: it stands in only where the alert never found one of its own, so
  /// answering for a mixed batch cannot re-home the half that was never in
  /// doubt.
  ///
  /// Returns how many became transactions, which is not always all of them —
  /// an alert with no readable amount cannot be rescued this way, and neither
  /// can one that still reached no account, because an entry has to belong
  /// somewhere before it can reach a balance. That number is the only honest
  /// thing a caller can put on screen, so it is what a caller must report and
  /// not the size of the batch it asked about.
  int fileAlerts(
    Iterable<String> observationIds, {
    required EntryDirection direction,
    String? accountId,
  }) {
    final ids = observationIds.toList(growable: false);
    if (ids.isEmpty) return 0;
    final holes = List.filled(ids.length, '?').join(',');
    final rows = _db.select(
      'SELECT * FROM raw_observations WHERE id IN ($holes)',
      ids,
    );
    var filed = 0;
    for (final row in rows) {
      // An alert that already knows its account keeps it; the user's answer
      // fills the hole for the ones that never had one.
      final raw = _rawFromRow(
        row,
        accountOverride: (row['account_id'] as String?) ?? accountId,
      );
      if (raw.accountId == null) continue;
      final result = _parser.parseDetailed(raw, assumeDirection: direction);
      final candidate = result.candidate;
      _db.execute(
        'UPDATE raw_observations SET account_id = ?, parse_status = ?, '
        'parse_error = ? WHERE id = ?',
        [
          raw.accountId,
          candidate == null ? _statusName(result.status) : 'parsed',
          candidate == null ? result.reasons.join(' ') : null,
          raw.id,
        ],
      );
      if (candidate != null) {
        _insertCandidate(candidate);
        filed++;
      }
    }
    if (filed > 0) _reconcile();
    return filed;
  }

  int routeAlerts(Iterable<String> observationIds, String accountId) {
    final ids = observationIds.toList(growable: false);
    if (ids.isEmpty) return 0;
    final holes = List.filled(ids.length, '?').join(',');
    final rows = _db.select(
      'SELECT * FROM raw_observations WHERE id IN ($holes)',
      ids,
    );
    var parsed = 0;
    for (final row in rows) {
      final raw = _rawFromRow(row, accountOverride: accountId);
      final result = _parser.parseDetailed(raw);
      final candidate = result.candidate;
      _db.execute(
        'UPDATE raw_observations SET account_id = ?, parse_status = ?, '
        'parse_error = ? WHERE id = ?',
        [
          accountId,
          candidate == null ? _statusName(result.status) : 'parsed',
          candidate == null ? result.reasons.join(' ') : null,
          raw.id,
        ],
      );
      if (candidate != null) {
        _insertCandidate(candidate);
        parsed++;
      }
    }
    _reconcile();
    return parsed;
  }

  List<UnparsedSourceSummary> unparsedBySource() {
    final rows = _db.select('''
      SELECT r.source_package AS package,
             COALESCE(s.display_name, r.source_package, 'Unknown app') AS label,
             COUNT(*) AS count,
             SUM(CASE WHEN r.account_id IS NULL THEN 1 ELSE 0 END) AS unmapped
      FROM raw_observations r
      LEFT JOIN sources s ON s.id = r.source_id
      WHERE r.parse_status IN ('review', 'error')
      GROUP BY r.source_package, label
      ORDER BY count DESC
    ''');
    return [
      for (final row in rows)
        UnparsedSourceSummary(
          packageName: row['package'] as String?,
          displayName: row['label'] as String,
          count: row['count'] as int,
          needsAccount: (row['unmapped'] as int) > 0,
          reason: _dominantParseError(row['package'] as String?),
        ),
    ];
  }

  String? _dominantParseError(String? packageName) {
    final rows = _db.select(
      '''
      SELECT parse_error AS reason, COUNT(*) AS count
      FROM raw_observations
      WHERE parse_status IN ('review', 'error')
        AND parse_error IS NOT NULL
        AND (source_package = ? OR (? IS NULL AND source_package IS NULL))
      GROUP BY parse_error
      ORDER BY count DESC
      LIMIT 1
      ''',
      [packageName, packageName],
    );
    return rows.isEmpty ? null : rows.first['reason'] as String?;
  }

  void completeOnboarding() {
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key, value) VALUES ('onboarding_complete', 'true')",
    );
    _stampHomeCurrency();
    _ensureCashAccount(homeCurrency);
  }

  bool _onboardingComplete() {
    final rows = _db.select(
      "SELECT value FROM app_settings WHERE key = 'onboarding_complete'",
    );
    return rows.isNotEmpty && rows.first['value'] == 'true';
  }

  /// The built-in categories that came later, which an owner may have made for
  /// themselves first.
  static const _onceByHand = "'dev','gaming','gym','family','fines'";

  /// The order is what [CategoryTones] gives colours by, so it stays as it was
  /// when these were made by hand and the digital one had its longer name.
  List<StoredCategory> categories() => _db
      .select('''
        SELECT * FROM categories
        ORDER BY is_system = 1 AND id NOT IN ($_onceByHand) DESC,
          CASE id WHEN 'subscriptions' THEN 'Subscriptions' ELSE name END
      ''')
      .map(
        (row) => StoredCategory(
          id: row['id'] as String,
          name: row['name'] as String,
          iconKey: row['icon_key'] as String,
          colorValue: row['color_value'] as int,
          kind: row['kind'] as String,
        ),
      )
      .toList(growable: false);

  /// Adds a category of the user's own. Returns the existing one when the
  /// name is already taken, so adding "Groceries" twice is a no-op rather
  /// than an error the user has to understand.
  StoredCategory addCategory(String name, {String kind = 'expense'}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'A category needs a name');
    }
    final existing = _db.select(
      'SELECT * FROM categories WHERE name = ? COLLATE NOCASE',
      [trimmed],
    );
    if (existing.isNotEmpty) {
      final row = existing.first;
      return StoredCategory(
        id: row['id'] as String,
        name: row['name'] as String,
        iconKey: row['icon_key'] as String,
        colorValue: row['color_value'] as int,
        kind: row['kind'] as String,
      );
    }
    final id = 'custom:${_ids.v4()}';
    _db.execute(
      'INSERT INTO categories(id,name,icon_key,color_value,kind,is_system) '
      'VALUES (?,?,?,?,?,0)',
      [id, trimmed, 'label', 4288585374, kind],
    );
    return StoredCategory(
      id: id,
      name: trimmed,
      iconKey: 'label',
      colorValue: 4288585374,
      kind: kind,
    );
  }

  /// Removes a category the user added. System categories stay: the parser
  /// and the classifier reference them by id. Anything filed under it falls
  /// back to "Other" rather than losing its transaction.
  void removeCategory(String id) {
    final rows = _db.select('SELECT is_system FROM categories WHERE id = ?', [
      id,
    ]);
    if (rows.isEmpty || (rows.first['is_system'] as int) == 1) return;
    _db.execute(
      "UPDATE transactions SET category_id = 'other' WHERE category_id = ?",
      [id],
    );
    _db.execute('DELETE FROM category_rules WHERE category_id = ?', [id]);
    _categoryRulesChanged();
    _db.execute('DELETE FROM categories WHERE id = ?', [id]);
  }

  /// Marks an existing transaction as a loan, in either direction, and opens
  /// the debt it belongs to. The transaction keeps its amount, date and
  /// evidence -- only its meaning changes.
  StoredDebt openDebt({
    required String transactionId,
    required DebtKind kind,
    required String counterparty,
    String? note,
  }) {
    final rows = _db.select(
      'SELECT amount_minor, currency, occurred_at FROM transactions '
      'WHERE id = ? AND deleted_at IS NULL',
      [transactionId],
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        transactionId,
        'transactionId',
        'No such entry',
      );
    }
    final row = rows.first;
    final name = counterparty.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(counterparty, 'counterparty', 'Needs a name');
    }

    final id = _ids.v4();
    _db.execute(
      'INSERT INTO debts(id,direction,held,counterparty,principal_minor,'
      'currency,opened_at,opening_transaction_id,note) '
      'VALUES (?,?,?,?,?,?,?,?,?)',
      [
        id,
        kind.storedDirection,
        kind.storedHeld ? 1 : 0,
        name,
        (row['amount_minor'] as int).abs(),
        row['currency'] as String,
        row['occurred_at'] as int,
        transactionId,
        note?.trim().isEmpty == true ? null : note?.trim(),
      ],
    );
    _db.execute(
      'UPDATE transactions SET debt_id = ?, category_id = ?, category = ?, '
      'needs_review = 0, locked = 1 WHERE id = ?',
      [id, kind.categoryId, kind.categoryName, transactionId],
    );
    return debt(id)!;
  }

  /// Records money coming back against a loan. [transactionId] links a real
  /// entry from the ledger; leaving it null records the payment as a note on
  /// the debt alone, for cash that never touched a tracked account.
  /// Records money coming back against a loan.
  ///
  /// [amountMinor] is in the loan's own currency. Rupees put against a dollar
  /// loan close it for a hundredth of what it was, so [currency] is refused
  /// unless it is the one the loan was made in.
  ///
  /// Pass [replacingByHand] when this entry is the same money somebody
  /// already recorded as a bare amount. Without it the loan would count the
  /// repayment twice over: once by hand and once by entry.
  void settleDebt({
    required String debtId,
    required int amountMinor,
    String? currency,
    String? transactionId,
    DateTime? at,
    bool replacingByHand = false,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'Must be positive');
    }
    final existing = debt(debtId);
    if (existing == null) {
      throw ArgumentError.value(debtId, 'debtId', 'No such debt');
    }
    if (currency != null && currency != existing.currency) {
      throw FormatException('This loan is in ${existing.currency}.');
    }
    if (existing.isTotal && transactionId != null) {
      joinDebt(
        debtId: debtId,
        transactionId: transactionId,
        amountMinor: amountMinor,
      );
      return;
    }
    _db.execute(
      'INSERT INTO debt_settlements(id,debt_id,transaction_id,amount_minor,'
      'settled_at,went_out) VALUES (?,?,?,?,?,?)',
      [
        _ids.v4(),
        debtId,
        transactionId,
        amountMinor,
        (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
        // Cash by hand always brings a total nearer to nothing.
        existing.isTotal ? (existing.lent ? 0 : 1) : null,
      ],
    );
    // Whether a total is even is read off its rows, every time.
    if (existing.isTotal) return;
    if (transactionId != null) {
      // A repayment is not income either: it is the loan coming home.
      _db.execute(
        'UPDATE transactions SET debt_id = ?, category_id = ?, category = ?, '
        'needs_review = 0, locked = 1 WHERE id = ?',
        [
          debtId,
          existing.kind.categoryId,
          existing.kind.categoryName,
          transactionId,
        ],
      );
    }
    if (replacingByHand && transactionId != null) {
      // The entry accounts for what is still out first. Only what it cannot
      // fit there is money somebody has already claimed by hand, and only
      // that much is displaced -- so a real cash payment sitting beside a
      // mistyped one survives being corrected.
      _displaceHandRecords(debtId, amountMinor - existing.outstandingMinor);
    }
    final after = debt(debtId);
    if (after != null && after.outstandingMinor == 0) {
      closeDebt(debtId);
    } else {
      // Dropping a hand record can leave money outstanding again, and a loan
      // with money still out that reads "settled" is the worse of the two
      // wrong answers: it is the one nobody goes back to check.
      reopenDebt(debtId);
    }
  }

  /// Takes [amountMinor] of hand-written settlement off a loan, oldest
  /// first, because an entry has just been attached that accounts for it.
  ///
  /// A record bigger than what is being displaced is reduced rather than
  /// deleted: somebody who typed the whole loan in and then attaches the one
  /// transfer that actually arrived has corrected that much and no more, and
  /// deleting the rest would be the app deciding the remainder never
  /// happened.
  void _displaceHandRecords(String debtId, int amountMinor) {
    var left = amountMinor;
    if (left <= 0) return;
    final rows = _db.select(
      'SELECT id, amount_minor FROM debt_settlements '
      'WHERE debt_id = ? AND transaction_id IS NULL '
      'ORDER BY settled_at, id',
      [debtId],
    );
    for (final row in rows) {
      if (left <= 0) break;
      final id = row['id'] as String;
      final amount = row['amount_minor'] as int;
      if (amount <= left) {
        _db.execute('DELETE FROM debt_settlements WHERE id = ?', [id]);
        left -= amount;
      } else {
        _db.execute(
          'UPDATE debt_settlements SET amount_minor = ? WHERE id = ?',
          [amount - left, id],
        );
        left = 0;
      }
    }
  }

  /// Adds an entry to what is already between the owner and one person.
  ///
  /// The loan becomes a running total: money out adds to what they owe, money
  /// in takes it down, and past nothing it is what the owner owes them.
  /// [amountMinor] is needed only for an entry with no figure in the loan's
  /// currency.
  StoredDebt joinDebt({
    required String debtId,
    required String transactionId,
    int? amountMinor,
  }) {
    final existing = debt(debtId);
    if (existing == null) {
      throw ArgumentError.value(debtId, 'debtId', 'No such debt');
    }
    if (existing.isHeld) {
      throw const FormatException(
        'Money you are holding for somebody is kept apart from loans.',
      );
    }
    final rows = _db.select(
      'SELECT * FROM transactions WHERE id = ? AND deleted_at IS NULL '
      "AND kind != 'transfer'",
      [transactionId],
    );
    if (rows.isEmpty) {
      throw ArgumentError.value(
        transactionId,
        'transactionId',
        'No such entry',
      );
    }
    final item = _transactionFromRow(rows.first);
    if (item.debtId != null) {
      throw const FormatException('This entry already belongs to a loan.');
    }
    final whole = item.amountIn(existing.currency)?.minorUnits.abs();
    final figure = amountMinor ?? whole;
    final way = item.kind == TransactionKind.expense ? 1 : 0;
    _atOnce(() {
      if (!existing.isTotal) _dropDeadLinks(debtId);
      // The entry a loan began with, or one that was taken out again, already
      // has its place in it.
      final began =
          existing.isTotal && existing.openingTransactionId == item.id;
      final known =
          began ||
          _db.select(
            'SELECT 1 FROM debt_settlements '
            'WHERE debt_id = ? AND transaction_id = ?',
            [debtId, item.id],
          ).isNotEmpty;
      if (known) {
        // It may have been made income, or spending, while it was out.
        _nameEveryWay(debtId);
        if (began) {
          _db.execute('UPDATE debts SET direction = ? WHERE id = ?', [
            way == 1 ? 'lent' : 'borrowed',
            debtId,
          ]);
        } else {
          _db.execute(
            'UPDATE debt_settlements SET went_out = went_out - went_out % 2 '
            '+ ? WHERE debt_id = ? AND transaction_id = ?',
            [way, debtId, item.id],
          );
        }
      } else {
        if (figure == null || figure <= 0) {
          throw FormatException('This loan is in ${existing.currency}.');
        }
        _db.execute(
          'INSERT INTO debt_settlements(id,debt_id,transaction_id,amount_minor,'
          'settled_at,went_out) VALUES (?,?,?,?,?,?)',
          [
            _ids.v4(),
            debtId,
            item.id,
            figure,
            item.occurredAt.toUtc().millisecondsSinceEpoch,
            figure == whole ? way : way + 2,
          ],
        );
      }
      final story = way == 1 ? DebtKind.lent : DebtKind.borrowed;
      _db.execute(
        'UPDATE transactions SET debt_id = ?, category_id = ?, category = ?, '
        'needs_review = 0, locked = 1 WHERE id = ?',
        [debtId, story.categoryId, story.categoryName, item.id],
      );
      reopenDebt(debtId);
    });
    return debt(debtId)!;
  }

  /// Takes one entry back out of a running total. It is ordinary spending or
  /// income again, and can be joined again.
  void leaveDebt(String transactionId) {
    final rows = _db.select(
      'SELECT * FROM transactions WHERE id = ? AND debt_id IS NOT NULL',
      [transactionId],
    );
    if (rows.isEmpty) return;
    final item = _transactionFromRow(rows.first);
    if (debt(item.debtId!)?.isTotal != true) {
      throw const FormatException('This is a loan of its own.');
    }
    final category = classifyDescription(
      text: item.description ?? '',
      kind: item.kind,
    ).categoryId;
    _db.execute(
      'UPDATE transactions SET debt_id = NULL, category_id = ?, '
      'category = ? WHERE id = ?',
      [category, category, transactionId],
    );
  }

  /// Makes one running total of two loans. [into] keeps its name, and every
  /// entry and amount of [from] goes with it.
  StoredDebt mergeDebts({required String from, required String into}) {
    final leaves = debt(from), stays = debt(into);
    if (leaves == null || stays == null || from == into) {
      throw ArgumentError.value(from, 'from', 'No such pair of debts');
    }
    if (leaves.isHeld || stays.isHeld) {
      throw const FormatException(
        'Money you are holding for somebody is kept apart from loans.',
      );
    }
    if (leaves.currency != stays.currency) {
      throw FormatException('This loan is in ${stays.currency}.');
    }
    _atOnce(() {
      for (final loan in [leaves, stays]) {
        if (!loan.isTotal) _dropDeadLinks(loan.id);
        _nameEveryWay(loan.id);
      }
      final row = _db.select('SELECT * FROM debts WHERE id = ?', [from]).first;
      _db.execute(
        'INSERT INTO debt_settlements(id,debt_id,transaction_id,amount_minor,'
        'settled_at,went_out) VALUES (?,?,?,?,?,?)',
        [
          _ids.v4(),
          into,
          row['opening_transaction_id'],
          row['principal_minor'],
          row['opened_at'],
          row['direction'] == 'lent' ? 3 : 2,
        ],
      );
      _db.execute('UPDATE debt_settlements SET debt_id = ? WHERE debt_id = ?', [
        into,
        from,
      ]);
      _db.execute('UPDATE transactions SET debt_id = ? WHERE debt_id = ?', [
        into,
        from,
      ]);
      final notes = [?stays.note, ?leaves.note].join('\n');
      _db.execute(
        'UPDATE debts SET note = ?, opened_at = MIN(opened_at, ?) '
        'WHERE id = ?',
        [notes.isEmpty ? null : notes, row['opened_at'], into],
      );
      _db.execute('DELETE FROM debts WHERE id = ?', [from]);
      reopenDebt(into);
    });
    return debt(into)!;
  }

  /// An ordinary loan goes on counting an entry that was deleted since. A
  /// total follows its entries, so before it becomes one those amounts are
  /// kept as amounts, and the figure on screen does not move.
  void _dropDeadLinks(String debtId) {
    const dead =
        'NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = %s '
        'AND t.deleted_at IS NULL AND t.debt_id = ?)';
    _db.execute(
      'UPDATE debts SET opening_transaction_id = NULL WHERE id = ? '
      'AND ${dead.replaceFirst('%s', 'opening_transaction_id')}',
      [debtId, debtId],
    );
    _db.execute(
      'UPDATE debt_settlements SET transaction_id = NULL WHERE debt_id = ? '
      'AND ${dead.replaceFirst('%s', 'transaction_id')}',
      [debtId, debtId],
    );
  }

  /// Writes the direction onto repayments that took it from their loan, which
  /// is about to stop being the one that says it. Their amounts stand.
  void _nameEveryWay(String debtId) => _db.execute(
    'UPDATE debt_settlements SET went_out = (SELECT CASE d.direction '
    "WHEN 'lent' THEN 2 ELSE 3 END FROM debts d WHERE d.id = debt_id) "
    'WHERE debt_id = ? AND went_out IS NULL',
    [debtId],
  );

  void _atOnce(void Function() work) {
    _db.execute('SAVEPOINT at_once');
    try {
      work();
    } catch (_) {
      _db.execute('ROLLBACK TO at_once');
      _db.execute('RELEASE at_once');
      rethrow;
    }
    _db.execute('RELEASE at_once');
  }

  void closeDebt(String id) => _db.execute(
    'UPDATE debts SET closed_at = ? WHERE id = ? AND closed_at IS NULL',
    [_now, id],
  );

  void reopenDebt(String id) =>
      _db.execute('UPDATE debts SET closed_at = NULL WHERE id = ?', [id]);

  /// Forgets a debt without touching the money. The transactions go back to
  /// being ordinary spending or income, which is the honest outcome: the
  /// ledger recorded what happened, only the promise is gone.
  void removeDebt(String id) {
    _db.execute('UPDATE transactions SET debt_id = NULL WHERE debt_id = ?', [
      id,
    ]);
    _db.execute('DELETE FROM debts WHERE id = ?', [id]);
  }

  /// Re-files an existing debt as a different story.
  ///
  /// The amount, date, counterparty and the entry it came from are all still
  /// true -- only what the money *was* changes. This exists because the third
  /// story arrived after people had already been recording these, and telling
  /// someone their history is now mis-filed but unfixable would be worse than
  /// not having the story at all.
  StoredDebt changeDebtKind(String id, DebtKind kind) {
    final existing = debt(id);
    if (existing == null) {
      throw ArgumentError.value(id, 'id', 'No such debt');
    }
    if (existing.isTotal) {
      throw const FormatException(
        'A running total goes both ways, so it has no one kind.',
      );
    }
    _db.execute('UPDATE debts SET direction = ?, held = ? WHERE id = ?', [
      kind.storedDirection,
      kind.storedHeld ? 1 : 0,
      id,
    ]);
    // Every entry pinned to this debt carries its label, including any
    // repayments, so they all move together or the ledger contradicts itself.
    _db.execute(
      'UPDATE transactions SET category_id = ?, category = ? WHERE debt_id = ?',
      [kind.categoryId, kind.categoryName, id],
    );
    return debt(id)!;
  }

  /// How much of the money sitting in the accounts belongs to somebody else.
  ///
  /// Subtracted from what the user can spend. A balance is not a permission:
  /// money you are holding for somebody else shows in the bank the same as your
  /// own, and the only thing that knows the difference is this.
  int heldOutstandingMinor({String? currency}) => debts(includeSettled: false)
      .where(
        (item) => item.isHeld && item.currency == (currency ?? homeCurrency),
      )
      .fold<int>(0, (sum, item) => sum + item.outstandingMinor);

  StoredDebt? debt(String id) {
    final rows = _debtQuery('WHERE d.id = ?', [id]);
    return rows.isEmpty ? null : rows.first;
  }

  List<StoredDebt> debts({bool includeSettled = true}) {
    if (includeSettled) return _debtQuery('', const []);
    return [
      for (final item in _debtQuery('WHERE d.closed_at IS NULL', const []))
        // A total at nothing is even without ever having been closed.
        if (!item.isTotal || !item.isSettled) item,
    ];
  }

  /// Both sides of every running total, by debt: what went to them and what
  /// came from them, and the part of it that was typed in by hand.
  ///
  /// An amount with an entry behind it follows that entry: edited, it is the
  /// new figure; deleted or taken out, it is nothing until it is back.
  Map<String, ({int out, int back, int hand, DateTime last})> _totals() {
    final result = <String, ({int out, int back, int hand, DateTime last})>{};
    for (final (debtId: id, total: _, :recordedAt, :move) in _moves(
      totalsOnly: true,
    )) {
      final minor = move.amountMinor;
      final went = move.wentToThem;
      final so = result[id] ?? (out: 0, back: 0, hand: 0, last: recordedAt);
      result[id] = (
        out: so.out + (went ? minor : 0),
        back: so.back + (went ? 0 : minor),
        hand: so.hand + (move.byHand ? (went ? minor : -minor) : 0),
        last: recordedAt.isAfter(so.last) ? recordedAt : so.last,
      );
    }
    return result;
  }

  /// Everything that moved on every loan, by debt, oldest first: what it began
  /// with and each amount since. What they add up to is what [debts] says.
  Map<String, List<DebtMove>> debtMoves() {
    final result = <String, List<DebtMove>>{};
    for (final it in _moves()) {
      (result[it.debtId] ??= []).add(it.move);
    }
    for (final moves in result.values) {
      // What it began with stays first among what happened at one moment.
      final order = {for (final (i, move) in moves.indexed) move: i};
      moves.sort((a, b) {
        final by = a.at.compareTo(b.at);
        return by != 0 ? by : order[a]!.compareTo(order[b]!);
      });
    }
    return result;
  }

  List<({String debtId, bool total, DateTime recordedAt, DebtMove move})>
  _moves({bool totalsOnly = false}) {
    DateTime time(Object? value) =>
        DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true);
    final result =
        <({String debtId, bool total, DateTime recordedAt, DebtMove move})>[];
    for (final row in _db.select('''
      SELECT part.*, t.kind, t.amount_minor AS entry_minor,
        t.currency AS entry_currency, t.other_amount_minor, t.other_currency,
        t.occurred_at AS entry_at,
        t.id IS NOT NULL AND t.deleted_at IS NULL
          AND t.debt_id = part.debt_id AS live,
        part.debt_id IN (
          SELECT debt_id FROM debt_settlements WHERE went_out IS NOT NULL
        ) AS total
      FROM (
        SELECT d.id AS debt_id, d.currency, d.principal_minor AS amount_minor,
          d.opened_at AS at, d.opening_transaction_id AS transaction_id,
          d.direction = 'lent' AS went, 1 AS fixed, 1 AS began
        FROM debts d
        UNION ALL
        SELECT s.debt_id, d.currency, s.amount_minor, s.settled_at,
          s.transaction_id, COALESCE(s.went_out % 2, d.direction != 'lent'),
          COALESCE(s.went_out > 1, 1), 0
        FROM debt_settlements s JOIN debts d ON d.id = s.debt_id
      ) part
      LEFT JOIN transactions t ON t.id = part.transaction_id
      ORDER BY part.began DESC, part.at
      ''')) {
      final total = row['total'] == 1;
      if (totalsOnly && !total) continue;
      final byHand = row['transaction_id'] == null;
      final live = row['live'] == 1;
      if (total && !byHand && !live) continue;
      final currency = row['currency'];
      var minor = row['amount_minor'] as int;
      // What an ordinary loan recorded stays as it recorded it.
      if (!byHand && row['fixed'] != 1) {
        if (row['entry_currency'] == currency) {
          minor = (row['entry_minor'] as int).abs();
        } else if (row['other_currency'] == currency) {
          minor = (row['other_amount_minor'] as int).abs();
        }
      }
      result.add((
        debtId: row['debt_id'] as String,
        total: total,
        recordedAt: time(row['at']),
        move: DebtMove(
          at: time(live ? row['entry_at'] : row['at']),
          amountMinor: minor,
          wentToThem: row['went'] == 1,
          began: row['began'] == 1,
          byHand: byHand,
          transactionId: live ? row['transaction_id'] as String : null,
        ),
      ));
    }
    return result;
  }

  List<StoredDebt> _debtQuery(String where, List<Object?> parameters) {
    final rows = _db.select('''
      SELECT d.*, COALESCE((
        SELECT SUM(s.amount_minor) FROM debt_settlements s
        WHERE s.debt_id = d.id
      ), 0) AS settled, COALESCE((
        SELECT SUM(s.amount_minor) FROM debt_settlements s
        WHERE s.debt_id = d.id AND s.transaction_id IS NULL
      ), 0) AS settled_by_hand, EXISTS(
        SELECT 1 FROM debt_settlements s
        WHERE s.debt_id = d.id AND s.went_out IS NOT NULL
      ) AS is_total
      FROM debts d
      $where
      ORDER BY d.closed_at IS NOT NULL, d.opened_at DESC
      ''', parameters);
    final totals = _totals();
    StoredDebt total(
      Row row,
      ({int out, int back, int hand, DateTime last}) sides,
    ) {
      final closed = row['closed_at'] as int?;
      final lent = sides.out == sides.back
          ? row['direction'] == 'lent'
          : sides.out > sides.back;
      return StoredDebt(
        id: row['id'] as String,
        kind: lent ? DebtKind.lent : DebtKind.borrowed,
        counterparty: row['counterparty'] as String,
        principalMinor: max(sides.out, sides.back),
        settledMinor: min(sides.out, sides.back),
        currency: row['currency'] as String,
        openedAt: DateTime.fromMillisecondsSinceEpoch(
          row['opened_at'] as int,
          isUtc: true,
        ),
        note: row['note'] as String?,
        closedAt: sides.out == sides.back
            ? sides.last
            : closed == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(closed, isUtc: true),
        openingTransactionId: row['opening_transaction_id'] as String?,
        isTotal: true,
        handNetMinor: sides.hand,
      );
    }

    return [
      for (final row in rows)
        if (totals[row['id']] case final sides?)
          total(row, sides)
        else if (row['is_total'] == 1)
          // Every entry of it is deleted or taken out for now.
          total(row, (
            out: 0,
            back: 0,
            hand: 0,
            last: DateTime.fromMillisecondsSinceEpoch(
              row['opened_at'] as int,
              isUtc: true,
            ),
          ))
        else
          StoredDebt(
            id: row['id'] as String,
            kind: DebtKind.fromStorage(
              direction: row['direction'] as String,
              held: (row['held'] as int? ?? 0) == 1,
            ),
            counterparty: row['counterparty'] as String,
            principalMinor: row['principal_minor'] as int,
            settledMinor: (row['settled'] as num).toInt(),
            settledByHandMinor: (row['settled_by_hand'] as num).toInt(),
            currency: row['currency'] as String,
            openedAt: DateTime.fromMillisecondsSinceEpoch(
              row['opened_at'] as int,
              isUtc: true,
            ),
            note: row['note'] as String?,
            closedAt: row['closed_at'] == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    row['closed_at'] as int,
                    isUtc: true,
                  ),
            openingTransactionId: row['opening_transaction_id'] as String?,
          ),
    ];
  }

  /// Every standing rule, read once.
  ///
  /// Reconcile classifies each transaction it rebuilds, and reading this
  /// table per transaction is most of what a write costs: at 200 entries it
  /// was 1.2ms a row, so one filed review spent a third of a second before
  /// anything was drawn. Cleared by [_categoryRulesChanged] wherever the
  /// table is written.
  List<({String match, String categoryId, String id})>? _categoryRuleCache;

  List<({String match, String categoryId, String id})> _categoryRules() =>
      _categoryRuleCache ??= [
        for (final row in _db.select(
          'SELECT normalized_match,category_id,id FROM category_rules '
          'ORDER BY priority DESC,updated_at DESC',
        ))
          (
            match: row['normalized_match'] as String,
            categoryId: row['category_id'] as String,
            id: row['id'] as String,
          ),
      ];

  void _categoryRulesChanged() => _categoryRuleCache = null;

  CategoryClassification classifyDescription({
    required String text,
    required TransactionKind kind,
    Iterable<CandidateType> candidateTypes = const [],
  }) {
    final normalized = CategoryClassifier.normalize(text);
    for (final rule in _categoryRules()) {
      if (rule.match.isNotEmpty &&
          ' $normalized '.contains(' ${rule.match} ')) {
        return CategoryClassification(
          categoryId: rule.categoryId,
          ruleId: rule.id,
          confidence: 1,
        );
      }
    }
    return const CategoryClassifier().classify(
      text: text,
      kind: kind,
      candidateTypes: candidateTypes,
    );
  }

  String categoryName(String categoryId) {
    final matches = categories().where((category) => category.id == categoryId);
    return matches.isEmpty ? 'Other' : matches.first.name;
  }

  Map<String, String> transactionCategories() => {
    for (final row in _db.select('''
      SELECT t.id,COALESCE(c.name,t.category,'Other') AS category_name
      FROM transactions t LEFT JOIN categories c ON c.id = t.category_id
      WHERE t.deleted_at IS NULL
    '''))
      row['id'] as String: row['category_name'] as String,
  };

  List<Map<String, Object?>> exportTransactions({
    DateTime? from,
    DateTime? to,
    Set<String> accountIds = const {},
    Set<TransactionKind> kinds = const {},
    Set<String> categoryIds = const {},
  }) {
    final where = <String>['t.deleted_at IS NULL'];
    final parameters = <Object?>[];
    if (from != null) {
      where.add('t.occurred_at >= ?');
      parameters.add(from.toUtc().millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('t.occurred_at < ?');
      parameters.add(to.toUtc().millisecondsSinceEpoch);
    }
    if (kinds.isNotEmpty) {
      where.add('t.kind IN (${List.filled(kinds.length, '?').join(',')})');
      parameters.addAll(kinds.map((kind) => kind.name));
    }
    if (categoryIds.isNotEmpty) {
      where.add(
        'COALESCE(t.category_id,t.category) IN (${List.filled(categoryIds.length, '?').join(',')})',
      );
      parameters.addAll(categoryIds);
    }
    if (accountIds.isNotEmpty) {
      final placeholders = List.filled(accountIds.length, '?').join(',');
      where.add(
        '(t.account_id IN ($placeholders) OR t.from_account_id IN ($placeholders) OR t.to_account_id IN ($placeholders))',
      );
      parameters.addAll(accountIds);
      parameters.addAll(accountIds);
      parameters.addAll(accountIds);
    }
    final rows = _db.select('''
      SELECT t.*,c.name AS category_name,
             account.name AS account_name,source_account.name AS from_account_name,
             destination_account.name AS to_account_name
      FROM transactions t
      LEFT JOIN categories c ON c.id=t.category_id
      LEFT JOIN accounts account ON account.id=t.account_id
      LEFT JOIN accounts source_account ON source_account.id=t.from_account_id
      LEFT JOIN accounts destination_account ON destination_account.id=t.to_account_id
      WHERE ${where.join(' AND ')} ORDER BY t.occurred_at,t.id
      ''', parameters);
    return rows
        .map((row) {
          final transactionId = row['id'] as String;
          return <String, Object?>{
            'id': transactionId,
            'occurredAt': DateTime.fromMillisecondsSinceEpoch(
              row['occurred_at'] as int,
              isUtc: true,
            ).toIso8601String(),
            'type': row['kind'],
            'amountMinor': row['amount_minor'],
            'currency': row['currency'],
            'otherAmountMinor': row['other_amount_minor'],
            'otherCurrency': row['other_currency'],
            'description': row['description'],
            'note': row['note'],
            'categoryId': row['category_id'] ?? row['category'],
            'category': row['category_name'] ?? row['category'] ?? 'Other',
            'accountId': row['account_id'],
            'account': row['account_name'],
            'fromAccountId': row['from_account_id'],
            'fromAccount': row['from_account_name'],
            'toAccountId': row['to_account_id'],
            'toAccount': row['to_account_name'],
            'origin': row['origin'],
            'reconciliationState': row['reconcile_state'],
            'confidence': row['confidence'],
            'evidence': evidenceForTransaction(transactionId)
                .map(
                  (item) => {
                    'id': item.id,
                    'observedAt': item.observedAt.toIso8601String(),
                    'source': item.sourceName,
                    'sourceKind': item.sourceKind,
                    'title': item.rawTitle,
                    'body': item.rawBody,
                    'parserId': item.parserId,
                    'parserVersion': item.parserVersion,
                    'confidence': item.confidence,
                    'reasons': item.reasonCodes,
                    'reference': item.reference,
                  },
                )
                .toList(growable: false),
          };
        })
        .toList(growable: false);
  }

  List<Map<String, Object?>> exportAccounts() => _db
      .select('SELECT * FROM accounts WHERE archived = 0 ORDER BY name')
      .map(
        (row) => <String, Object?>{
          'id': row['id'],
          'name': row['name'],
          'type': row['type'],
          'currency': row['currency'],
          'institution': row['institution_name'],
          'suffix': row['account_suffix'],
          'openingBalanceMinor': row['opening_balance_minor'],
          'sourceIds': _db
              .select(
                'SELECT source_id FROM account_sources WHERE account_id = ?',
                [row['id']],
              )
              .map((source) => source['source_id'])
              .toList(growable: false),
        },
      )
      .toList(growable: false);

  Map<String, int> spendingByCategory({
    DateTime? month,
    DateTime? from,
    DateTime? to,
    String? currency,
  }) {
    // An entry counts in the currency its account keeps, archived or not, and
    // only once it has a figure in it.
    final home = homeCurrency;
    // Either a month, or any window Home's period setting resolves to.
    final start = from ?? DateTime(month!.year, month.month);
    final end = to ?? DateTime(month!.year, month.month + 1);
    return {
      for (final row in _db.select(
        '''
        SELECT COALESCE(c.name,t.category,'Other') AS category_name,
               SUM(t.amount_minor) AS total
        FROM transactions t LEFT JOIN categories c ON c.id = t.category_id
        LEFT JOIN accounts a ON a.id = t.account_id
        WHERE t.deleted_at IS NULL AND t.kind = 'expense'
          AND t.debt_id IS NULL
          AND t.currency = ? AND COALESCE(a.currency, ?) = t.currency
          AND t.occurred_at >= ? AND t.occurred_at < ?
        GROUP BY COALESCE(c.name,t.category,'Other') ORDER BY total DESC
        ''',
        [
          currency ?? home,
          home,
          start.toUtc().millisecondsSinceEpoch,
          end.toUtc().millisecondsSinceEpoch,
        ],
      ))
        row['category_name'] as String: row['total'] as int,
    };
  }

  DateTime? get lastCsvImportAt {
    final rows = _db.select(
      "SELECT MAX(completed_at) AS value FROM import_batches WHERE status = 'committed'",
    );
    final value = rows.first['value'] as int?;
    return value == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
  }

  Map<String, Object?>? rememberedCsvMapping({
    required String accountId,
    required String headerFingerprint,
  }) {
    final rows = _db.select(
      'SELECT * FROM csv_mappings WHERE account_id = ? AND header_fingerprint = ? LIMIT 1',
      [accountId, headerFingerprint],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return {
      'id': row['id'],
      'name': row['name'],
      'delimiter': row['delimiter'],
      'mapping': jsonDecode(row['mapping_json'] as String),
      'dateFormat': row['date_format'],
      'amountSignConvention': row['amount_sign_convention'],
    };
  }

  String rememberCsvMapping({
    required String name,
    required String accountId,
    required String headerFingerprint,
    required String delimiter,
    required Map<String, Object?> mapping,
    required String dateFormat,
    String? amountSignConvention,
  }) {
    final existing = _db.select(
      'SELECT id FROM csv_mappings WHERE account_id = ? AND header_fingerprint = ?',
      [accountId, headerFingerprint],
    );
    final id = existing.isEmpty ? _ids.v4() : existing.first['id'] as String;
    _db.execute(
      '''
      INSERT INTO csv_mappings(
        id,name,account_id,header_fingerprint,delimiter,mapping_json,date_format,
        amount_sign_convention,last_used_at,created_at
      ) VALUES (?,?,?,?,?,?,?,?,?,?)
      ON CONFLICT(account_id,header_fingerprint) DO UPDATE SET
        name=excluded.name,delimiter=excluded.delimiter,mapping_json=excluded.mapping_json,
        date_format=excluded.date_format,amount_sign_convention=excluded.amount_sign_convention,
        last_used_at=excluded.last_used_at
      ''',
      [
        id,
        name,
        accountId,
        headerFingerprint,
        delimiter,
        jsonEncode(mapping),
        dateFormat,
        amountSignConvention,
        _now,
        _now,
      ],
    );
    return id;
  }

  bool wasFileImported({
    required String fileSha256,
    required String accountId,
  }) => _db.select(
    "SELECT id FROM import_batches WHERE file_sha256 = ? AND account_id = ? AND status = 'committed' LIMIT 1",
    [fileSha256, accountId],
  ).isNotEmpty;

  bool probableEvidenceDuplicate({
    required String accountId,
    required EntryDirection direction,
    required Money amount,
    required DateTime occurredAt,
    required String description,
    String? reference,
    int? balanceMinor,
    String? dedupeFingerprint,
    String? sourceId,
  }) {
    final start = occurredAt
        .toUtc()
        .subtract(const Duration(days: 1))
        .millisecondsSinceEpoch;
    final end = occurredAt
        .toUtc()
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
    final rows = _db.select(
      '''
      SELECT c.reference,c.description,c.occurred_at,r.payload_json
      FROM event_candidates c
      JOIN raw_observations r ON r.id = c.observation_id
      WHERE c.account_id = ? AND c.direction = ? AND c.amount_minor = ?
        AND c.currency = ? AND c.occurred_at BETWEEN ? AND ?
      ''',
      [
        accountId,
        direction.name,
        amount.minorUnits,
        amount.currency,
        start,
        end,
      ],
    );
    final normalizedDescription = _normalizeMatchText(description);
    return rows.any((row) {
      final payload = _tryJsonMap(row['payload_json'] as String?);
      final existingFingerprint = payload?['dedupeFingerprint'] as String?;
      if (dedupeFingerprint != null && existingFingerprint != null) {
        return dedupeFingerprint == existingFingerprint;
      }
      if (reference != null &&
          reference.trim().isNotEmpty &&
          row['reference']?.toString().toLowerCase() ==
              reference.toLowerCase()) {
        return true;
      }
      final existingDescription = _normalizeMatchText(
        row['description'] as String? ?? '',
      );
      final time = DateTime.fromMillisecondsSinceEpoch(
        row['occurred_at'] as int,
        isUtc: true,
      );
      return normalizedDescription.isNotEmpty &&
          normalizedDescription == existingDescription &&
          time.difference(occurredAt.toUtc()).abs() <= const Duration(days: 1);
    });
  }

  Map<String, Object?>? _tryJsonMap(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      return null;
    }
    return null;
  }

  String createImportBatch({
    required String fileName,
    required String fileSha256,
    required String accountId,
    required Map<String, Object?> mapping,
    required int rowCount,
    String? sourceId,
    String? mappingId,
  }) {
    final id = _ids.v4();
    _db.execute(
      '''
      INSERT INTO import_batches(
        id,file_name,file_sha256,account_id,source_id,mapping_id,mapping_json,
        status,row_count,started_at
      ) VALUES (?,?,?,?,?,?,?,'previewed',?,?)
      ''',
      [
        id,
        fileName,
        fileSha256,
        accountId,
        sourceId,
        mappingId,
        jsonEncode(mapping),
        rowCount,
        _now,
      ],
    );
    return id;
  }

  void recordImportRow({
    required String batchId,
    required int rowNumber,
    required Map<String, Object?> raw,
    required String status,
    Map<String, Object?>? normalized,
    String? errorMessage,
    String? rawObservationId,
  }) {
    _db.execute(
      '''
      INSERT OR REPLACE INTO import_rows(
        id,batch_id,row_number,raw_json,normalized_json,status,error_message,raw_observation_id
      ) VALUES (?,?,?,?,?,?,?,?)
      ''',
      [
        '$batchId:$rowNumber',
        batchId,
        rowNumber,
        jsonEncode(raw),
        normalized == null ? null : jsonEncode(normalized),
        status,
        errorMessage,
        rawObservationId,
      ],
    );
  }

  void finishImportBatch({
    required String batchId,
    required int importedCount,
    required int errorCount,
    required int duplicateCount,
  }) {
    _db.execute(
      '''
      UPDATE import_batches SET status='committed',imported_count=?,error_count=?,
        duplicate_count=?,completed_at=? WHERE id=?
      ''',
      [importedCount, errorCount, duplicateCount, _now, batchId],
    );
  }

  String _normalizeMatchText(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  List<StoredSource> sources({String? accountId}) {
    final rows = accountId == null
        ? _db.select('SELECT * FROM sources ORDER BY display_name')
        : _db.select(
            '''
            SELECT s.* FROM sources s
            JOIN account_sources a ON a.source_id = s.id
            WHERE a.account_id = ? ORDER BY a.priority DESC, s.display_name
            ''',
            [accountId],
          );
    return rows.map(_sourceFromRow).toList(growable: false);
  }

  void rememberAndroidSources(Iterable<Map<String, Object?>> sourceRows) {
    for (final row in sourceRows) {
      final packageName = row['packageName'] as String?;
      if (packageName == null || packageName.isEmpty) continue;
      final existing = _db.select(
        'SELECT id FROM sources WHERE package_name = ? AND sender_pattern IS NULL LIMIT 1',
        [packageName],
      );
      final id = existing.isEmpty ? _ids.v4() : existing.first['id'] as String;
      final icon = row['iconPng'];
      _db.execute(
        '''
        INSERT INTO sources(
          id,kind,display_name,package_name,icon_png,enabled,last_event_at,created_at,updated_at
        ) VALUES (?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET
          display_name=excluded.display_name,
          icon_png=COALESCE(excluded.icon_png,sources.icon_png),
          enabled=excluded.enabled,
          last_event_at=COALESCE(excluded.last_event_at,sources.last_event_at),
          updated_at=excluded.updated_at
        ''',
        [
          id,
          'androidApp',
          row['label'] as String? ?? packageName,
          packageName,
          icon is Uint8List
              ? icon
              : icon is List
              ? Uint8List.fromList(icon.cast<int>())
              : null,
          row['configured'] == true ? 1 : 0,
          (row['lastObservedAt'] as num?)?.toInt(),
          _now,
          _now,
        ],
      );
    }
  }

  String addSmsSenderSource({
    required String packageName,
    required String senderPattern,
    required String displayName,
    String? institutionName,
  }) {
    final id = _ids.v4();
    _db.execute(
      '''
      INSERT INTO sources(
        id,kind,display_name,package_name,sender_pattern,institution_name,enabled,created_at,updated_at
      ) VALUES (?,?,?,?,?,?,1,?,?)
      ''',
      [
        id,
        'smsSender',
        displayName,
        packageName,
        senderPattern,
        institutionName,
        _now,
        _now,
      ],
    );
    return id;
  }

  void attachSource({
    required String accountId,
    required String sourceId,
    String? parserDefinitionId,
  }) {
    _db.execute(
      '''
      INSERT INTO account_sources(account_id,source_id,parser_definition_id,created_at)
      VALUES (?,?,?,?)
      ON CONFLICT(account_id,source_id) DO UPDATE SET
        parser_definition_id=excluded.parser_definition_id
      ''',
      [accountId, sourceId, parserDefinitionId, _now],
    );
    final source = _db.select('SELECT package_name FROM sources WHERE id = ?', [
      sourceId,
    ]);
    if (source.isNotEmpty && source.first['package_name'] != null) {
      _reparseSource(source.first['package_name'] as String, accountId);
    }
  }

  void detachSource({required String accountId, required String sourceId}) {
    _db.execute(
      'DELETE FROM account_sources WHERE account_id = ? AND source_id = ?',
      [accountId, sourceId],
    );
  }

  StoredSource _sourceFromRow(Row row) => StoredSource(
    id: row['id'] as String,
    kind: row['kind'] as String,
    displayName: row['display_name'] as String,
    enabled: row['enabled'] == 1,
    packageName: row['package_name'] as String?,
    senderPattern: row['sender_pattern'] as String?,
    institutionName: row['institution_name'] as String?,
    iconPng: row['icon_png'] as Uint8List?,
    lastEventAt: row['last_event_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            row['last_event_at'] as int,
            isUtc: true,
          ),
  );

  String addAccount({
    required String name,
    required AccountType type,
    String? currency,
    String? institutionName,
    String? accountSuffix,
    int openingBalanceMinor = 0,
    String? sourcePackage,
    Iterable<String> sourceIds = const [],
  }) {
    final id = _ids.v4();
    _db.execute(
      '''
      INSERT INTO accounts(
        id,name,type,currency,source_package,institution_name,account_suffix,
        opening_balance_minor,archived,created_at,updated_at
      ) VALUES (?,?,?,?,?,?,?,?,0,?,?)
      ''',
      [
        id,
        name.trim(),
        type.name,
        currency?.toUpperCase() ?? homeCurrency,
        sourcePackage,
        institutionName?.trim(),
        accountSuffix?.trim(),
        openingBalanceMinor,
        _now,
        _now,
      ],
    );
    if (_onboardingComplete()) _stampHomeCurrency();
    for (final sourceId in sourceIds) {
      attachSource(accountId: id, sourceId: sourceId);
    }
    if (sourcePackage != null) {
      final source = _db.select(
        'SELECT id FROM sources WHERE package_name = ? AND sender_pattern IS NULL LIMIT 1',
        [sourcePackage],
      );
      if (source.isNotEmpty) {
        attachSource(accountId: id, sourceId: source.first['id'] as String);
      } else {
        _reparseSource(sourcePackage, id);
      }
    }
    return id;
  }

  void updateAccountSource(String accountId, String? packageName) {
    _db.execute(
      'UPDATE accounts SET source_package = NULL WHERE source_package = ?',
      [packageName],
    );
    _db.execute('UPDATE accounts SET source_package = ? WHERE id = ?', [
      packageName,
      accountId,
    ]);
    if (packageName != null) _reparseSource(packageName, accountId);
  }

  void updateAccount({
    required String id,
    required String name,
    required AccountType type,
    String? institutionName,
    String? accountSuffix,
  }) {
    _db.execute(
      'UPDATE accounts SET name=?, type=?, institution_name=?, account_suffix=?, updated_at=? WHERE id=?',
      [
        name.trim(),
        type.name,
        institutionName?.trim(),
        accountSuffix?.trim(),
        _now,
        id,
      ],
    );
  }

  void setAccountCurrentBalance({
    required String id,
    required int currentBalanceMinor,
    required int targetBalanceMinor,
  }) {
    final account = _db.select(
      'SELECT id FROM accounts WHERE id = ? AND archived = 0 LIMIT 1',
      [id],
    );
    if (account.isEmpty) throw StateError('Account was not found.');
    final difference = targetBalanceMinor - currentBalanceMinor;
    if (difference == 0) return;
    // Written as an entry rather than folded into the opening balance.
    //
    // Moving the baseline silently made the account read correctly while
    // explaining nothing: the ledger showed no reason for the change, and
    // Home -- which is a picture of what came in and what went out -- could
    // not see it at all. Money that appeared or vanished is exactly the kind
    // of thing Home exists to show. As a manual, locked entry it also
    // survives reconcile, which rebuilds everything automatic.
    addManualTransaction(
      kind: difference < 0 ? TransactionKind.expense : TransactionKind.income,
      amountMinor: difference.abs(),
      occurredAt: DateTime.fromMillisecondsSinceEpoch(_now, isUtc: true),
      accountId: id,
      description: 'Balance adjustment',
      categoryId: 'balance-adjustment',
    );
  }

  void archiveAccount(String id) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'UPDATE accounts SET archived = 1, source_package = NULL, updated_at = ? WHERE id = ?',
        [_now, id],
      );
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  Account? latestArchivedAccount() {
    final rows = _db.select(
      'SELECT * FROM accounts WHERE archived = 1 ORDER BY updated_at DESC, created_at DESC LIMIT 1',
    );
    return rows.isEmpty ? null : _accountFromRow(rows.first);
  }

  void restoreAccount(String id) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'UPDATE accounts SET archived = 0, updated_at = ? WHERE id = ? AND archived = 1',
        [_now, id],
      );
      // Older builds detached sources while archiving. Recover every package
      // already observed for this account without inventing new mappings.
      _db.execute(
        '''
        INSERT OR IGNORE INTO account_sources(account_id,source_id,created_at)
        SELECT ?, source.id, ? FROM sources source
        WHERE source.package_name IN (
          SELECT DISTINCT source_package FROM raw_observations
          WHERE account_id = ? AND source_package IS NOT NULL
        )
        ''',
        [id, _now, id],
      );
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  bool ingestNotification(Map<String, Object?> envelope) =>
      _ingestNotification(envelope, reconcile: true);

  /// Ingests a batch, reconciling once at the end instead of once per
  /// notification.
  ///
  /// Reconciliation rebuilds every automatic transaction from all stored
  /// evidence and compares every leg against every other, so doing it per
  /// notification made draining a queued backlog cost roughly
  /// `backlog x ledger²` and locked the UI isolate. Returns one flag per
  /// envelope, in order, so the caller can acknowledge exactly what landed.
  List<bool> ingestNotifications(
    List<Map<String, Object?>> envelopes, {
    bool reconcile = true,
  }) {
    final results = [
      for (final envelope in envelopes)
        _ingestNotification(envelope, reconcile: false),
    ];
    if (reconcile && results.contains(true)) _reconcile();
    return results;
  }

  /// Rebuilds automatic transactions from the evidence stored so far. Only
  /// needed after [ingestNotifications] was told to defer it.
  void reconcilePendingEvidence() => _reconcile();

  bool _ingestNotification(
    Map<String, Object?> envelope, {
    required bool reconcile,
    bool filterNoise = true,
  }) {
    // Dropped rather than stored: a foreground-service notice is furniture,
    // and Android re-posts it, so anything short of discarding it produces
    // the same non-question again tomorrow. Reported as handled, because it
    // was -- there is nothing here to come back to.
    if (filterNoise && isBackgroundServiceNotice(envelope)) return true;
    final stablePayload = Map<String, Object?>.from(envelope)
      ..remove('id')
      ..remove('capturedAt')
      ..remove('capturedAtEpochMs');
    final payloadJson = jsonEncode(stablePayload);
    final contentHash =
        envelope['contentHash'] as String? ??
        sha256.convert(utf8.encode(payloadJson)).toString();
    final notificationKey =
        envelope['notificationKey'] as String? ??
        'unknown:${envelope['packageName']}';
    final externalId =
        envelope['snapshotHash'] as String? ?? '$notificationKey:$contentHash';
    final packageName = envelope['packageName'] as String?;
    final existing = _db.select(
      "SELECT id FROM raw_observations WHERE kind = 'notification' AND external_id = ?",
      [externalId],
    );
    if (existing.isNotEmpty) return true;
    final text = _notificationText(envelope);
    final sourceAccount = packageName == null
        ? null
        : _matchSourceAccount(packageName, text);
    // An app the user configured but never attached to an account still has a
    // row in `sources` carrying the name Android gave it. Without this the
    // alert stores no source_id, the LEFT JOIN finds nothing, and Review ends
    // up naming the app by its package id -- for exactly the alerts that most
    // need answering, since an unattached app is why they are stuck.
    final sourceId =
        (sourceAccount?['source_id'] as String?) ??
        (packageName == null ? null : _sourceIdForPackage(packageName));
    // A source configured with an explicit sender pattern is the user saying
    // exactly where these belong, so it is never second-guessed. Otherwise
    // the alert's own contents decide: one messaging app delivers every
    // bank's SMS, and following the app would file them all into whichever
    // account that app happens to be attached to.
    final hasExplicitSenderRule =
        (sourceAccount?['sender_pattern'] as String?)?.isNotEmpty == true;
    final routed = hasExplicitSenderRule
        ? null
        : const AccountRouter().route(
            text: text,
            sender: _notificationSender(envelope),
            accounts: _accountProfiles(),
          );
    // A shared source never lends its own account to an alert it could not
    // route: that is precisely how every bank's SMS ended up filed under
    // whichever account the messaging app happened to be attached to.
    final attached = isSharedSource(packageName)
        ? null
        : sourceAccount?['account_id'] as String?;
    // An app attached to one account speaks for that account. Wallets name
    // the bank behind them in almost every message they send -- "Rs. 10,000
    // loaded through Northbank-9001 linked account" -- and reading that
    // mention
    // as the subject filed a top-up of the wallet against the bank it came
    // out of, which then read as income there. Only the text naming an
    // account by its registered number outranks the attachment; a bank's
    // name appearing in the sentence does not.
    final accountId = (attached != null && routed?.namesAccountNumber != true)
        ? attached
        : (routed?.accountId ?? attached);
    final postedAt =
        (envelope['postedAt'] as num?)?.toInt() ??
        (envelope['postedAtEpochMs'] as num?)?.toInt() ??
        _now;
    final raw = RawObservation(
      id: _ids.v4(),
      kind: ObservationKind.notification,
      observedAt: DateTime.fromMillisecondsSinceEpoch(postedAt, isUtc: true),
      title: envelope['title'] as String?,
      body: text,
      sourcePackage: packageName,
      accountId: accountId,
      externalId: externalId,
      sourceId: sourceId,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(
        (envelope['capturedAt'] as num?)?.toInt() ??
            (envelope['capturedAtEpochMs'] as num?)?.toInt() ??
            _now,
        isUtc: true,
      ),
      snapshot: packageName == null
          ? null
          : RawNotificationSnapshot(
              packageName: packageName,
              postedAt: DateTime.fromMillisecondsSinceEpoch(
                postedAt,
                isUtc: true,
              ),
              notificationKey: notificationKey,
              title: envelope['title'] as String?,
              text: (envelope['text'] ?? envelope['body']) as String?,
              bigText: envelope['bigText'] as String?,
              subText: envelope['subText'] as String?,
              sender: _notificationSender(envelope),
            ),
    );
    _insertRawAndParse(
      raw,
      sourceId: sourceId,
      payloadJson: payloadJson,
      contentHash: contentHash,
    );
    final sequence =
        (_db.select(
              'SELECT COUNT(*) AS count FROM raw_notification_snapshots WHERE notification_key = ?',
              [notificationKey],
            ).first['count']
            as int) +
        1;
    _db.execute(
      '''
      INSERT OR IGNORE INTO raw_notification_snapshots(
        id,raw_observation_id,notification_key,snapshot_sequence,content_hash,
        posted_at,captured_at,payload_json
      ) VALUES (?,?,?,?,?,?,?,?)
      ''',
      [
        _ids.v4(),
        raw.id,
        notificationKey,
        sequence,
        contentHash,
        postedAt,
        (envelope['capturedAt'] as num?)?.toInt() ??
            (envelope['capturedAtEpochMs'] as num?)?.toInt() ??
            _now,
        jsonEncode(envelope),
      ],
    );
    if (sourceId != null) {
      _db.execute(
        'UPDATE sources SET last_event_at = ?, updated_at = ? WHERE id = ?',
        [_now, _now, sourceId],
      );
    }
    if (reconcile) _reconcile();
    return true;
  }

  /// The SMS sender recorded with a stored capture, if any. Routing history
  /// needs the same signal live ingestion uses.
  String? _storedSender(String? payloadJson) {
    if (payloadJson == null || payloadJson.isEmpty) return null;
    try {
      final decoded = jsonDecode(payloadJson);
      return decoded is Map<String, Object?>
          ? _notificationSender(decoded)
          : null;
    } on FormatException {
      return null;
    }
  }

  /// Reads a message the owner sent here by hand, without keeping any of it:
  /// the same parser and the same router an alert goes through, and no row is
  /// written. [accountId] is the account it names, if it names one.
  ({EventCandidate? candidate, bool saysWhichWay, String? accountId})
  readMessage(String text) {
    final observation = RawObservation(
      id: 'message',
      kind: ObservationKind.manual,
      observedAt: DateTime.now(),
      body: text,
      // The parser reads nothing that has no account. This one is not looked
      // up, and goes nowhere.
      accountId: 'message',
    );
    final said = _parser.parseDetailed(observation).candidate;
    return (
      candidate:
          said ??
          _parser
              .parseDetailed(observation, assumeDirection: EntryDirection.debit)
              .candidate,
      saysWhichWay: said != null,
      accountId: const AccountRouter()
          .route(text: text, accounts: _accountProfiles())
          ?.accountId,
    );
  }

  List<AccountProfile> _accountProfiles() => _db
      .select(
        // Cash is never a candidate. It has no app and no account number, so
        // it can only ever be matched by its name -- and the moment one
        // exists, every message containing the word "cash" routes to it,
        // starting with "cash withdrawn", which is the one message that
        // must reach the bank account it actually left.
        "SELECT id, name, institution_name, account_suffix FROM accounts "
        "WHERE archived = 0 AND type != 'cash'",
      )
      .map(
        (row) => AccountProfile(
          id: row['id'] as String,
          name: row['name'] as String? ?? '',
          institution: row['institution_name'] as String? ?? '',
          suffix: row['account_suffix'] as String? ?? '',
        ),
      )
      .toList(growable: false);

  Row? _matchSourceAccount(String packageName, String notificationText) {
    final candidates = _db.select(
      '''
      SELECT s.id AS source_id,s.sender_pattern,a.account_id
      FROM sources s
      JOIN account_sources a ON a.source_id = s.id
      JOIN accounts account ON account.id = a.account_id
      WHERE s.package_name = ? AND s.enabled = 1 AND account.archived = 0
      ORDER BY CASE WHEN s.sender_pattern IS NULL THEN 0 ELSE 1 END DESC,
               a.priority DESC
      ''',
      [packageName],
    );
    final matched = candidates.where((row) {
      final pattern = row['sender_pattern'] as String?;
      if (pattern == null || pattern.isEmpty) return true;
      try {
        return RegExp(pattern, caseSensitive: false).hasMatch(notificationText);
      } on FormatException {
        return notificationText.toLowerCase().contains(pattern.toLowerCase());
      }
    }).toList();
    if (matched.isEmpty) return null;
    final specific = matched
        .where((row) => row['sender_pattern'] != null)
        .toList();
    if (specific.length == 1) return specific.single;
    final accountIds = matched.map((row) => row['account_id']).toSet();
    return accountIds.length == 1 ? matched.first : null;
  }

  String _notificationText(Map<String, Object?> envelope) {
    final values = <String>[];
    void collect(Object? value) {
      if (value is String && value.trim().isNotEmpty) {
        values.add(value.trim());
      } else if (value is Iterable) {
        for (final item in value) {
          collect(item);
        }
      } else if (value is Map) {
        for (final item in value.values) {
          collect(item);
        }
      }
    }

    for (final key in const [
      'title',
      'bigTitle',
      'body',
      'text',
      'bigText',
      'subText',
      'summaryText',
      'infoText',
      'textLines',
      'messages',
    ]) {
      collect(envelope[key]);
    }
    return values.toSet().join(' ');
  }

  String? _notificationSender(Map<String, Object?> envelope) {
    final direct = envelope['sender'] as String?;
    if (direct?.trim().isNotEmpty == true) return direct!.trim();
    final messages = envelope['messages'];
    if (messages is Iterable) {
      for (final message in messages) {
        if (message is Map && message['sender'] is String) {
          final sender = (message['sender'] as String).trim();
          if (sender.isNotEmpty) return sender;
        }
      }
    }
    final notification = envelope['notification'];
    if (notification is Map && notification['messages'] is Iterable) {
      for (final message in notification['messages'] as Iterable) {
        if (message is Map && message['sender'] is String) {
          final sender = (message['sender'] as String).trim();
          if (sender.isNotEmpty) return sender;
        }
      }
    }
    return null;
  }

  /// The single place a parse outcome becomes a stored status. 'ignored'
  /// is the quiet bucket: on record, never presented as pending work.
  static String _statusName(ParseStatus status) => switch (status) {
    ParseStatus.parsed => 'parsed',
    // No account is mapped yet — attaching one makes this readable, so it
    // stays actionable.
    ParseStatus.invalid => 'error',
    // An amount was present but could not be pinned down: this may well be
    // a payment, so it is worth a person's attention.
    ParseStatus.ambiguous => 'review',
    // No amount at all. An enabled source carries everything the app posts
    // — OTPs, delivery notices, personal messages — and none of that is a
    // transaction. Kept on record, but never presented as pending work.
    ParseStatus.unsupported => 'ignored',
  };

  void _insertRawAndParse(
    RawObservation raw, {
    String? sourceId,
    String payloadJson = '{}',
    String? contentHash,
  }) {
    final result = _parser.parseDetailed(raw);
    final candidate = result.candidate;
    debugPrint(
      'SpendWiseNotif: parse pkg=${raw.sourcePackage} status=${result.status} '
      'accountId=${raw.accountId} reasons=${result.reasons}',
    );
    final storedStatus = _statusName(result.status);
    _db.execute(
      'INSERT OR IGNORE INTO raw_observations(id,kind,external_id,source_package,account_id,observed_at,title,body,parse_status,parse_error,source_id,content_hash,payload_json) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        raw.id,
        raw.kind.name,
        raw.externalId ?? raw.id,
        raw.sourcePackage,
        raw.accountId,
        raw.observedAt.toUtc().millisecondsSinceEpoch,
        raw.title,
        raw.body,
        storedStatus,
        candidate == null ? result.reasons.join(' ') : null,
        sourceId,
        contentHash,
        payloadJson,
      ],
    );
    if (candidate != null) _insertCandidate(candidate);
  }

  void _insertCandidate(EventCandidate item) {
    final stated = item.observation.kind == ObservationKind.notification
        ? _parser.statedBalance(_textOf(item.observation))
        : null;
    _db.execute(
      'INSERT OR REPLACE INTO event_candidates(id,observation_id,account_id,direction,amount_minor,currency,occurred_at,counterparty,reference,description,confidence,candidate_type,parser_id,parser_version,reasons_json,stated_balance_minor,stated_balance_currency) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        item.id,
        item.observation.id,
        item.accountId,
        item.direction.name,
        item.amount.minorUnits,
        item.amount.currency,
        item.occurredAt.toUtc().millisecondsSinceEpoch,
        item.counterparty,
        item.reference,
        item.description,
        item.confidence,
        item.type.name,
        item.parserId,
        item.parserVersion,
        jsonEncode(item.reasons),
        stated?.minorUnits,
        stated?.currency,
      ],
    );
    _db.execute(
      '''
      INSERT OR REPLACE INTO financial_evidence(
        id,raw_observation_id,source_id,account_id,amount_minor,currency,direction,
        transaction_type,occurred_at,counterparty,reference_id,description,
        parser_id,parser_version,confidence,reason_codes_json,created_at
      ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
      ''',
      [
        'evidence:${item.id}',
        item.observation.id,
        item.observation.sourceId,
        item.accountId,
        item.amount.minorUnits,
        item.amount.currency,
        item.direction.name,
        item.type.name,
        item.occurredAt.toUtc().millisecondsSinceEpoch,
        item.counterparty,
        item.reference,
        item.description,
        item.parserId,
        item.parserVersion,
        (item.confidence * 100).round().clamp(0, 100),
        jsonEncode(item.reasons),
        _now,
      ],
    );
  }

  static String _textOf(RawObservation raw) =>
      raw.snapshot?.combinedText ?? '${raw.title ?? ''} ${raw.body}';

  /// Holds an account against the balances its own alerts state, or null when
  /// there is nothing worth saying.
  ///
  /// [ledger] is what the screens are showing, with [running] its
  /// [LedgerSnapshot.accountRunningBalances].
  BankCheck? checkAgainstBank(
    String accountId, {
    required LedgerSnapshot ledger,
    required Map<String, Map<String, int>> running,
  }) {
    final account = ledger.accounts
        .where((it) => it.id == accountId)
        .firstOrNull;
    // A card's figure is credit left or money owed, and which is not said.
    if (account == null || account.type == AccountType.card) return null;
    final said = <String, List<(int, int)>>{};
    for (final row in _db.select(
      'SELECT evidence.transaction_id, candidate.stated_balance_minor, '
      'raw.observed_at FROM event_candidates candidate '
      'JOIN transaction_evidence evidence '
      'ON evidence.observation_id = candidate.observation_id '
      'JOIN raw_observations raw ON raw.id = candidate.observation_id '
      'WHERE candidate.account_id = ? AND candidate.stated_balance_currency = ?',
      [accountId, account.currency],
    )) {
      (said[row['transaction_id'] as String] ??= []).add((
        row['stated_balance_minor'] as int,
        row['observed_at'] as int,
      ));
    }
    if (said.isEmpty) return null;
    final entries = [
      for (final item in ledger.transactions.reversed)
        if (running[item.id]?[accountId] != null) item,
    ];
    final stated = <Stated>[
      for (final item in entries)
        // Two alerts for one payment confirm it once, and two that disagree
        // about it say nothing.
        if (said[item.id] case final alerts?
            when alerts.every((it) => it.$1 == alerts.first.$1))
          (
            entryId: item.id,
            at: DateTime.fromMillisecondsSinceEpoch(
              alerts.map((it) => it.$2).reduce(min),
              isUtc: true,
            ),
            saidMinor: alerts.first.$1,
            hereMinor: running[item.id]![accountId]!,
          ),
    ];
    return compareWithBank(
      stated,
      explained: (gap, last) =>
          _explains(gap, last, accountId, ledger, entries),
    );
  }

  /// Whether something the ledger already knows of could be the difference.
  bool _explains(
    BankGap gap,
    Stated last,
    String accountId,
    LedgerSnapshot ledger,
    List<CanonicalTransaction> entries,
  ) {
    int place(Stated it) => entries.indexWhere((e) => e.id == it.entryId);
    final from = place(gap.before), to = place(gap.after);
    final starts = entries[from].occurredAt.millisecondsSinceEpoch;
    final ends = entries[to].occurredAt.millisecondsSinceEpoch;
    // Where it could have gone, and what no alert has been held against yet.
    final loose = [
      ...entries.getRange(from + 1, to),
      ...entries.skip(place(last) + 1),
    ];
    final byHand = {
      for (final row in _db.select(
        "SELECT id FROM transactions WHERE category_id = 'balance-adjustment'",
      ))
        row['id'] as String,
    };
    bool like(int minor) => (minor.abs() - gap.missingMinor.abs()).abs() < 100;

    // The same money here already: later than it happened, or twice, or still
    // being asked about. Or the owner has set the balance by hand since.
    if (loose.any(
      (it) =>
          it.needsReview ||
          byHand.contains(it.id) ||
          like(ledger.effectOn(it, accountId) ?? 0),
    )) {
      return true;
    }
    // A charge whose cost nobody has said, or an entry taken out by hand.
    if (_db.select(
      'SELECT 1 FROM transactions WHERE occurred_at BETWEEN ? AND ? '
      'AND ? IN (account_id,from_account_id,to_account_id) '
      'AND deleted_at IS NOT NULL LIMIT 1',
      [starts, ends, accountId],
    ).isNotEmpty) {
      return true;
    }
    final uncounted = ledger.uncountedIds;
    if (ledger.transactions.any(
      (it) =>
          uncounted.contains(it.id) &&
          !it.occurredAt.isBefore(entries[from].occurredAt) &&
          (it.accountId == accountId ||
              it.fromAccountId == accountId ||
              it.toAccountId == accountId),
    )) {
      return true;
    }
    // An alert that did come, and could not be read.
    if (_db.select(
      'SELECT 1 FROM raw_observations '
      "WHERE parse_status NOT IN ('parsed','ignored','duplicate') "
      'AND observed_at BETWEEN ? AND ? '
      'AND (account_id = ? OR account_id IS NULL) LIMIT 1',
      [
        min(starts, gap.before.at.millisecondsSinceEpoch),
        max(ends, gap.after.at.millisecondsSinceEpoch),
        accountId,
      ],
    ).isNotEmpty) {
      return true;
    }
    // A fee the alert itself names is known, and needs no entry invented.
    final charges = [
      for (final row in _db.select(
        'SELECT raw.* FROM raw_observations raw JOIN transaction_evidence it '
        'ON it.observation_id = raw.id WHERE it.transaction_id = ?',
        [gap.after.entryId],
      ))
        ..._parser.statedCharges(_textOf(_rawFromRow(row))),
    ];
    return gap.missingMinor < 0 &&
        (charges.any((it) => like(it.minorUnits)) ||
            like(charges.fold(0, (sum, it) => sum + it.minorUnits)));
  }

  void _reparseSource(String packageName, String accountId) {
    final rows = _db.select(
      "SELECT * FROM raw_observations WHERE source_package = ? AND parse_status != 'parsed'",
      [packageName],
    );
    for (final row in rows) {
      final raw = _rawFromRow(row, accountOverride: accountId);
      final candidate = _parser.parseDetailed(raw).candidate;
      if (candidate == null) continue;
      _db.execute(
        "UPDATE raw_observations SET account_id = ?, parse_status = 'parsed', parse_error = NULL WHERE id = ?",
        [accountId, raw.id],
      );
      _insertCandidate(candidate);
    }
    _reconcile();
  }

  String addManualTransaction({
    required TransactionKind kind,
    required int amountMinor,
    required DateTime occurredAt,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? description,
    String? note,

    /// Left out, it is the currency of the account the money moved on.
    String? currency,
    String? categoryId,
  }) {
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor');
    final id = _ids.v4();
    _db.execute(
      'INSERT INTO transactions(id,kind,amount_minor,currency,occurred_at,account_id,from_account_id,to_account_id,description,note,needs_review,locked,origin,category_id,category,reconcile_state,confidence,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        kind.name,
        amountMinor,
        currency ?? _keeps(fromAccountId ?? accountId),
        occurredAt.toUtc().millisecondsSinceEpoch,
        accountId,
        fromAccountId,
        toAccountId,
        description,
        note?.trim().isEmpty == true ? null : note?.trim(),
        0,
        1,
        TransactionOrigin.manual.name,
        categoryId,
        categoryId,
        'confirmed',
        100,
        _now,
      ],
    );
    return id;
  }

  bool get demoDataEnabled => _db
      .select("SELECT value FROM app_settings WHERE key = 'demo_data_enabled'")
      .any((row) => row['value'] == 'true');

  bool get showSavingsOnHome => _db
      .select("SELECT value FROM app_settings WHERE key = 'show_savings_home'")
      .any((row) => row['value'] == 'true');

  void setShowSavingsOnHome(bool enabled) {
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key,value) VALUES ('show_savings_home',?)",
      [enabled ? 'true' : 'false'],
    );
  }

  /// Sticky per-screen view choices.
  /// Deliberately a free-form key so a new toggle does not need a migration.
  String? viewPreference(String key) {
    final rows = _db.select('SELECT value FROM app_settings WHERE key = ?', [
      'view_$key',
    ]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void setViewPreference(String key, String value) {
    _db.execute('INSERT OR REPLACE INTO app_settings(key,value) VALUES (?,?)', [
      'view_$key',
      value,
    ]);
  }

  List<String> get ownNames {
    final rows = _db.select(
      "SELECT value FROM app_settings WHERE key = 'own_names_json'",
    );
    if (rows.isEmpty) return const [];
    return (jsonDecode(rows.first['value'] as String) as List).cast<String>();
  }

  void setOwnNames(List<String> names) {
    final cleaned = names
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key,value) VALUES ('own_names_json',?)",
      [jsonEncode(cleaned)],
    );
  }

  /// The moment this ledger began treating withdrawals as cash.
  ///
  /// Stamped once, the first time reconciliation runs after the feature
  /// arrived, and never moved again. It cannot be the cash account's own
  /// creation time: that account is made while reconciling the very
  /// withdrawal that calls for it, so its timestamp is always a fraction of a
  /// second later than the alert, and the withdrawal that created it would
  /// forever fall on the wrong side of its own cutoff.
  ///
  /// Anchoring it to a moment rather than to a transaction is also what keeps
  /// history intact. Reconciliation rebuilds automatic transactions from
  /// stored evidence every time it runs, so everything already in the ledger
  /// is re-derived on the first run after an upgrade -- and all of it is
  /// older than this stamp, so all of it keeps the meaning it was filed with.
  DateTime _cashRoutingFrom() {
    final rows = _db.select(
      "SELECT value FROM app_settings WHERE key = 'cash_routing_from'",
    );
    if (rows.isNotEmpty) {
      return DateTime.fromMillisecondsSinceEpoch(
        int.parse(rows.first['value'] as String),
      );
    }
    final now = DateTime.now();
    _db.execute(
      "INSERT OR REPLACE INTO app_settings(key,value) "
      "VALUES ('cash_routing_from',?)",
      ['${now.millisecondsSinceEpoch}'],
    );
    return now;
  }

  /// The cash account in [currency], if the owner has one. Never creates it.
  _CashAccount? _existingCashAccount(String currency) {
    final rows = _db.select(
      "SELECT id, created_at FROM accounts WHERE type = 'cash' "
      'AND archived = 0 AND currency = ? ORDER BY created_at LIMIT 1',
      [currency],
    );
    if (rows.isEmpty) return null;
    return _CashAccount(
      id: rows.first['id'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        rows.first['created_at'] as int,
      ),
    );
  }

  /// The cash account in [currency], made if it is not there yet. Notes in
  /// two currencies are two pockets, so there is one of these for each.
  ///
  /// Its creation time is the cutoff the reconciler uses. Reconciliation
  /// rebuilds automatic transactions from stored evidence, so without one the
  /// first run after cash arrived would reach back through every withdrawal
  /// ever made and call the lot of it money still in a pocket. The account
  /// starts the day it starts.
  _CashAccount _ensureCashAccount(String currency) {
    final existing = _existingCashAccount(currency);
    if (existing != null) return existing;
    final id = _ids.v4();
    final now = DateTime.now();
    _db.execute(
      '''
      INSERT INTO accounts(
        id,name,type,currency,source_package,institution_name,account_suffix,
        opening_balance_minor,archived,created_at,updated_at
      ) VALUES (?,?,?,?,NULL,NULL,NULL,0,0,?,?)
      ''',
      [
        id,
        currency == homeCurrency ? 'Cash' : '$currency Cash',
        AccountType.cash.name,
        currency,
        now.millisecondsSinceEpoch,
        now.millisecondsSinceEpoch,
      ],
    );
    return _CashAccount(id: id, createdAt: now);
  }

  /// The currency an account keeps, or the home one for no account.
  String _keeps(String? accountId) {
    final rows = _db.select('SELECT currency FROM accounts WHERE id = ?', [
      accountId,
    ]);
    return rows.isEmpty ? homeCurrency : rows.first['currency'] as String;
  }

  OwnIdentity _ownIdentity() {
    final suffixes = <String, String>{};
    final aliases = <String, Set<String>>{};
    for (final row in _db.select('''
      SELECT id, name, institution_name, account_suffix FROM accounts
      WHERE account_suffix IS NOT NULL AND account_suffix != ''
      ''')) {
      final digits = (row['account_suffix'] as String).replaceAll(
        RegExp(r'\D'),
        '',
      );
      if (digits.isEmpty) continue;
      final id = row['id'] as String;
      suffixes[id] = digits;
      // The words an alert would use for this account, longest first so
      // "northbank ltd" is tried before "northbank". The first word of a
      // multi-word institution is included because that is how the bank
      // writes itself beside a number: "Northbank-9001", not
      // "Northbank Ltd-9001".
      final words = <String>{};
      for (final label in [row['name'], row['institution_name']]) {
        final value = (label as String?)?.trim() ?? '';
        if (value.length < 3) continue;
        words.add(value);
        final head = value.split(RegExp(r'\s+')).first;
        if (head.length >= 3) words.add(head);
      }
      aliases[id] = words;
    }
    return OwnIdentity(
      names: ownNames.toSet(),
      accountSuffixes: suffixes,
      accountAliases: aliases,
    );
  }

  void seedDemoData() {
    if (demoDataEnabled) return;
    _db.execute('BEGIN IMMEDIATE');
    try {
      // Five accounts on a deliberate ladder: Accounts draws each one to
      // scale, so a seed with similar balances demonstrates none of that.
      // Three to spend from, large down to nearly empty, and two put away.
      //
      // Nothing here is prefixed "Demo". Demo rows are tracked by id in
      // `demo_entities`, so the prefix bought nothing and cost every
      // screenshot: a person judging the app by its pictures was reading
      // "Demo Meezan Current" where their own ledger will say a bank's name.
      final bank = addAccount(
        name: 'Meezan Current',
        type: AccountType.bank,
        institutionName: 'Meezan Bank',
        accountSuffix: '4821',
        openingBalanceMinor: 10205000,
      );
      final wallet = addAccount(
        name: 'SadaPay',
        type: AccountType.wallet,
        institutionName: 'SadaPay',
        accountSuffix: '9012',
        openingBalanceMinor: 2097000,
      );
      final pocket = addAccount(
        name: 'JazzCash',
        type: AccountType.wallet,
        institutionName: 'JazzCash',
        accountSuffix: '3388',
        openingBalanceMinor: 488000,
      );
      final emergency = addAccount(
        name: 'Emergency Fund',
        type: AccountType.savings,
        institutionName: 'Meezan Bank',
        accountSuffix: '5540',
        openingBalanceMinor: 23600000,
      );
      final hajj = addAccount(
        name: 'Hajj Fund',
        type: AccountType.savings,
        institutionName: 'UBL',
        accountSuffix: '6612',
        openingBalanceMinor: 8050000,
      );
      final now = clockNow();
      DateTime dayOf(int day, int hour) =>
          DateTime(now.year, now.month, day, hour);

      // The month is shaped to look like the app's own mark, because Home
      // draws that mark with these figures in it: one wide branch of money
      // still yours against one narrow branch of money gone. 152,600 in,
      // 32,000 spent, 15,000 lent and 20,000 put away leaves roughly three
      // quarters of the shape on the kept side, which is the proportion the
      // logo holds.
      //
      // Spread across the accounts, and across enough categories, so the
      // Ledger is not one column of the same name and the breakdown is a bar
      // rather than a block.
      final transactionIds = <String>[
        addManualTransaction(
          kind: TransactionKind.income,
          amountMinor: 15260000,
          occurredAt: dayOf(1, 9),
          accountId: bank,
          description: 'Salary',
          categoryId: 'income',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 1500000,
          occurredAt: dayOf(2, 11),
          accountId: bank,
          description: 'Rent',
          categoryId: 'bills',
        ),
        addManualTransaction(
          kind: TransactionKind.transfer,
          amountMinor: 1400000,
          occurredAt: dayOf(2, 12),
          accountId: bank,
          fromAccountId: bank,
          toAccountId: emergency,
          description: 'Into the emergency fund',
          categoryId: 'transfer',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 425000,
          occurredAt: dayOf(4, 10),
          accountId: bank,
          description: 'K-Electric bill',
          categoryId: 'bills',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 540000,
          occurredAt: dayOf(5, 18),
          accountId: bank,
          description: 'Imtiaz Super Market',
          categoryId: 'groceries',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 220000,
          occurredAt: dayOf(6, 8),
          accountId: bank,
          description: 'Shell fuel',
          categoryId: 'transport',
        ),
        addManualTransaction(
          kind: TransactionKind.transfer,
          amountMinor: 500000,
          occurredAt: dayOf(7, 13),
          accountId: bank,
          fromAccountId: bank,
          toAccountId: wallet,
          description: 'Top-up',
          categoryId: 'transfer',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 147000,
          occurredAt: dayOf(8, 20),
          accountId: wallet,
          description: 'Foodpanda',
          categoryId: 'food',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 280000,
          occurredAt: dayOf(9, 16),
          accountId: bank,
          description: 'Al-Fatah',
          categoryId: 'groceries',
        ),
        addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 88000,
          occurredAt: dayOf(10, 22),
          accountId: pocket,
          description: 'Careem home',
          categoryId: 'transport',
        ),
        addManualTransaction(
          kind: TransactionKind.transfer,
          amountMinor: 600000,
          occurredAt: dayOf(13, 10),
          accountId: bank,
          fromAccountId: bank,
          toAccountId: hajj,
          description: 'Into the Hajj fund',
          categoryId: 'transfer',
        ),
      ];

      // Money taken out of the bank is not money spent, and the cash bucket
      // is where the app puts it. An empty one reading zero at the top of
      // Accounts says nothing about that; a real balance shows the idea.
      final cash = _existingCashAccount(homeCurrency);
      if (cash != null) {
        transactionIds.add(
          addManualTransaction(
            kind: TransactionKind.transfer,
            amountMinor: 1200000,
            occurredAt: dayOf(11, 14),
            accountId: bank,
            fromAccountId: bank,
            toAccountId: cash.id,
            description: 'Cash withdrawal',
            categoryId: 'transfer',
          ),
        );
      }

      // Lent out, and not back yet. It is the one thing a bank alert cannot
      // tell from spending, so a ledger that never shows it demonstrates
      // nothing about the app's answer to it.
      final lent = addManualTransaction(
        kind: TransactionKind.expense,
        amountMinor: 1500000,
        occurredAt: dayOf(3, 17),
        accountId: bank,
        description: 'To Hamza',
      );
      transactionIds.add(lent);
      final loan = openDebt(
        transactionId: lent,
        kind: DebtKind.lent,
        counterparty: 'Hamza',
        note: 'Back at the end of the month',
      );
      // Registered for removal like everything else here. A debt is not a
      // transaction and does not go when one does: `transactions.debt_id`
      // cascades, but the debt row itself survives its opening entry being
      // deleted, so a demo loan left behind kept adding itself to what the
      // owner had out with somebody every time the toggle was flipped.
      _db.execute(
        "INSERT INTO demo_entities(entity_type,entity_id) VALUES ('debt',?)",
        [loan.id],
      );

      for (final id in [bank, wallet, pocket, emergency, hajj]) {
        _db.execute(
          "INSERT INTO demo_entities(entity_type,entity_id) VALUES ('account',?)",
          [id],
        );
      }
      for (final id in transactionIds) {
        _db.execute(
          "INSERT INTO demo_entities(entity_type,entity_id) VALUES ('transaction',?)",
          [id],
        );
      }
      _db.execute(
        "INSERT OR REPLACE INTO app_settings(key,value) VALUES ('demo_data_enabled','true')",
      );
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void removeDemoData() {
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        "DELETE FROM debts WHERE id IN (SELECT entity_id FROM demo_entities WHERE entity_type='debt')",
      );
      _db.execute(
        "DELETE FROM transactions WHERE id IN (SELECT entity_id FROM demo_entities WHERE entity_type='transaction')",
      );
      _db.execute(
        "DELETE FROM accounts WHERE id IN (SELECT entity_id FROM demo_entities WHERE entity_type='account')",
      );
      _db.execute('DELETE FROM demo_entities');
      _db.execute(
        "INSERT OR REPLACE INTO app_settings(key,value) VALUES ('demo_data_enabled','false')",
      );
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Removes a transaction, and remembers that it was removed.
  ///
  /// The soft-delete marker alone is not enough for anything reconcile
  /// rebuilds. Reconcile drops every unlocked automatic row and re-derives it
  /// from the evidence, so the marker went with the row and the transaction
  /// reappeared on the next alert -- and on the one after that. A tombstone
  /// outlives the row, because it is the deletion we have to remember, not
  /// the record.
  void deleteTransaction(String id) {
    _db.execute('UPDATE transactions SET deleted_at = ? WHERE id = ?', [
      _now,
      id,
    ]);
    final rows = _db.select(
      'SELECT kind,account_id,from_account_id,to_account_id,amount_minor,'
      'other_amount_minor,occurred_at FROM transactions WHERE id = ? LIMIT 1',
      [id],
    );
    void bury(String key, String? fingerprint) => _db.execute(
      'INSERT OR REPLACE INTO deleted_transactions(id,fingerprint,deleted_at) '
      'VALUES (?,?,?)',
      [key, fingerprint, _now],
    );
    final row = rows.firstOrNull;
    bury(id, row == null ? null : _deletionFingerprint(row));
    // The alert behind an answered charge still says what was charged, not
    // what it cost, so both figures have to stay deleted.
    if (row?['other_amount_minor'] case final int other) {
      bury(
        _otherTombstone(id),
        _deletionFingerprint({...row!, 'amount_minor': other}),
      );
    }
  }

  static String _otherTombstone(String id) => '$id:other';

  /// What the deletion was actually about: this money, on this account, at
  /// this moment.
  ///
  /// The transaction id is derived from the evidence, and evidence identity
  /// falls back to the capture key -- so the same alert captured twice yields
  /// two different ids for one payment. Matching on the money instead keeps a
  /// deletion meaningful across a re-capture. The timestamp is what keeps it
  /// narrow: two genuine payments of the same amount, from the same account,
  /// at the same millisecond, are the same payment.
  static String _deletionFingerprint(Map<String, Object?> row) => [
    row['kind'],
    row['account_id'] ?? row['from_account_id'] ?? '',
    row['to_account_id'] ?? '',
    row['amount_minor'],
    row['occurred_at'],
  ].join('|');

  /// Undoes [deleteTransaction] within the same session (e.g. a swipe-to-
  /// delete "Undo" snackbar). Lifting the tombstone is what makes undo work
  /// even when a reconcile has already hard-deleted the row: the evidence is
  /// still there, so the next pass rebuilds it.
  void restoreTransaction(String id) {
    _exhume([id]);
    _db.execute('UPDATE transactions SET deleted_at = NULL WHERE id = ?', [id]);
    if (_db.select('SELECT 1 FROM transactions WHERE id = ? LIMIT 1', [
      id,
    ]).isEmpty) {
      _reconcile();
    }
  }

  void _exhume(Iterable<String> ids) {
    for (final id in ids) {
      _db.execute('DELETE FROM deleted_transactions WHERE id IN (?,?)', [
        id,
        _otherTombstone(id),
      ]);
    }
  }

  void confirmTransaction(String id) {
    _db.execute(
      'UPDATE transactions SET needs_review = 0, locked = 1 WHERE id = ?',
      [id],
    );
  }

  /// Applies one Review decision to every alert it covers. Confirming a rule
  /// used to mean N round-trips through reconciliation; these are single
  /// statements so a ten-alert rule costs the same as a one-alert rule.
  void confirmTransactions(Iterable<String> ids) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return;
    final holes = List.filled(list.length, '?').join(',');
    _db.execute(
      'UPDATE transactions SET needs_review = 0, locked = 1 '
      'WHERE id IN ($holes)',
      list,
    );
  }

  /// How many times the same counterparty has to be filed under the same
  /// category before SpendWise starts doing it unasked.
  /// How many times a payee must be filed the same way before the app
  /// files it that way on its own.
  ///
  /// It was three, and the reasoning was sound: one filing is a decision
  /// about one payment, and a habit is what justifies acting unasked. What
  /// that missed is that the owner is not guessing. Somebody who files a
  /// pharmacy under Health has told you what the pharmacy is, and making
  /// them say it twice more buys nothing except two more chances to notice
  /// that the counter is not moving.
  ///
  /// And it was not moving, for a reason nothing about the counter made
  /// visible: the key was the raw counterparty, so the same pharmacy
  /// arriving as "A PLUS PHARMACY (MBL AC" from one bank and "A PLUS
  /// PHARMACY* MEEZAN BANK LIMITED" from another counted as two different
  /// payees, and neither ever reached three. Keying on the readable name
  /// fixes that; one is what makes it unnecessary to be fixed.
  ///
  /// The decision is still the owner's. It is just taken afterwards, with
  /// "Just this once" on the confirmation, which is one tap for the rare
  /// case rather than three for the common one.
  static const categoryRuleThreshold = 1;

  CategoryLesson? _lastLesson;

  /// What the last correction taught, once. Cleared on read so a screen
  /// cannot report the same lesson twice.
  CategoryLesson? takeCategoryLesson() {
    final lesson = _lastLesson;
    _lastLesson = null;
    return lesson;
  }

  void categorizeTransactions(Iterable<String> ids, String? categoryId) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return;
    final holes = List.filled(list.length, '?').join(',');
    _db.execute(
      'UPDATE transactions SET category = ?, category_id = ?, '
      'needs_review = 0, locked = 1 WHERE id IN ($holes)',
      [categoryId, categoryId, ...list],
    );
    if (categoryId == null) return;
    // Filing from Review is how most things get categorised, and it used to
    // teach nothing at all -- so the same merchant could be filed by hand ten
    // times over and still arrive uncategorised on the eleventh. Each one
    // counts now, exactly as an edit does.
    for (final id in list) {
      final ruleId = _rememberUserCategoryRule(
        transactionId: id,
        categoryId: categoryId,
        fallbackDescription: '',
      );
      if (ruleId != null) {
        _db.execute('UPDATE transactions SET category_rule_id=? WHERE id=?', [
          ruleId,
          id,
        ]);
      }
    }
  }

  /// Files entries under one category and nothing else: what they are is said,
  /// not that they are right, so one Review is asking about is still asked
  /// about. With [learn] their payees file themselves there from now on.
  ///
  /// Moves, loans and balance corrections are left out, and so is one that
  /// went the other way from what the category is for. [filed] is how many
  /// were changed. [undo] puts back every row, rule and lesson this moved and
  /// that nobody has moved since.
  ({int filed, void Function() undo}) fileTransactions(
    Iterable<String> ids,
    String categoryId, {
    bool learn = false,
  }) {
    if (const {
      'lent',
      'borrowed',
      'holding',
      'transfer',
      'balance-adjustment',
    }.contains(categoryId)) {
      throw ArgumentError.value(categoryId, 'categoryId', 'Not one to choose');
    }
    final asked = ids.toList(growable: false);
    final before = _filing();
    final targets = [
      for (final row in _db.select(
        '''
        SELECT t.id, t.description FROM transactions t, categories c
        WHERE c.id = ? AND c.kind IN ('both', t.kind)
          AND t.kind != 'transfer' AND t.debt_id IS NULL
          AND COALESCE(t.category_id, '') != 'balance-adjustment'
          AND t.id IN (${List.filled(asked.length, '?').join(',')})
        ''',
        [categoryId, ...asked],
      ))
        (id: row['id'] as String, name: row['description'] as String? ?? ''),
    ];
    runAtomic(() {
      for (final (:id, :name) in targets) {
        final rule = learn
            ? _rememberUserCategoryRule(
                transactionId: id,
                categoryId: categoryId,
                fallbackDescription: name,
              )
            : null;
        _db.execute(
          'UPDATE transactions SET category = ?, category_id = ?, '
          'category_rule_id = ?, locked = 1, updated_at = ? WHERE id = ?',
          [categoryId, categoryId, rule, _now, id],
        );
      }
    });
    _lastLesson = null;
    final after = _filing();
    return (
      filed: targets.length,
      undo: () => runAtomic(() => _putFilingBack(before, after)),
    );
  }

  static const _filingTables = {
    'transactions': (
      key: ['id'],
      rest: ['category', 'category_id', 'category_rule_id', 'locked'],
    ),
    'category_rules': (
      key: ['id'],
      rest: [
        'normalized_match',
        'category_id',
        'source',
        'priority',
        'created_at',
        'updated_at',
      ],
    ),
    'category_confirmations': (
      key: ['normalized_match', 'category_id'],
      rest: ['seen', 'updated_at'],
    ),
  };

  /// Everything that says where entries are filed, by table and key.
  Map<String, Map<String, List<Object?>>> _filing() => {
    for (final MapEntry(key: table, value: (:key, :rest))
        in _filingTables.entries)
      table: {
        for (final row in _db.select(
          'SELECT ${[...key, ...rest].join(',')} FROM $table',
        ))
          jsonEncode([for (final it in key) row[it]]): [
            for (final it in [...key, ...rest]) row[it],
          ],
      },
  };

  void _putFilingBack(
    Map<String, Map<String, List<Object?>>> before,
    Map<String, Map<String, List<Object?>>> after,
  ) {
    final now = _filing();
    for (final MapEntry(key: table, value: (:key, :rest))
        in _filingTables.entries) {
      bool same(List<Object?>? a, List<Object?>? b) =>
          jsonEncode(a) == jsonEncode(b);
      final where = key.map((it) => '$it = ?').join(' AND ');
      // A rule that was replaced has to go before the one it replaced returns.
      final changed = [
        for (final id in {...before[table]!.keys, ...after[table]!.keys})
          if (!same(before[table]![id], after[table]![id]) &&
              same(now[table]![id], after[table]![id]))
            (was: before[table]![id], became: after[table]![id]),
      ]..sort((a, b) => (a.was == null ? 0 : 1) - (b.was == null ? 0 : 1));
      for (final (:was, :became) in changed) {
        if (was == null) {
          _db.execute(
            'DELETE FROM $table WHERE $where',
            became!.take(key.length).toList(),
          );
        } else if (became == null) {
          _db.execute(
            'INSERT OR IGNORE INTO $table(${[...key, ...rest].join(',')}) '
            'VALUES (${List.filled(was.length, '?').join(',')})',
            was,
          );
        } else {
          _db.execute(
            'UPDATE $table SET ${rest.map((it) => '$it = ?').join(', ')} '
            'WHERE $where',
            [...was.skip(key.length), ...was.take(key.length)],
          );
        }
      }
    }
    _categoryRulesChanged();
  }

  /// Routes a batch of non-transfer transactions onto one account. Transfers
  /// are skipped: they have two legs, so "which account" is not a single
  /// answer and belongs in the per-transaction editor.
  void routeTransactions(Iterable<String> ids, String accountId) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return;
    final holes = List.filled(list.length, '?').join(',');
    _db.execute(
      'UPDATE transactions SET account_id = ?, needs_review = 0, locked = 1 '
      "WHERE kind != 'transfer' AND id IN ($holes)",
      [accountId, ...list],
    );
    _leadWithTheAccountsFigure(list);
  }

  /// Re-reads a batch as money out (or in) without touching anything else --
  /// the Review rule for alerts whose direction the parser got backwards.
  void redirectTransactions(Iterable<String> ids, {required bool expense}) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return;
    final holes = List.filled(list.length, '?').join(',');
    _db.execute(
      'UPDATE transactions SET kind = ?, needs_review = 0, locked = 1 '
      "WHERE kind != 'transfer' AND id IN ($holes)",
      [expense ? 'expense' : 'income', ...list],
    );
  }

  /// The reasons the parser actually recorded, or nothing.
  ///
  /// Nothing is the honest answer for a row written before the column
  /// existed, and for a manual entry no parser ever saw. An invented reason
  /// reads exactly like a real one.
  static List<String> _storedReasons(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is String) item,
      ];
    } on FormatException {
      return const [];
    }
  }

  List<StoredEvidence> evidenceForTransaction(String transactionId) {
    final rows = _db.select(
      '''
      SELECT r.id,r.observed_at,r.title,r.body,r.payload_json,
             COALESCE(s.display_name,r.source_package,'Manual') AS source_name,
             COALESCE(s.kind,r.kind) AS source_kind,
             c.reference,c.confidence,
             c.parser_id AS parser_id,
             c.parser_version AS parser_version,
             c.reasons_json AS reasons_json
      FROM transaction_evidence link
      JOIN raw_observations r ON r.id = link.observation_id
      LEFT JOIN sources s ON s.id = r.source_id
      LEFT JOIN event_candidates c ON c.observation_id = r.id
      WHERE link.transaction_id = ?
      ORDER BY r.observed_at, r.id
      ''',
      [transactionId],
    );
    return rows
        .map(
          (row) => StoredEvidence(
            id: row['id'] as String,
            observedAt: DateTime.fromMillisecondsSinceEpoch(
              row['observed_at'] as int,
              isUtc: true,
            ),
            sourceName: row['source_name'] as String,
            sourceKind: row['source_kind'] as String,
            rawTitle: row['title'] as String?,
            rawBody: row['body'] as String,
            // Read from the candidate, not invented. This used to be the
            // literal 'pakistan.generic.notification' with a fixed reason
            // code, on every row, for every source -- a field that looked
            // like a diagnostic and was a constant. It cost a whole
            // investigation: an export showing all 191 captures read by one
            // parser id is damning evidence of a stale definition, and the
            // evidence was fabricated by the line that printed it. The
            // columns were there the whole time; the query simply did not
            // ask for them.
            parserId: row['parser_id'] as String? ?? 'manual',
            parserVersion: (row['parser_version'] as int?) ?? 0,
            confidence: (((row['confidence'] as num?)?.toDouble() ?? 1) * 100)
                .round()
                .clamp(0, 100),
            reasonCodes: _storedReasons(row['reasons_json'] as String?),
            payloadJson: row['payload_json'] as String? ?? '{}',
            reference: row['reference'] as String?,
          ),
        )
        .toList(growable: false);
  }

  void updateTransaction({
    required String id,
    required TransactionKind kind,
    required String description,
    required DateTime occurredAt,
    required int amountMinor,
    String? currency,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? categoryId,

    /// Whether this filing should also teach the app where this payee goes.
    ///
    /// False is the owner saying "this payment, not this payee", and it is
    /// not merely a refusal to learn: it also retires a rule already standing,
    /// because the box it comes from reports whether this payee files itself
    /// and unticking a true thing has to make it false.
    ///
    /// Null leaves whatever rule stands alone: what changed was not the
    /// category, so it says nothing about where this payee belongs.
    bool? rememberCategory = true,

    /// Whether [description] is a name the owner typed rather than one the
    /// parser read. It then outranks the evidence as the key a category rule
    /// is remembered against: somebody who renames "CAKES BAKES L" to "Cakes
    /// and Bakes" has said which payee this is, and filing the next alert
    /// from the same shop under the same category is the whole point of
    /// having let them.
    bool payeeAuthored = false,
  }) {
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor');
    if (kind == TransactionKind.transfer &&
        (fromAccountId == null ||
            toAccountId == null ||
            fromAccountId == toAccountId)) {
      throw ArgumentError('Transfers require two different accounts.');
    }
    if (rememberCategory == false) {
      forgetCategoryRule(description);
    }
    final transfer = kind == TransactionKind.transfer;
    final kept = {
      for (final id in transfer ? [fromAccountId, toAccountId] : [accountId])
        _keeps(id),
    };
    final stated = Money(
      minorUnits: amountMinor,
      currency: currency ?? kept.first,
    );
    final other = _otherFigure(_entry(id), stated, kept);
    final learnedRuleId = categoryId == null || rememberCategory != true
        ? null
        : _rememberUserCategoryRule(
            transactionId: id,
            categoryId: categoryId,
            fallbackDescription: description,
            preferDescription: payeeAuthored,
          );
    _db.execute(
      '''
      UPDATE transactions SET
        kind=?,amount_minor=?,currency=?,other_amount_minor=?,
        other_currency=?,occurred_at=?,account_id=?,
        from_account_id=?,to_account_id=?,description=?,category_id=?,
        category=?,category_rule_id=CASE WHEN ? THEN category_rule_id ELSE ? END,
        needs_review=0,locked=1,reconcile_state='confirmed',
        confidence=100,updated_at=?
      WHERE id=?
      ''',
      [
        kind.name,
        stated.minorUnits,
        stated.currency,
        other?.minorUnits,
        other?.currency,
        occurredAt.toUtc().millisecondsSinceEpoch,
        transfer ? null : accountId,
        transfer ? fromAccountId : null,
        transfer ? toAccountId : null,
        description.trim(),
        categoryId,
        categoryId,
        rememberCategory == null ? 1 : 0,
        learnedRuleId,
        _now,
        id,
      ],
    );
    // A loan is as old as the entry that opened it.
    _db.execute(
      'UPDATE debts SET opened_at = ? WHERE opening_transaction_id = ?',
      [occurredAt.toUtc().millisecondsSinceEpoch, id],
    );
    _leadWithTheAccountsFigure([id]);
  }

  CanonicalTransaction? _entry(String id) => _db
      .select('SELECT * FROM transactions WHERE id = ?', [id])
      .map(_transactionFromRow)
      .firstOrNull;

  /// The figure to keep beside [stated], from what the entry already says.
  ///
  /// Saying what a charge cost adds to it: the card was charged twenty dollars
  /// and that stays true. So does the cost, when it is the charge being put
  /// right. But a lone rupee figure restated as dollars was simply misread,
  /// and what it used to say is not worth keeping.
  static Money? _otherFigure(
    CanonicalTransaction? was,
    Money stated,
    Set<String> kept,
  ) {
    if (was == null) return null;
    if (was.other == null && !kept.contains(stated.currency)) return null;
    return [
      was.amount,
      ?was.other,
    ].where((it) => it.currency != stated.currency).lastOrNull;
  }

  /// Puts the figure in the account's own currency first, wherever both are
  /// known: for a move, the account the money left. Everything that adds up
  /// `amount_minor` is then adding up what the account actually moved by.
  void _leadWithTheAccountsFigure(Iterable<String> ids) {
    final list = ids.toList(growable: false);
    _db.execute(
      '''
      UPDATE transactions SET
        amount_minor = other_amount_minor, currency = other_currency,
        other_amount_minor = amount_minor, other_currency = currency
      WHERE id IN (${List.filled(list.length, '?').join(',')})
        AND other_currency = COALESCE((
          SELECT a.currency FROM accounts a
          WHERE a.id = COALESCE(from_account_id, account_id)), ?)
      ''',
      [...list, homeCurrency],
    );
  }

  // ---- what a charge cost ----------------------------------------------

  /// What [id] would do to the balances it touches once [cost] is its figure
  /// in that currency, and what is worth knowing before it is saved.
  ///
  /// Two ways to count the same money twice, and both look perfectly
  /// reasonable afterwards. A balance corrected since the charge may already
  /// hold the cost; and the bank may have sent its own alert for it, which is
  /// already an entry.
  CostPreview previewCost(String id, Money cost, {LedgerSnapshot? on}) {
    final book = on ?? snapshot();
    final was = book.transactions.where((item) => item.id == id).firstOrNull;
    if (was == null) throw StateError('That entry is no longer here.');
    final touched = LedgerSnapshot._touched(was);
    final kept = {for (final it in touched) book.currencies[it] ?? ''};
    if (kept.isEmpty) kept.add(book.homeCurrency);
    if (cost.minorUnits <= 0 || !kept.contains(cost.currency)) {
      throw FormatException('Say what it was in ${kept.join(' or ')}.');
    }
    final now = was.restated(cost, _otherFigure(was, cost, kept));
    final corrections = {
      for (final row in _db.select(
        "SELECT id FROM transactions WHERE category_id = 'balance-adjustment'",
      ))
        row['id'] as String,
    };
    final balances = <BalanceMove>[];
    final matches = <String>[];
    for (final account in touched) {
      final effect = book.effectOn(now, account);
      if (effect == null) continue;
      final before = book.effectOn(was, account) ?? 0;
      if (effect == before) continue;
      final standing = book.accountBalanceMinor(account);
      balances.add((
        accountId: account,
        currency: cost.currency,
        beforeMinor: standing,
        afterMinor: standing + effect - before,
        // The first correction after the charge is the one that took it in.
        correctionId: book.transactions.reversed
            .where(
              (item) =>
                  item.accountId == account &&
                  corrections.contains(item.id) &&
                  item.occurredAt.isAfter(was.occurredAt) &&
                  book.effectOn(item, account) != null,
            )
            .firstOrNull
            ?.id,
      ));
      // The bank's own alert can beat the wallet's by a few minutes, so this
      // looks from the start of that day.
      final at = was.occurredAt.toLocal();
      final from = DateTime(at.year, at.month, at.day);
      final until = at.add(const Duration(days: 35));
      matches.addAll(
        book.transactions
            .where(
              (item) =>
                  item.id != id &&
                  item.kind != TransactionKind.transfer &&
                  item.accountId == account &&
                  item.debtId == null &&
                  item.other == null &&
                  !corrections.contains(item.id) &&
                  book.effectOn(item, account) == effect &&
                  !item.occurredAt.isBefore(from) &&
                  !item.occurredAt.isAfter(until),
            )
            .map((item) => item.id),
      );
    }
    return CostPreview(
      balances: balances,
      matchIds: matches.take(3).toList(growable: false),
    );
  }

  /// Records what a charge cost, or the missing side of a move, and hands back
  /// the way to undo it.
  ///
  /// [alreadyInBalance] is somebody saying the balance they set by hand since
  /// had this in it. The cost then comes out of that correction rather than
  /// off the account, so the balance stays where they put it.
  void Function() priceTransaction(
    String id,
    Money cost, {
    bool alreadyInBalance = false,
  }) {
    final book = snapshot();
    final preview = previewCost(id, cost, on: book);
    if (alreadyInBalance && !preview.hasCorrection) {
      throw StateError('No later balance correction to take this out of.');
    }
    final was = book.transactions.firstWhere((item) => item.id == id);
    final undo = _remember([
      id,
      if (alreadyInBalance)
        for (final move in preview.balances) ?move.correctionId,
    ]);
    runAtomic(() {
      final kept = {
        for (final move in LedgerSnapshot._touched(was)) _keeps(move),
        if (LedgerSnapshot._touched(was).isEmpty) homeCurrency,
      };
      _setFigures(id, cost, _otherFigure(was, cost, kept));
      if (!alreadyInBalance) return;
      for (final move in preview.balances) {
        final correction = move.correctionId;
        if (correction == null) continue;
        final standing = book.effectOn(
          book.transactions.firstWhere((item) => item.id == correction),
          move.accountId,
        )!;
        final left = standing - (move.afterMinor - move.beforeMinor);
        if (left == 0) {
          _db.execute('DELETE FROM transactions WHERE id = ?', [correction]);
        } else {
          _db.execute(
            'UPDATE transactions SET kind = ?, amount_minor = ?, '
            'updated_at = ? WHERE id = ?',
            [left < 0 ? 'expense' : 'income', left.abs(), _now, correction],
          );
        }
      }
    });
    return undo;
  }

  /// Every answer about money is the owner's, so it locks what it answers.
  void _setFigures(String id, Money amount, Money? other) {
    _db.execute(
      'UPDATE transactions SET amount_minor = ?, currency = ?, '
      'other_amount_minor = ?, other_currency = ?, needs_review = 0, '
      "locked = 1, reconcile_state = 'confirmed', confidence = 100, "
      'updated_at = ? WHERE id = ?',
      [
        amount.minorUnits,
        amount.currency,
        other?.minorUnits,
        other?.currency,
        _now,
        id,
      ],
    );
    _leadWithTheAccountsFigure([id]);
  }

  /// Makes one entry of two that report the same movement in two currencies,
  /// and hands back the way to undo it.
  ///
  /// A charge and what the bank took for it become the bank's entry, with the
  /// charge as its other figure. Money out of one account and into another
  /// become a move between them, holding what left and what arrived. Whichever
  /// goes is remembered as deleted, so the next alert cannot bring it back.
  void Function() joinTransactions(String a, String b) {
    final book = snapshot();
    CanonicalTransaction find(String id) =>
        book.transactions.firstWhere((item) => item.id == id);
    final pair = [find(a), find(b)];
    if (a == b || pair.any((item) => item.debtId != null)) {
      throw const FormatException('These two cannot be made into one.');
    }
    Money? own(CanonicalTransaction item) =>
        item.amountIn(book.currencies[item.accountId] ?? book.homeCurrency);
    CanonicalTransaction? of(TransactionKind kind) =>
        pair.where((item) => item.kind == kind).firstOrNull;

    final move = of(TransactionKind.transfer);
    final out = of(TransactionKind.expense), into = of(TransactionKind.income);
    late final CanonicalTransaction keep, drop;
    late final Money amount;
    late final Money? other;
    if (move != null) {
      final leg = pair.firstWhere((item) => item != move);
      final figure = own(leg);
      final fits = switch (leg.kind) {
        TransactionKind.expense => leg.accountId == move.fromAccountId,
        TransactionKind.income => leg.accountId == move.toAccountId,
        TransactionKind.transfer => false,
      };
      if (!fits || figure == null) {
        throw const FormatException('These two cannot be made into one.');
      }
      (keep, drop, amount, other) = (
        move,
        leg,
        figure,
        [
          move.amount,
          ?move.other,
        ].where((it) => it.currency != figure.currency).firstOrNull,
      );
    } else if (out != null && into != null) {
      final left = own(out), arrived = own(into);
      if (left == null ||
          arrived == null ||
          left.currency == arrived.currency ||
          out.accountId == null ||
          into.accountId == null) {
        throw const FormatException('These two cannot be made into one.');
      }
      (keep, drop, amount, other) = (out, into, left, arrived);
    } else {
      // One already answered is still the charge: the figure given for it may
      // have been a guess, and this is the bank saying the real one.
      final charge = pair
          .where((item) => own(item) == null || item.other != null)
          .firstOrNull;
      final bank = pair.where((item) => item != charge).firstOrNull;
      final figure = bank == null ? null : own(bank);
      if (charge == null ||
          bank == null ||
          figure == null ||
          bank.other != null ||
          charge.accountId != bank.accountId) {
        throw const FormatException('These two cannot be made into one.');
      }
      (keep, drop, amount, other) = (
        bank,
        charge,
        figure,
        charge.other ?? charge.amount,
      );
    }

    if (other == null) {
      throw const FormatException('These two cannot be made into one.');
    }

    final undo = _remember([a, b]);
    runAtomic(() {
      if (out != null && into != null) {
        _db.execute(
          "UPDATE transactions SET kind = 'transfer', account_id = NULL, "
          // It was called after whoever the bank thought was paid. Nobody was.
          'description = NULL, '
          'from_account_id = ?, to_account_id = ?, category = NULL, '
          'category_id = NULL, category_rule_id = NULL WHERE id = ?',
          [out.accountId, into.accountId, keep.id],
        );
      }
      _setFigures(keep.id, amount, other);
      deleteTransaction(drop.id);
      // What the bank wrote about the one that went is still about this money.
      _db.execute(
        'UPDATE transaction_evidence SET transaction_id = ? '
        'WHERE transaction_id = ?',
        [keep.id, drop.id],
      );
    });
    return undo;
  }

  /// Remembers entries exactly as they stand and hands back the way to put
  /// them back, the lock with them: an entry nobody had answered goes back to
  /// being one the next alert may still improve.
  void Function() _remember(List<String> ids) {
    final holes = List.filled(ids.length, '?').join(',');
    final rows = [
      for (final row in _db.select(
        'SELECT * FROM transactions WHERE id IN ($holes)',
        ids,
      ))
        Map<String, Object?>.of(row),
    ];
    final links = [
      for (final row in _db.select(
        'SELECT * FROM transaction_evidence WHERE transaction_id IN ($holes)',
        ids,
      ))
        [row['transaction_id'], row['observation_id']],
    ];
    return () => runAtomic(() {
      _exhume(ids);
      for (final row in rows) {
        final columns = row.keys.toList();
        _db.execute(
          'INSERT INTO transactions(${columns.join(',')}) '
          'VALUES (${List.filled(columns.length, '?').join(',')}) '
          'ON CONFLICT(id) DO UPDATE SET '
          '${columns.map((it) => '$it = excluded.$it').join(', ')}',
          row.values.toList(),
        );
      }
      for (final link in links) {
        _db.execute(
          'INSERT INTO transaction_evidence(transaction_id,observation_id) '
          'VALUES (?,?) ON CONFLICT(observation_id) '
          'DO UPDATE SET transaction_id = excluded.transaction_id',
          link,
        );
      }
    });
  }

  /// How many entries on an account have no figure in [currency], which is
  /// how many stand in the way of it keeping that currency instead.
  int entriesWithout(String accountId, String currency, {LedgerSnapshot? on}) =>
      (on ?? snapshot()).transactions
          .where(
            (item) =>
                LedgerSnapshot._touched(item).contains(accountId) &&
                item.amountIn(currency) == null,
          )
          .length;

  /// Says an account was in another currency all along.
  ///
  /// Never a relabelling: fifty thousand rupees must not become fifty thousand
  /// dollars. It is allowed when every entry already has a figure in the new
  /// currency -- a wallet added as rupees whose alerts all came in dollars --
  /// and the balance is asked for again, because the old one was in neither.
  void changeAccountCurrency({
    required String id,
    required String currency,
    required int balanceMinor,
  }) {
    final waiting = entriesWithout(id, currency);
    if (waiting > 0) {
      throw FormatException(refusalToKeep(currency, waiting));
    }
    runAtomic(() {
      _db.execute(
        'UPDATE accounts SET currency = ?, updated_at = ? WHERE id = ?',
        [currency, _now, id],
      );
      final book = snapshot();
      _leadWithTheAccountsFigure([
        for (final item in book.transactions)
          if (LedgerSnapshot._touched(item).contains(id)) item.id,
      ]);
      _db.execute(
        'UPDATE accounts SET opening_balance_minor = opening_balance_minor + ? '
        'WHERE id = ?',
        [balanceMinor - book.accountBalanceMinor(id), id],
      );
    });
  }

  String? _rememberUserCategoryRule({
    required String transactionId,
    required String categoryId,
    required String fallbackDescription,
    bool preferDescription = false,
  }) {
    final transaction = _db.select(
      'SELECT origin FROM transactions WHERE id = ? LIMIT 1',
      [transactionId],
    );
    String? merchant;
    if (preferDescription ||
        (transaction.isNotEmpty &&
            transaction.first['origin'] == TransactionOrigin.manual.name)) {
      merchant = fallbackDescription;
    } else {
      final candidates = _db.select(
        '''
            SELECT c.counterparty FROM transaction_evidence link
            JOIN event_candidates c ON c.observation_id=link.observation_id
            WHERE link.transaction_id=? AND c.counterparty IS NOT NULL
              AND TRIM(c.counterparty) != '' LIMIT 1
            ''',
        [transactionId],
      );
      merchant = candidates.isEmpty
          ? null
          : candidates.first['counterparty'] as String?;
    }
    // The same shop reaches the ledger spelled differently by every bank
    // that reports it. The readable name is the one with the bank tags, the
    // masked digits and the fixed-width padding already taken off, so it is
    // the only spelling two alerts from two banks can agree on.
    merchant = NotificationParser.readableName(merchant) ?? merchant;
    final normalized = CategoryClassifier.normalize(merchant ?? '');
    if (normalized.length < 2 || normalized.length > 80) {
      // Nothing to key a rule on. Said out loud rather than dropped: a
      // correction that can teach nothing looks exactly like one that can,
      // and that is the whole reason the original fault ran for months.
      _lastLesson = CategoryLesson(
        merchant: null,
        categoryName: categoryName(categoryId),
        seen: 0,
        needed: categoryRuleThreshold,
      );
      return null;
    }
    final id = 'user-category:${sha256.convert(utf8.encode(normalized))}';

    // Disagreeing with a standing rule retires it at once. Being wrong is the
    // thing to stop doing immediately; earning the replacement can wait until
    // it has been shown as often as the first one was.
    final standing = _db.select(
      'SELECT category_id FROM category_rules WHERE normalized_match = ? '
      'LIMIT 1',
      [normalized],
    );
    if (standing.isNotEmpty && standing.first['category_id'] != categoryId) {
      _db.execute('DELETE FROM category_rules WHERE normalized_match = ?', [
        normalized,
      ]);
      _categoryRulesChanged();
      _db.execute(
        'DELETE FROM category_confirmations WHERE normalized_match = ?',
        [normalized],
      );
    }

    _db.execute(
      '''
      INSERT INTO category_confirmations(
        normalized_match,category_id,seen,updated_at
      ) VALUES (?,?,1,?)
      ON CONFLICT(normalized_match,category_id) DO UPDATE SET
        seen=category_confirmations.seen+1, updated_at=excluded.updated_at
      ''',
      [normalized, categoryId, _now],
    );
    final counted = _db.select(
      'SELECT seen FROM category_confirmations '
      'WHERE normalized_match = ? AND category_id = ? LIMIT 1',
      [normalized, categoryId],
    );
    final seen = counted.isEmpty ? 0 : counted.first['seen'] as int;
    _lastLesson = CategoryLesson(
      merchant: merchant?.trim(),
      categoryName: categoryName(categoryId),
      seen: seen,
      needed: categoryRuleThreshold,
    );
    // One filing is a decision about one payment; a habit is what justifies
    // acting on the next one unasked. Below the threshold the answer is still
    // recorded -- it just does not yet speak for transactions the user has
    // not seen.
    if (seen < categoryRuleThreshold) return null;

    _db.execute(
      '''
      INSERT INTO category_rules(
        id,normalized_match,category_id,source,priority,created_at,updated_at
      ) VALUES (?,? ,?,'user',1000,?,?)
      ON CONFLICT(normalized_match) DO UPDATE SET
        category_id=excluded.category_id,source='user',priority=1000,
        updated_at=excluded.updated_at
      ''',
      [id, normalized, categoryId, _now, _now],
    );
    _categoryRulesChanged();
    // Reconcile now leaves unchanged entries alone, so a new rule has to go
    // looking for what it should have filed rather than waiting for the next
    // write to rebuild everything.
    _recategorizeAutomaticTransactions();
    return id;
  }

  @visibleForTesting
  void resetCategoryRuleRekeyForTests() => _db.execute(
    "DELETE FROM app_settings WHERE key = 'rekey_user_category_rules_v1'",
  );

  /// Writes a rule under an exact key, which production no longer does.
  ///
  /// Only the migration above cares: it exists to fix rules written before
  /// payee names were trimmed, and there is no other way left to make one of
  /// those.
  @visibleForTesting
  void seedUserCategoryRuleForTests({
    required String rawMatch,
    required String categoryId,
  }) {
    final normalized = CategoryClassifier.normalize(rawMatch);
    _db.execute(
      "INSERT OR REPLACE INTO category_rules("
      "id,normalized_match,category_id,source,priority,created_at,updated_at"
      ") VALUES (?,?,?,'user',1000,?,?)",
      ['seeded:$normalized', normalized, categoryId, _now, _now],
    );
    _categoryRulesChanged();
  }

  /// Turns corrections the owner already made into the rules they were
  /// always going to become.
  ///
  /// Filing a payee used to take three goes before a rule was written, and
  /// the count lived in `category_confirmations`. A payee filed once or
  /// twice sat there, below the line, doing nothing. The threshold is one
  /// now -- but a rule is only ever written inside the teaching call, so
  /// everything taught before the change stayed stuck at the old bar.
  ///
  /// On one real ledger that was eleven payees and about thirty entries: a
  /// bakery filed under Food in October whose next ten alerts all landed in
  /// "Other", with the owner having already answered the question once.
  ///
  /// Only where the owner has been consistent. A payee they have filed two
  /// different ways is a payee they are still deciding about, and the app
  /// has no business picking the winner.
  void _promoteTaughtCategories() {
    const key = 'promote_taught_categories_v1';
    if (_db.select('SELECT 1 FROM app_settings WHERE key = ?', [
      key,
    ]).isNotEmpty) {
      return;
    }
    var promoted = 0;
    for (final row in _db.select(
      'SELECT normalized_match, category_id, seen FROM category_confirmations '
      'WHERE normalized_match IN ('
      '  SELECT normalized_match FROM category_confirmations '
      '  GROUP BY normalized_match HAVING COUNT(DISTINCT category_id) = 1'
      ')',
    )) {
      final match = row['normalized_match'] as String;
      final categoryId = row['category_id'] as String;
      if ((row['seen'] as int) < categoryRuleThreshold) continue;
      final taken = _db.select(
        'SELECT 1 FROM category_rules WHERE normalized_match = ? LIMIT 1',
        [match],
      ).isNotEmpty;
      if (taken) continue;
      _db.execute(
        'INSERT INTO category_rules('
        'id,normalized_match,category_id,source,priority,created_at,updated_at'
        ") VALUES (?,?,?,'user',1000,?,?)",
        ['user-category:$match', match, categoryId, _now, _now],
      );
      promoted++;
    }
    if (promoted > 0) {
      _categoryRulesChanged();
      _recategorizeAutomaticTransactions();
    }
    _db.execute('INSERT OR REPLACE INTO app_settings(key,value) VALUES (?,?)', [
      key,
      '$promoted',
    ]);
  }

  /// Re-keys the rules the owner taught, onto the names they can match.
  ///
  /// A rule is looked up by the normalised payee, and the payee used to be
  /// whatever the alert said: "A PLUS PHARMACY (MBL AC", "KASHIF ALI* ASKARI
  /// COMMMERCIAL BANK LIMITED". Those keys were already fragile — the same
  /// shop reported by two banks made two of them, which is why filing the
  /// same pharmacy five times never taught the app anything.
  ///
  /// Trimming payee names fixed the spelling and, in doing so, orphaned
  /// every rule keyed on the old one: the key says "a plus pharmacy mbl ac"
  /// and nothing arriving will ever say that again. Months of corrections
  /// would have gone quiet without a word, which is the same failure this
  /// whole area has had twice before.
  ///
  /// Only rules the owner taught. A built-in phrase list is shipped already
  /// normalised and is not a payee.
  void _rekeyUserCategoryRules() {
    const key = 'rekey_user_category_rules_v1';
    if (_db.select('SELECT 1 FROM app_settings WHERE key = ?', [
      key,
    ]).isNotEmpty) {
      return;
    }
    // The rule stores the *normalised* key, so the original spelling is
    // already gone and the trim cannot be re-derived from it. What can be
    // derived is the other way round: a payee that exists in the ledger
    // today, whose key the old one begins with, is what the old key was a
    // longer spelling of. "a plus pharmacy mbl ac" starts with "a plus
    // pharmacy", and that is the shop.
    final names = <String>{};
    for (final row in _db.select(
      "SELECT DISTINCT description FROM transactions "
      "WHERE description IS NOT NULL AND TRIM(description) != ''",
    )) {
      final readable = NotificationParser.readableName(
        row['description'] as String,
      );
      if (readable == null) continue;
      final key = CategoryClassifier.normalize(readable);
      if (key.length >= 3) names.add(key);
    }

    var moved = 0;
    for (final row in _db.select(
      "SELECT id, normalized_match, category_id FROM category_rules "
      "WHERE source = 'user'",
    )) {
      final stored = row['normalized_match'] as String;
      // The longest candidate the old key begins with: the most specific
      // name that still accounts for it.
      String? wanted;
      for (final candidate in names) {
        if (candidate.length >= stored.length) continue;
        if (!stored.startsWith('$candidate ')) continue;
        if (wanted == null || candidate.length > wanted.length) {
          wanted = candidate;
        }
      }
      if (wanted == null) continue;
      final taken = _db.select(
        'SELECT 1 FROM category_rules WHERE normalized_match = ? LIMIT 1',
        [wanted],
      ).isNotEmpty;
      if (taken) {
        _db.execute('DELETE FROM category_rules WHERE id = ?', [row['id']]);
        continue;
      }
      _db.execute(
        'UPDATE category_rules SET normalized_match = ? WHERE id = ?',
        [wanted, row['id']],
      );
      _db.execute(
        'UPDATE category_confirmations SET normalized_match = ? '
        'WHERE normalized_match = ?',
        [wanted, stored],
      );
      moved++;
    }
    if (moved > 0) _categoryRulesChanged();
    _db.execute('INSERT OR REPLACE INTO app_settings(key,value) VALUES (?,?)', [
      key,
      '$moved',
    ]);
  }

  /// Whether this payee already files itself.
  ///
  /// Asked so the checkbox on the entry screen can show the *state* of the
  /// rule rather than offer a one-way action. A box that reports what is
  /// true can be read; a box that only ever means "do something" has to be
  /// remembered.
  bool filesItself(String merchant) {
    final normalized = CategoryClassifier.normalize(
      NotificationParser.readableName(merchant) ?? merchant,
    );
    if (normalized.isEmpty) return false;
    return _db.select(
      "SELECT 1 FROM category_rules WHERE normalized_match = ? "
      "AND source = 'user' LIMIT 1",
      [normalized],
    ).isNotEmpty;
  }

  /// Takes back a standing rule, leaving the filing that created it alone.
  ///
  /// The pair to filing on the first correction: the app acts, and says what
  /// it did with a way to undo it. Undoing means "this payment, not this
  /// payee", so the transaction keeps the category and only the rule goes.
  void forgetCategoryRule(String merchant) {
    final normalized = CategoryClassifier.normalize(
      NotificationParser.readableName(merchant) ?? merchant,
    );
    if (normalized.isEmpty) return;
    _db.execute('DELETE FROM category_rules WHERE normalized_match = ?', [
      normalized,
    ]);
    _db.execute(
      'DELETE FROM category_confirmations WHERE normalized_match = ?',
      [normalized],
    );
    _categoryRulesChanged();
  }

  /// Dismisses unreadable captures. Scoped to one app when [packageName] is
  /// given, so clearing noise from one source never silently discards
  /// evidence from another.
  /// The parse status of every alert a bulk dismissal is about to hide.
  ///
  /// Dismissing is a soft flag, so the alerts survive it -- but nothing in the
  /// app shows an ignored alert, so without a record of which rows changed and
  /// what they were before, "drop them" is unreachable afterwards. Captured
  /// before the change so the exact prior state can be put back, including the
  /// difference between an alert that needed review and one that failed to
  /// parse.
  Map<String, String> unresolvedAlertStatuses({String? packageName}) {
    final rows = _db.select(
      "SELECT id, parse_status FROM raw_observations "
      "WHERE parse_status IN ('review','error') "
      "AND (? IS NULL OR source_package = ?)",
      [packageName, packageName],
    );
    return {
      for (final row in rows)
        row['id'] as String: row['parse_status'] as String,
    };
  }

  /// Puts dismissed alerts back exactly as they were.
  void restoreAlertStatuses(Map<String, String> statuses) {
    for (final entry in statuses.entries) {
      _db.execute(
        "UPDATE raw_observations SET parse_status = ? "
        "WHERE id = ? AND parse_status = 'ignored'",
        [entry.value, entry.key],
      );
    }
  }

  void dismissUnparsed({String? packageName}) {
    if (packageName == null) {
      _db.execute(
        "UPDATE raw_observations SET parse_status = 'ignored' WHERE parse_status IN ('review', 'error')",
      );
      return;
    }
    _db.execute(
      "UPDATE raw_observations SET parse_status = 'ignored' WHERE parse_status IN ('review', 'error') AND source_package = ?",
      [packageName],
    );
  }

  String? ingestCsvCandidate({
    required String batchId,
    required int rowNumber,
    required String accountId,
    required EntryDirection direction,
    required Money amount,
    required DateTime occurredAt,
    required String description,
    String? reference,
    int? balanceMinor,
    String? dedupeFingerprint,
    String? sourceId,
  }) {
    final externalId = '$batchId:$rowNumber';
    final existing = _db.select(
      "SELECT id FROM raw_observations WHERE kind = 'csvImport' AND external_id = ?",
      [externalId],
    );
    if (existing.isNotEmpty) return null;
    final raw = RawObservation(
      id: _ids.v4(),
      kind: ObservationKind.csvImport,
      observedAt: occurredAt,
      body: description,
      accountId: accountId,
      externalId: externalId,
      importBatchId: batchId,
      importRowNumber: rowNumber,
      sourceId: sourceId,
      metadata: dedupeFingerprint == null
          ? const {}
          : {'dedupeFingerprint': dedupeFingerprint},
    );
    _db.execute(
      'INSERT INTO raw_observations(id,kind,external_id,account_id,observed_at,body,parse_status,payload_json,content_hash,source_id,import_batch_id,import_row_number) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        raw.id,
        raw.kind.name,
        raw.externalId,
        accountId,
        occurredAt.toUtc().millisecondsSinceEpoch,
        description,
        'parsed',
        jsonEncode({
          'batchId': batchId,
          'rowNumber': rowNumber,
          'description': description,
          'reference': reference,
          'balanceMinor': balanceMinor,
          'dedupeFingerprint': dedupeFingerprint,
        }),
        sha256.convert(utf8.encode('$externalId|$description')).toString(),
        sourceId,
        null,
        rowNumber,
      ],
    );
    _insertCandidate(
      EventCandidate(
        id: 'candidate:${raw.id}',
        observation: raw,
        accountId: accountId,
        amount: amount,
        direction: direction,
        occurredAt: occurredAt,
        description: description,
        reference: reference,
        type: direction == EntryDirection.debit
            ? CandidateType.purchase
            : CandidateType.income,
        parserId: 'csv.user-mapping',
        parserVersion: 1,
        reasons: const ['Mapped and approved during CSV import preview.'],
      ),
    );
    return raw.id;
  }

  void finishBatch({bool insideTransaction = false}) =>
      _reconcile(manageTransaction: !insideTransaction);

  void _reconcile({bool manageTransaction = true}) => timed(
    'reconcile',
    () => _reconcileInner(manageTransaction: manageTransaction),
  );

  void _reconcileInner({bool manageTransaction = true}) {
    final candidates = _db
        .select('''
      SELECT c.*, r.kind AS raw_kind, r.external_id, r.source_package,
             r.source_id,r.observed_at, r.title, r.body,r.payload_json
      FROM event_candidates c JOIN raw_observations r ON r.id = c.observation_id
    ''')
        .map((row) {
          final payload = jsonDecode(row['payload_json'] as String) as Map;
          final raw = RawObservation(
            id: row['observation_id'] as String,
            kind: ObservationKind.values.byName(row['raw_kind'] as String),
            observedAt: DateTime.fromMillisecondsSinceEpoch(
              row['observed_at'] as int,
              isUtc: true,
            ),
            title: row['title'] as String?,
            body: row['body'] as String,
            sourcePackage: row['source_package'] as String?,
            accountId: row['account_id'] as String,
            externalId: row['external_id'] as String,
            sourceId: row['source_id'] as String?,
            metadata: {
              if (payload['dedupeFingerprint'] is String)
                'dedupeFingerprint': payload['dedupeFingerprint'] as String,
            },
          );
          return EventCandidate(
            id: row['id'] as String,
            observation: raw,
            accountId: row['account_id'] as String,
            amount: Money(
              minorUnits: row['amount_minor'] as int,
              currency: row['currency'] as String,
            ),
            direction: EntryDirection.values.byName(row['direction'] as String),
            occurredAt: DateTime.fromMillisecondsSinceEpoch(
              row['occurred_at'] as int,
              isUtc: true,
            ),
            counterparty: row['counterparty'] as String?,
            reference: row['reference'] as String?,
            description: row['description'] as String?,
            confidence: (row['confidence'] as num).toDouble(),
            type: CandidateType.values.byName(row['candidate_type'] as String),
            parserId: row['parser_id'] as String,
            parserVersion: row['parser_version'] as int,
            reasons: (jsonDecode(row['reasons_json'] as String) as List)
                .cast<String>(),
          );
        })
        .toList();
    final byObservation = {
      for (final candidate in candidates) candidate.observation.id: candidate,
    };
    final lockedEvidence = _evidenceByTransaction();
    final existingLocked = _db
        .select(
          "SELECT * FROM transactions WHERE locked = 1 OR origin = 'manual'",
        )
        .map((row) => _transactionFromRow(row, evidence: lockedEvidence))
        .toList();
    // A cash account is made the moment the first withdrawal is seen, and
    // never before: somebody who only ever pays by card should not find an
    // account they did not ask for sitting in their list.
    //
    // Drawn from a riyal account, notes are riyals. Drawn abroad on a rupee
    // card they still cost rupees, so they too follow the account.
    final keeps = {
      for (final row in _db.select('SELECT id, currency FROM accounts'))
        row['id'] as String: row['currency'] as String,
    };
    final drawn = {
      for (final item in candidates)
        if (item.type == CandidateType.cashWithdrawal) ?keeps[item.accountId],
    };
    final cash = {
      for (final currency in keeps.values.toSet())
        currency: drawn.contains(currency)
            ? _ensureCashAccount(currency).id
            : _existingCashAccount(currency)?.id,
    };
    final result = Reconciler(
      ownIdentity: _ownIdentity(),
      cashFor: {
        for (final MapEntry(key: id, value: currency) in keeps.entries)
          id: ?cash[currency],
      },
      cashRoutingFrom: _cashRoutingFrom(),
    ).reconcile(candidates, existing: existingLocked);
    // Everything the user has already thrown away. Reconcile is free to
    // re-derive these from evidence that is still on file; it is not free to
    // put them back.
    final tombstones = _db.select(
      'SELECT id, fingerprint FROM deleted_transactions',
    );
    final tombstonedIds = {for (final row in tombstones) row['id'] as String};
    final lockedIds = {
      for (final row in _db.select(
        'SELECT id FROM transactions WHERE locked = 1',
      ))
        row['id'] as String,
    };
    final tombstonedMoney = {
      for (final row in tombstones)
        if (row['fingerprint'] != null) row['fingerprint'] as String,
    };
    // What is already on file, so the pass can write only what moved.
    //
    // Reconcile re-derives every automatic entry from the evidence, and used
    // to delete and re-insert all of them on every write -- so one filed
    // review classified, inserted and re-linked hundreds of rows that had
    // not changed, and the screen waited for all of it. At 500 entries that
    // was most of half a second.
    final standing = {
      for (final row in _db.select(
        "SELECT * FROM transactions WHERE origin = 'automatic' AND locked = 0",
      ))
        row['id'] as String: _transactionFromRow(row, evidence: lockedEvidence),
    };
    if (manageTransaction) _db.execute('BEGIN IMMEDIATE');
    try {
      final rebuilt = <String>{};
      for (final item in result.transactions.where(
        (item) => item.origin == TransactionOrigin.automatic,
      )) {
        if (tombstonedIds.contains(item.id)) continue;
        if (tombstonedMoney.contains(
          _deletionFingerprint({
            'kind': item.kind.name,
            'account_id': item.accountId,
            'from_account_id': item.fromAccountId,
            'to_account_id': item.toAccountId,
            'amount_minor': item.amount.minorUnits,
            'occurred_at': item.occurredAt.toUtc().millisecondsSinceEpoch,
          }),
        )) {
          continue;
        }
        rebuilt.add(item.id);
        final before = standing[item.id];
        if (before != null && _sameEntry(before, item)) continue;
        if (lockedIds.contains(item.id)) {
          // The owner's answer is not to be rewritten -- but the evidence
          // behind it is not the answer. A leg that arrives after somebody
          // has already said what a transfer was is still the bank's own
          // account of it, and dropping it leaves the entry unverifiable
          // against a statement for no reason.
          _linkEvidence(item);
          continue;
        }
        _insertTransaction(item, evidence: byObservation);
      }
      final gone = standing.keys.where((id) => !rebuilt.contains(id)).toList();
      if (gone.isNotEmpty) {
        _db.execute(
          'DELETE FROM transactions WHERE id IN '
          '(${List.filled(gone.length, '?').join(',')})',
          gone,
        );
      }
      for (final decision in result.decisions) {
        _db.execute(
          '''
          INSERT OR REPLACE INTO reconciliation_decisions(
            id,decision_type,evidence_ids_json,reason,created_at
          ) VALUES (?,?,?,?,?)
          ''',
          [
            decision.id,
            decision.type.name,
            jsonEncode(decision.candidateIds.toList()..sort()),
            jsonEncode({
              'score': decision.score,
              'reasons': decision.reasons,
              'reversible': decision.reversible,
            }),
            _now,
          ],
        );
      }
      if (manageTransaction) _db.execute('COMMIT');
    } catch (_) {
      if (manageTransaction) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Whether a rebuilt entry says the same thing as the one on file.
  ///
  /// Covers every column reconcile writes except the ones derived from the
  /// evidence and the standing rules -- the category, which is why learning
  /// a rule re-files what it should apply to rather than waiting for the
  /// next write to happen to rebuild everything.
  static bool _sameEntry(
    CanonicalTransaction before,
    CanonicalTransaction now,
  ) =>
      before.kind == now.kind &&
      before.amount.minorUnits == now.amount.minorUnits &&
      before.amount.currency == now.amount.currency &&
      before.occurredAt.isAtSameMomentAs(now.occurredAt) &&
      before.accountId == now.accountId &&
      before.fromAccountId == now.fromAccountId &&
      before.toAccountId == now.toAccountId &&
      before.description == now.description &&
      before.needsReview == now.needsReview &&
      before.locked == now.locked &&
      before.effectiveReconciliationState == now.effectiveReconciliationState &&
      _sameSet(before.evidenceIds, now.evidenceIds) &&
      _sameSet(before.decisionIds, now.decisionIds);

  static bool _sameSet(Iterable<String> a, Iterable<String> b) {
    final left = a.toSet();
    final right = b.toSet();
    return left.length == right.length && left.containsAll(right);
  }

  void _insertTransaction(
    CanonicalTransaction item, {
    Map<String, EventCandidate>? evidence,
  }) {
    final classification = _automaticCategory(item, evidence: evidence);
    _db.execute(
      'INSERT OR REPLACE INTO transactions(id,kind,amount_minor,currency,occurred_at,account_id,from_account_id,to_account_id,description,needs_review,locked,origin,category_id,category,category_rule_id,reconcile_state,confidence,match_reasons_json,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        item.id,
        item.kind.name,
        item.amount.minorUnits,
        item.amount.currency,
        item.occurredAt.toUtc().millisecondsSinceEpoch,
        item.accountId,
        item.fromAccountId,
        item.toAccountId,
        item.description,
        item.needsReview ? 1 : 0,
        item.locked ? 1 : 0,
        item.origin.name,
        classification.categoryId,
        classification.categoryId,
        classification.ruleId,
        item.effectiveReconciliationState.name,
        item.effectiveReconciliationState == ReconciliationState.confirmed
            ? 100
            : item.effectiveReconciliationState == ReconciliationState.probable
            ? 75
            : 50,
        jsonEncode(item.decisionIds.toList()),
        _now,
      ],
    );
    _linkEvidence(item);
  }

  void _linkEvidence(CanonicalTransaction item) {
    for (final evidenceId in item.evidenceIds) {
      _db.execute(
        'INSERT OR IGNORE INTO transaction_evidence(transaction_id, observation_id) VALUES (?,?)',
        [item.id, evidenceId],
      );
    }
  }

  /// [evidence] is the alerts behind [item], already in hand. Reconcile has
  /// just read every one of them, so looking them up again -- once per
  /// transaction, on the isolate the screen is waiting on -- was the other
  /// half of what a write cost.
  CategoryClassification _automaticCategory(
    CanonicalTransaction item, {
    Map<String, EventCandidate>? evidence,
  }) {
    final ids = item.evidenceIds.toList(growable: false);
    final text = <String>[item.description ?? ''];
    final types = <CandidateType>[];
    final known = evidence == null
        ? null
        : [for (final id in ids) evidence[id]];
    if (known != null && !known.contains(null)) {
      for (final candidate in known.cast<EventCandidate>()) {
        text.addAll([
          candidate.observation.title ?? '',
          candidate.observation.body,
          candidate.counterparty ?? '',
          candidate.description ?? '',
        ]);
        types.add(candidate.type);
      }
    } else if (ids.isNotEmpty) {
      final placeholders = List.filled(ids.length, '?').join(',');
      for (final row in _db.select('''
        SELECT r.title,r.body,c.counterparty,c.description,c.candidate_type
        FROM raw_observations r
        LEFT JOIN event_candidates c ON c.observation_id=r.id
        WHERE r.id IN ($placeholders)
        ''', ids)) {
        text.addAll([
          row['title'] as String? ?? '',
          row['body'] as String? ?? '',
          row['counterparty'] as String? ?? '',
          row['description'] as String? ?? '',
        ]);
        final type = row['candidate_type'] as String?;
        if (type != null) types.add(CandidateType.values.byName(type));
      }
    }
    return classifyDescription(
      text: text.join(' '),
      kind: item.kind,
      candidateTypes: types,
    );
  }

  Account _accountFromRow(Row row) => Account(
    id: row['id'] as String,
    name: row['name'] as String,
    type: AccountType.values.byName(row['type'] as String),
    currency: row['currency'] as String,
    notificationPackages: row['source_package'] == null
        ? const {}
        : {row['source_package'] as String},
    archived: row['archived'] == 1,
  );

  /// Evidence links for every transaction, in one query.
  ///
  /// Hydrating them per transaction meant a query per row, so reading the
  /// ledger cost hundreds of round trips on every refresh — and a refresh
  /// follows every capture.
  Map<String, Set<String>> _evidenceByTransaction() {
    final map = <String, Set<String>>{};
    for (final row in _db.select(
      'SELECT transaction_id, observation_id FROM transaction_evidence',
    )) {
      map
          .putIfAbsent(row['transaction_id'] as String, () => <String>{})
          .add(row['observation_id'] as String);
    }
    return map;
  }

  CanonicalTransaction _transactionFromRow(
    Row row, {
    Map<String, Set<String>>? evidence,
  }) => CanonicalTransaction(
    id: row['id'] as String,
    kind: TransactionKind.values.byName(row['kind'] as String),
    amount: Money(
      minorUnits: row['amount_minor'] as int,
      currency: row['currency'] as String,
    ),
    occurredAt: DateTime.fromMillisecondsSinceEpoch(
      row['occurred_at'] as int,
      isUtc: true,
    ),
    accountId: row['account_id'] as String?,
    fromAccountId: row['from_account_id'] as String?,
    toAccountId: row['to_account_id'] as String?,
    description: row['description'] as String?,
    note: row['note'] as String?,
    needsReview: row['needs_review'] == 1,
    locked: row['locked'] == 1,
    origin: TransactionOrigin.values.byName(row['origin'] as String),
    debtId: row['debt_id'] as String?,
    other: row['other_amount_minor'] == null || row['other_currency'] == null
        ? null
        : Money(
            minorUnits: row['other_amount_minor'] as int,
            currency: row['other_currency'] as String,
          ),
    reconciliationState: ReconciliationState.values.byName(
      row['reconcile_state'] as String? ??
          (row['needs_review'] == 1 ? 'needsReview' : 'confirmed'),
    ),
    evidenceIds:
        evidence?[row['id'] as String] ??
        (evidence != null
            ? const <String>{}
            : _db
                  .select(
                    'SELECT observation_id FROM transaction_evidence WHERE transaction_id = ?',
                    [row['id']],
                  )
                  .map((item) => item['observation_id'] as String)
                  .toSet()),
  );

  RawObservation _rawFromRow(Row row, {String? accountOverride}) =>
      RawObservation(
        id: row['id'] as String,
        kind: ObservationKind.values.byName(row['kind'] as String),
        observedAt: DateTime.fromMillisecondsSinceEpoch(
          row['observed_at'] as int,
          isUtc: true,
        ),
        body: row['body'] as String,
        sourcePackage: row['source_package'] as String?,
        title: row['title'] as String?,
        accountId: accountOverride ?? row['account_id'] as String?,
        externalId: row['external_id'] as String,
        sourceId: row['source_id'] as String?,
        importBatchId: row['import_batch_id'] as String?,
        importRowNumber: row['import_row_number'] as int?,
      );

  Future<void> wipe() async {
    _db.close();
    for (final suffix in ['', '-wal', '-shm']) {
      final file = File('$_path$suffix');
      if (await file.exists()) await file.delete();
    }
    await _secureStorage.delete(key: _keyName);
  }

  void close() => _db.close();

  static void _clearWorkshop(String path) {
    final folder = backupWorkshop(path);
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  }

  Future<String> _storedKey() => _loadOrCreateKey(hasExistingLedger: true);

  /// Runs [work] with a folder of its own, and leaves nothing in it whatever
  /// happened.
  Future<T> _inWorkshop<T>(Future<T> Function(String folder) work) async {
    _clearWorkshop(_path);
    final folder = backupWorkshop(_path)..createSync(recursive: true);
    try {
      return await work(folder.path);
    } finally {
      _clearWorkshop(_path);
    }
  }

  /// Makes a locked copy of everything, checks it by opening it, and hands it
  /// to [deliver], which says whether it was kept. The copy is gone afterwards.
  ///
  /// Null when it was not kept.
  Future<BackupContents?> backUp(
    String password,
    Future<bool> Function(String file) deliver,
  ) => _inWorkshop((folder) async {
    final ledger = _path, key = await _storedKey();
    final out = p.join(folder, 'spendwise.backup');
    final now = DateTime.now();
    final made = await _aside(
      (ledger, key, password, out, now),
      (it) => writeBackup(
        ledger: it.$1,
        ledgerKey: it.$2,
        password: it.$3,
        out: it.$4,
        now: it.$5,
      ),
    );
    if (!await deliver(out)) return null;
    setViewPreference(backupSavedAt, now.toUtc().toIso8601String());
    return made;
  });

  /// What is in the backup at [file], leaving this ledger alone.
  Future<BackupContents> lookInto(String file, String password) =>
      _inWorkshop((folder) async {
        final copy = await _bring(file, folder);
        return _aside((
          copy,
          password,
        ), (it) => readBackup(file: it.$1, password: it.$2));
      });

  /// Throws unless [file] is a whole backup this version can read.
  static Future<void> checkBackupFile(String file) => _aside(file, checkBackup);

  /// [work] on another isolate, handed [given] and nothing else: a closure
  /// made in the middle of a method would try to take the open ledger along.
  static Future<T> _aside<G, T>(G given, T Function(G given) work) =>
      Isolate.run(() => work(given));

  static Future<String> _bring(String file, String folder) async =>
      (await File(file).copy(p.join(folder, 'brought.backup'))).path;

  /// No entries and no loans. An entry deleted a moment ago counts as one,
  /// because its undo may still be on screen.
  bool get isEmpty => _db
      .select(
        'SELECT 1 FROM transactions UNION ALL SELECT 1 FROM debts LIMIT 1',
      )
      .isEmpty;

  /// Puts the backup at [file] in the place of this empty ledger.
  ///
  /// The new ledger is finished, migrated and checked beside the old one, and
  /// takes its place by a single rename. Dying at any point leaves one or the
  /// other, whole.
  Future<void> restore(String file, String password) =>
      _inWorkshop((folder) async {
        if (!isEmpty) throw const BackupException(BackupProblem.notEmpty);
        final key = await _storedKey();
        final copy = await _bring(file, folder);
        final staged = p.join(folder, 'staged.db');
        await _aside((copy, password, staged, key, lockSettings(_db)), _stage);
        // Nothing may have come in while that ran.
        if (!isEmpty) throw const BackupException(BackupProblem.notEmpty);
        // Alerts already read on this phone are not in the backup.
        final waiting = [
          for (final row in _db.select(
            'SELECT payload_json FROM raw_notification_snapshots '
            'ORDER BY posted_at',
          ))
            jsonDecode(row['payload_json'] as String) as Map<String, Object?>,
        ];
        _closeInOneFile();
        try {
          File(staged).renameSync(_path);
        } finally {
          // The new one, or if it could not be moved the old one again.
          _db = _openWith(_path, key)._db;
          _categoryRulesChanged();
          _parserRegistry = null;
          _refusedParserRules.clear();
        }
        ingestNotifications(waiting);
      });

  static void _stage(
    (String, String, String, String, Map<String, String>) given,
  ) {
    final (file, password, staged, key, lock) = given;
    stageBackup(
      file: file,
      password: password,
      staged: staged,
      ledgerKey: key,
      lock: lock,
    );
    try {
      _openWith(staged, key)
        ..snapshot()
        ..debts()
        .._closeInOneFile();
    } catch (_) {
      throw const BackupException(BackupProblem.damaged);
    }
  }

  /// Closes with nothing left in a journal. One lying beside a file that has
  /// been replaced would be played into the wrong ledger.
  void _closeInOneFile() {
    final mode = _db.select('PRAGMA journal_mode = DELETE').first.values.first;
    if (mode != 'delete') throw StateError('The ledger is still in use.');
    _db.close();
  }

  static int get _now => DateTime.now().toUtc().millisecondsSinceEpoch;
}

/// The cash account and the day it began, which is also the day cash routing
/// begins. Held together because using one without the other is the bug this
/// pair exists to prevent.
class _CashAccount {
  const _CashAccount({required this.id, required this.createdAt});

  final String id;
  final DateTime createdAt;
}
