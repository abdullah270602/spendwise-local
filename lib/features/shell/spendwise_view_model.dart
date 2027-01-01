import 'package:flutter/foundation.dart';

import '../../app/home_period.dart';
import '../../core/currency.dart';
import '../../core/debt_kind.dart';
import '../../data/ledger_backup.dart' show BackupContents;
import '../../data/local_ledger.dart' show CategoryLesson;
import '../../data/parser_health.dart';
export '../../app/home_period.dart';
export '../../core/debt_kind.dart';
export '../../data/ledger_backup.dart'
    show
        BackupContents,
        BackupException,
        BackupProblem,
        backupPasswordLength,
        backupSavedAt;
export '../../data/local_ledger.dart' show CategoryLesson;

enum TransactionKind { expense, income, transfer }

enum ReviewReason {
  possibleDuplicate,
  possibleTransfer,
  needsCategory,
  lowConfidence,
  parseFailed,
  unknownCost,
}

enum SourceHealth { healthy, idle, stale, permissionRequired, error }

enum EvidenceState { accepted, duplicate, matched, unparsed, ignored }

enum ExportFormat { csv, json }

final class ExportCancelledException implements Exception {
  const ExportCancelledException();
}

class MoneyViewData {
  const MoneyViewData(this.minorUnits, {this.currency = 'PKR'});
  final int minorUnits;
  final String currency;
  double get majorUnits =>
      minorUnits / (currencyForCode(currency)?.multiplier ?? 100);
  MoneyViewData get absolute =>
      MoneyViewData(minorUnits.abs(), currency: currency);
}

@immutable
class TransactionViewData {
  const TransactionViewData({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.kind,
    required this.occurredAt,
    required this.category,
    this.accountName = '',
    this.note = '',
    this.evidenceCount = 1,
    this.isReviewed = true,
    this.isLocked = false,
    this.accountId,
    this.toAccountId,
    this.evidence = const [],
    this.debtId,
    this.balances = const [],
    this.uncounted = false,
    this.other,
    this.asks,
    this.between,
  });
  final String id;
  final String title;
  final String subtitle;

  /// What the account moved by, or what was charged while nobody has said what
  /// it moved by. For a move, what left.
  final MoneyViewData amount;
  final TransactionKind kind;
  final DateTime occurredAt;
  final String category;
  final String accountName;
  final String note;
  final int evidenceCount;
  final bool isReviewed;

  /// Whether reconciliation has been told to leave this entry alone.
  ///
  /// Reconciliation rebuilds automatic entries from stored evidence on every
  /// run, so an entry somebody has answered a question about — corrected,
  /// reviewed, or attached to a loan — has to be exempt or the next sync
  /// would quietly undo them. An owner who has corrected an entry once wants
  /// to know it will not revert, and this is the fact that says so.
  final bool isLocked;
  final String? accountId;
  final String? toAccountId;
  final List<EvidenceViewData> evidence;

  /// Set when this is a loan being made or repaid. Such a movement is
  /// neither spending nor income, so it is left out of both.
  final String? debtId;

  bool get isLoanMovement => debtId != null;

  /// Whether its category is the owner's to choose. A loan's comes from the
  /// loan, a move is between their own accounts, and a balance correction is
  /// found by the category it has.
  bool get canBeFiled =>
      kind != TransactionKind.transfer &&
      !isLoanMovement &&
      category != 'Balance adjustment';

  /// Charged in a currency its account does not keep, and nobody has said yet
  /// what it cost there. Every balance and total leaves it out until then.
  final bool uncounted;

  /// The same money in a second currency, never negative: what was charged,
  /// once [amount] is what it cost, or what arrived when [amount] is what left.
  final MoneyViewData? other;

  /// The currency this entry still needs a figure in, or null when it needs
  /// none.
  final String? asks;

  /// The currencies either side of a move between accounts that keep two
  /// different ones, or null for every other entry. Such a move is an
  /// exchange: rupees fall and dollars rise, and neither is spending or income.
  final ({String from, String to})? between;

  /// This entry's figure in [currency], never negative, or null while nobody
  /// has said one.
  MoneyViewData? figureIn(String currency) => amount.currency == currency
      ? amount.absolute
      : other?.currency == currency
      ? other
      : null;

  /// Whether this belongs in a total of [currency]. Every sum of entries asks
  /// this first: a figure carries no reminder of what it is a figure of.
  bool countsIn(String currency) =>
      !uncounted && between == null && amount.currency == currency;

  /// What each account this entry touched held before and after it.
  ///
  /// Every other figure in this app is derived from something derived. This
  /// is the one an owner can hold against a bank statement and check without
  /// trusting a single sum SpendWise made — which is the whole reason it is
  /// worth carrying all the way out to a screen.
  ///
  /// Empty when the entry reached no account: an alert that matched nothing
  /// has no balance to have moved, and inventing one would be the app
  /// asserting something it cannot know. Two entries for a transfer, which
  /// moves two accounts at once.
  final List<AccountBalanceChange> balances;
}

/// One account's balance either side of one entry.
@immutable
class AccountBalanceChange {
  const AccountBalanceChange({
    required this.accountId,
    required this.accountName,
    required this.beforeMinor,
    required this.afterMinor,
    this.currency = 'PKR',
  });

  final String accountId;
  final String accountName;
  final int beforeMinor;
  final int afterMinor;
  final String currency;

  int get deltaMinor => afterMinor - beforeMinor;
}

@immutable
class EvidenceViewData {
  const EvidenceViewData({
    required this.id,
    required this.sourceLabel,
    required this.observedAt,
    required this.state,
    this.packageName = '',
    this.title = '',
    this.body = '',
    this.parserId = 'deterministic',
    this.ruleId = '',
    this.confidence = 1,
    this.reasons = const [],
  });
  final String id;
  final String sourceLabel;
  final String packageName;
  final DateTime observedAt;
  final EvidenceState state;
  final String title;
  final String body;
  final String parserId;
  final String ruleId;
  final double confidence;
  final List<String> reasons;
}

@immutable
class AccountSourceViewData {
  const AccountSourceViewData({
    required this.id,
    required this.label,
    this.packageName = '',
    this.kind = 'app',
  });
  final String id;
  final String label;
  final String packageName;
  final String kind;
}

@immutable
class AccountViewData {
  const AccountViewData({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.isIncluded = true,
    this.suffix = '',
    this.currency = 'PKR',
    this.institution = '',
    this.sources = const [],
  });
  final String id;
  final String name;
  final String type;
  final MoneyViewData balance;
  final bool isIncluded;
  final String suffix;
  final String currency;
  final String institution;
  final List<AccountSourceViewData> sources;

  /// Whether this is the cash pocket SpendWise makes by itself rather than an
  /// account the owner set up.
  ///
  /// It exists from the moment setup finishes, so any question of the shape
  /// "has this person added an account yet" has to ask around it -- otherwise
  /// the answer is yes forever and nobody is ever asked for their bank. It is
  /// also not somewhere a bank alert can be filed: alert routing excludes it
  /// deliberately, because notes send no notifications.
  bool get isCash => type.toLowerCase().contains('cash');
}

@immutable
class SourceViewData {
  const SourceViewData({
    required this.packageName,
    required this.label,
    required this.enabled,
    this.lastSeenAt,
    this.health = SourceHealth.idle,
    this.observationCount = 0,
    this.statusDetail = '',
    this.iconPng,
  });
  final String packageName;
  final String label;
  final bool enabled;
  final DateTime? lastSeenAt;
  final SourceHealth health;
  final int observationCount;
  final String statusDetail;
  final Uint8List? iconPng;
}

@immutable
class DeletedAccountViewData {
  const DeletedAccountViewData({required this.id, required this.name});

  final String id;
  final String name;
}

@immutable
class CategorySpendViewData {
  const CategorySpendViewData({
    required this.category,
    required this.amount,
    required this.fraction,
  });
  final String category;
  final MoneyViewData amount;
  final double fraction;
}

@immutable
class ReviewViewData {
  const ReviewViewData({
    required this.id,
    required this.reason,
    required this.title,
    required this.description,
    required this.transactions,
  });
  final String id;
  final ReviewReason reason;
  final String title;
  final String description;
  final List<TransactionViewData> transactions;
}

/// What one tap on a Review rule does. Review used to ask the user to clear
/// alerts one at a time; a decision now names every alert it covers, so the
/// same tap that fixes one fixes ten.
enum ReviewDecisionKind {
  /// Accept the parse as-is and lock it.
  confirm,

  /// Accept, but file everything under one category first.
  categorize,

  /// Accept, but attach everything to one account first.
  route,

  /// The parser read the direction backwards; flip it, then accept.
  redirect,

  /// These were never transactions. Drop the raw alerts.
  dismissSource,

  /// The alert was readable all along; it just had nowhere to go. File the
  /// raw alerts onto an account and read them again.
  routeAlerts,

  /// These alerts are transactions; the parser just could not tell which way
  /// the money went. Take the user's answer and file them.
  fileAlerts,

  /// These are a loan coming home, not money earned or spent. Attach them to
  /// the loan, which is what takes them out of the month.
  settleLoan,
}

@immutable
class ReviewDecision {
  const ReviewDecision({
    required this.kind,
    this.transactionIds = const [],
    this.category,
    this.accountId,
    this.expense = true,
    this.packageName,
    this.alertIds = const [],
    this.debtId,
  });

  final ReviewDecisionKind kind;
  final List<String> transactionIds;
  final String? category;
  final String? accountId;
  final bool expense;
  final String? packageName;

  /// Raw observation ids, for decisions that act before parsing.
  final List<String> alertIds;

  /// The loan these entries belong to, for [ReviewDecisionKind.settleLoan].
  final String? debtId;

  int get count => alertIds.isEmpty ? transactionIds.length : alertIds.length;
}

/// Money that left but is still yours, or arrived but is not.
///
/// A bank alert cannot tell a loan from a purchase -- both read "PKR 20,000
/// sent". Only the person knows, so this is marked by hand, and once marked
/// the money stops counting as spending because it is coming back.
@immutable
class DebtViewData {
  const DebtViewData({
    required this.id,
    required this.kind,
    required this.counterparty,
    required this.principal,
    required this.settled,
    this.settledByHand = const MoneyViewData(0),
    required this.outstanding,
    required this.openedAt,
    required this.isSettled,
    this.accountId,
    this.note,
    this.closedAt,
    this.isTotal = false,
    this.handNet = const MoneyViewData(0),
    this.moves = const [],
  });

  final String id;

  /// Whether this is one running total for a person, which money goes into
  /// both ways and which can cross nothing, and not a single loan.
  final bool isTotal;

  /// Everything that moved on it, oldest first, beginning with the loan.
  final List<DebtMoveViewData> moves;

  /// On a total, what was recorded by hand: positive went to them.
  final MoneyViewData handNet;

  /// Positive while they owe the owner, negative while the owner owes them.
  int get net => lent ? outstanding.minorUnits : -outstanding.minorUnits;

  /// Whose money it was and which way it moved.
  final DebtKind kind;

  /// True when the user lent it out.
  bool get lent => kind.owedToUser;

  /// True when the money is in an account but is not theirs to spend.
  bool get isHeld => kind == DebtKind.holding;
  final String counterparty;
  final MoneyViewData principal;
  final MoneyViewData settled;

  /// How much of [settled] was typed in as an amount rather than attached to
  /// an entry. Money recorded this way is right for cash and wrong for a
  /// bank repayment, whose entry is still counted as income until it is
  /// attached -- so this is what says the correction is available.
  final MoneyViewData settledByHand;
  final MoneyViewData outstanding;
  final DateTime openedAt;
  final bool isSettled;

  /// The account the money landed in, taken from the entry that opened the
  /// loan.
  ///
  /// Held money has to come off what can be spent, and that subtraction is
  /// only right where the money actually is. Somebody's funds paid straight
  /// into a savings account were being taken off an everyday total they had
  /// never joined, which showed the owner less of their own money than they
  /// had. Null when the opening entry reached no account at all.
  final String? accountId;
  final String? note;
  final DateTime? closedAt;

  bool get isPartlyPaid => settled.minorUnits > 0 && outstanding.minorUnits > 0;
}

/// One amount that moved on a loan, and where it came from or went.
typedef DebtMoveViewData = ({
  DateTime at,
  MoneyViewData amount,
  bool wentToThem,

  /// What the loan started with, and not something since.
  bool began,

  /// The account it moved through. Null for cash, and for an entry that is
  /// gone.
  String? account,
  bool byHand,
});

/// A category the user can file a transaction under. System categories are
/// the ones the classifier knows by name; the rest the user added.
@immutable
class CategoryViewData {
  const CategoryViewData({
    required this.id,
    required this.name,
    required this.kind,
    this.isSystem = true,
  });

  final String id;
  final String name;

  /// 'expense', 'income' or 'both'.
  final String kind;
  final bool isSystem;

  bool suits(TransactionKind transactionKind) => switch (transactionKind) {
    TransactionKind.income => kind == 'income' || kind == 'both',
    TransactionKind.expense => kind == 'expense' || kind == 'both',
    TransactionKind.transfer => true,
  };
}

/// One captured notification as it arrived. Review groups alerts into rules,
/// but the raw text has to stay reachable -- a summary the user cannot check
/// is just an assertion.
@immutable
class AlertViewData {
  const AlertViewData({
    required this.id,
    required this.observedAt,
    required this.title,
    required this.body,
    required this.sourceLabel,
    required this.status,
    this.packageName,
    this.reason,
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
  final String? accountName;

  bool get reachedLedger => status == 'parsed';
  bool get ignored => status == 'ignored';
}

@immutable
class DashboardViewData {
  const DashboardViewData({
    required this.netWorth,
    required this.incomeThisMonth,
    required this.spendingThisMonth,
    required this.monthlyChangePercent,
    this.spendableBalance,
    this.savingsBalance,
    this.netCashFlow,
    this.categorySpending = const [],
    this.recentTransfers = const [],
  });
  final MoneyViewData netWorth;
  final MoneyViewData? spendableBalance;
  final MoneyViewData? savingsBalance;
  final MoneyViewData incomeThisMonth;
  final MoneyViewData spendingThisMonth;
  final double monthlyChangePercent;
  final MoneyViewData? netCashFlow;
  final List<CategorySpendViewData> categorySpending;
  final List<TransactionViewData> recentTransfers;
}

@immutable
class TransactionCorrectionDraft {
  const TransactionCorrectionDraft({
    required this.kind,
    required this.category,
    this.accountId,
    this.toAccountId,
    this.payee,
    this.amountMinor,
    this.currency,
    this.occurredAt,
    this.rememberPayeeCategory = true,
  });
  final TransactionKind kind;
  final String category;
  final String? accountId;
  final String? toAccountId;

  /// Who this was with, as the owner would write it.
  ///
  /// Null leaves the name the parser read alone. A value replaces it, and
  /// also becomes what the category rule is keyed on -- a name the owner
  /// typed is better evidence of who a payee is than one a bank abbreviated
  /// to fifteen characters.
  final String? payee;

  /// What it cost, in minor units, and in which currency.
  ///
  /// Both null leaves the figure the parser read alone.
  ///
  /// The currency is editable because of one case the parser cannot solve
  /// and should not pretend to: a card in one currency charged in another.
  /// "You spent USD 5.00 at A SHOP. Your available balance is PKR 1997.77"
  /// states the charge in dollars and the balance in rupees, and never
  /// states what the charge cost in rupees. SpendWise will not invent an
  /// exchange rate, so the entry is filed in dollars and the rupee account
  /// it belongs to never moves by the right amount. The owner has the figure
  /// -- it is on their statement, or it is the difference between two quoted
  /// balances -- and this is where they put it in.
  final int? amountMinor;
  final String? currency;

  /// When it happened, or null to leave that alone. Only for an entry typed by
  /// hand: the time a bank gave is evidence.
  final DateTime? occurredAt;

  /// Whether this filing should also teach the app where this payee goes.
  ///
  /// The decision moved here from a six-second window over a different
  /// screen. It belongs with the category it is about, before the save
  /// rather than after it, where there is no clock running and the payee and
  /// the category are both on screen to read.
  final bool? rememberPayeeCategory;
}

@immutable
class AccountCreationDraft {
  const AccountCreationDraft({
    required this.name,
    required this.type,
    required this.openingBalance,
    this.currency = 'PKR',
    this.institution = '',
    this.suffix = '',
    this.sourcePackages = const {},
    this.smsSenderPattern = '',
  });
  final String name;
  final String type;
  final MoneyViewData openingBalance;
  final String currency;
  final String institution;
  final String suffix;
  final Set<String> sourcePackages;
  final String smsSenderPattern;
}

@immutable
class AccountUpdateDraft {
  const AccountUpdateDraft({
    required this.name,
    required this.type,
    required this.institution,
    required this.suffix,
    required this.sourcePackages,
  });
  final String name;
  final String type;
  final String institution;
  final String suffix;
  final Set<String> sourcePackages;
}

@immutable
class ExportRequest {
  const ExportRequest({
    required this.format,
    this.from,
    this.to,
    this.accountIds = const {},
    this.kinds = const {},
    this.categories = const {},
    this.includeEvidence = false,
  });
  final ExportFormat format;
  final DateTime? from;
  final DateTime? to;
  final Set<String> accountIds;
  final Set<TransactionKind> kinds;
  final Set<String> categories;
  final bool includeEvidence;
}

@immutable
class ManualTransactionDraft {
  const ManualTransactionDraft({
    required this.title,
    required this.amount,
    required this.kind,
    required this.accountId,
    required this.category,
    required this.occurredAt,
    this.toAccountId,
    this.note = '',
  });
  final String title;
  final MoneyViewData amount;
  final TransactionKind kind;
  final String accountId;
  final String? toAccountId;
  final String category;
  final DateTime occurredAt;
  final String note;
}

abstract class SpendWiseViewModel implements Listenable {
  bool get onboardingComplete;
  bool get notificationAccessGranted;
  DashboardViewData get dashboard;
  List<TransactionViewData> get transactions;
  List<AccountViewData> get accounts;
  List<ReviewViewData> get reviews;
  List<SourceViewData> get sources;

  Future<void> completeOnboarding();
  Future<void> requestNotificationAccess();
  Future<void> setSourceEnabled(String packageName, bool enabled);
  Future<void> addAccount(
    String name,
    String type,
    MoneyViewData openingBalance,
  );
  Future<void> saveManualTransaction(ManualTransactionDraft draft);
  Future<void> deleteTransaction(String id);
  Future<void> restoreTransaction(String id);
  Future<void> resolveReview(String id, {required bool merge});
  Future<void> exportData();
  Future<void> eraseAllData();
}

/// A view model that remembers what the last correction taught.
///
/// Deliberately its own interface rather than another member on
/// [SpendWiseAdvancedViewModel]: that one has thirty-odd implementations,
/// almost all of them test fakes, and none of them has an opinion about
/// this. Asking every one of them to answer a question they do not care
/// about is how a small feature turns into a thirty-file diff.
abstract class CategoryLessonSource {
  CategoryLesson? takeCategoryLesson();

  /// Undoes the standing rule the last correction wrote, leaving that
  /// correction itself in place.
  void forgetCategoryRule(String merchant);

  /// Whether this payee already files itself.
  bool filesItself(String merchant);
}

/// A view model that can file entries under a category, one or many.
///
/// Its own interface for the reason [CategoryLessonSource] is.
abstract class CategoryFiler {
  /// Changes the category and nothing else. With [learn] the payees of these
  /// entries file themselves there from now on; without it a rule that stands
  /// is left standing. [filed] leaves out what has no category to choose: see
  /// [TransactionViewData.canBeFiled].
  Future<({int filed, Undo undo})> fileEntries(
    Iterable<String> ids,
    String category, {
    bool learn = false,
  });
}

/// A view model that can say what a new entry probably is.
///
/// Its own interface for the reason [CategoryLessonSource] is.
abstract class EntryGuessSource {
  /// The category a bank alert with this name would be filed under: the
  /// owner's own rules first, then the app's. Null where neither knows it.
  String? guessCategory(String name, TransactionKind kind);

  /// Reads a message somebody sent here, the way a bank alert is read. It
  /// saves nothing.
  MessageReading readMessage(String text);
}

/// What a message says about one payment, as far as it says anything.
@immutable
class MessageReading {
  const MessageReading({
    this.kind = TransactionKind.expense,
    this.saysWhichWay = true,
    this.amount,
    this.name,
    this.accountId,
    this.toAccountId,
    this.at,
  });

  final TransactionKind kind;

  /// False where the message has an amount and never says which way it went.
  final bool saysWhichWay;

  /// Null when no payment was found in it.
  final MoneyViewData? amount;
  final String? name;

  /// The account it names, or one that keeps the currency it is in.
  final String? accountId;
  final String? toAccountId;

  /// The day written in it.
  final DateTime? at;
}

/// What Android says about whether alerts can reach the app.
typedef CaptureHealth = ({bool connected, DateTime? lastAlert});

/// A view model that knows that.
///
/// Its own interface for the reason [CategoryLessonSource] is.
abstract class CaptureHealthSource {
  /// Null until Android has answered.
  CaptureHealth? get captureHealth;

  /// Asks it again.
  Future<void> checkCapture();
}

/// A view model that can keep a thing now and leave the screens as they are.
///
/// Its own interface for the reason [CategoryLessonSource] is.
abstract class QuietLedger {
  /// Deletes [id] at once, and hands back what tells the screens.
  VoidCallback deleteQuietly(String id);

  /// The ledger that is open. It is another one once everything was erased.
  Object get book;

  /// Keeps a view preference that nothing on the screen is drawn from. What was
  /// seen of another [book] than the open one is not kept in this one.
  void keepQuietly(String key, String value, {required Object book});
}

/// Undoes the change that handed it back.
typedef Undo = Future<void> Function();

/// What a cost would do, worked out before it is saved.
@immutable
class CostPreviewData {
  const CostPreviewData({
    this.balances = const [],
    this.correctedOn,
    this.matches = const [],
    this.rate,
    this.unlike,
  });

  /// Every balance it would move, as it stands and as it would read.
  final List<({String account, MoneyViewData before, MoneyViewData after})>
  balances;

  /// The day the balance was next corrected by hand after the charge, if it
  /// was. That correction may already hold the cost, which is the only time
  /// "Already in my balance" is worth offering.
  final DateTime? correctedOn;

  /// Entries of exactly this amount already on the same account, newest first
  /// and at most three: probably the bank's own alert for the same money.
  /// Joining the two counts it once.
  final List<TransactionViewData> matches;

  /// The two figures read back: "works out at PKR 280 per USD".
  final String? rate;

  /// What one [unit] comes to this time and what it came to last time, only
  /// when the two are five times apart or more. That is what a slipped zero
  /// looks like: missing when [low], and one too many when not.
  final ({MoneyViewData now, MoneyViewData last, String unit, bool low})?
  unlike;
}

/// A view model whose whole ledger can be saved to a file and brought back.
abstract class BackupKeeper {
  /// Asks where to put it, writes it there and checks it. Null when nobody
  /// chose a place.
  Future<BackupContents?> saveBackup(String password);

  /// Only while there is nothing here a backup could replace.
  bool get canRestore;

  /// The file the owner chose, or null. Throws a [BackupException] for one
  /// that no password would open.
  Future<String?> pickBackup();

  Future<BackupContents> lookInto(String file, String password);
  Future<void> restoreBackup(String file, String password);
}

/// A view model that can keep one running total for a person.
abstract class DebtTotalSource {
  /// Adds an entry to the total [debtId] stands for, making it one if it was
  /// a single loan until now.
  Future<void> joinDebt({required String debtId, required String entryId});

  /// Takes one entry back out of the total it is in.
  Future<void> leaveDebt(String entryId);

  /// Makes one total of two loans, under the name of [into].
  Future<void> mergeDebts({required String from, required String into});
}

/// What the newest alert with a balance said, and where the account parted
/// from the bank if it has. A negative [missing] left; a positive one came.
typedef BankCheckViewData = ({
  DateTime at,
  MoneyViewData said,
  BankGapView? gap,
});
typedef BankGapView = ({
  MoneyViewData missing,
  TransactionViewData before,
  TransactionViewData after,
});

/// A view model whose accounts can be held against their own alerts.
abstract class BankCheckSource {
  /// Null when there is nothing worth saying.
  BankCheckViewData? bankCheck(String accountId);
}

/// A view model that keeps accounts in more than one currency.
///
/// Its own interface for the reason [CategoryLessonSource] is: the test fakes
/// of the big one have no opinion about it.
abstract class CurrencySource {
  List<CategorySpendViewData> categorySpendingOf(
    String currency, {
    required DateTime from,
    required DateTime to,
  });

  CostPreviewData previewCost(String id, MoneyViewData cost);

  /// Records what a charge cost, or the missing side of a move. With
  /// [alreadyInBalance] the cost comes out of the correction made since, so
  /// the balance stays as it is.
  Future<Undo> priceTransaction(
    String id,
    MoneyViewData cost, {
    bool alreadyInBalance = false,
  });

  /// Makes one entry of two that are the same money in two currencies.
  Future<Undo> joinTransactions(String a, String b);

  /// Why an account cannot keep [currency] instead, or null when it can.
  String? currencyChangeRefusal(String accountId, String currency);

  /// Says an account was in another currency all along. [balance] is what it
  /// holds now, in that currency.
  Future<void> changeAccountCurrency(String accountId, MoneyViewData balance);
}

abstract class SpendWiseAdvancedViewModel implements SpendWiseViewModel {
  bool get busy;
  String? get errorMessage;
  bool get demoDataEnabled;
  bool get showSavingsOnHome;
  List<String> get ownNames;
  DeletedAccountViewData? get lastDeletedAccount;
  Future<void> correctTransaction(String id, TransactionCorrectionDraft draft);
  Future<void> exportLedger(ExportRequest request);
  Future<void> setDemoDataEnabled(bool enabled);
  Future<void> setShowSavingsOnHome(bool enabled);
  Future<void> setOwnNames(List<String> names);
  Future<void> addDetailedAccount(AccountCreationDraft draft);
  Future<void> updateDetailedAccount(String id, AccountUpdateDraft draft);
  Future<void> setAccountCurrentBalance(String id, MoneyViewData balance);
  Future<void> archiveAccount(String id);
  Future<void> restoreAccount(String id);
  Future<NotificationTrayScanViewData> scanNotificationTray();
  Future<void> applyReviewDecision(ReviewDecision decision);

  /// What stretch of time Home is a picture of.
  HomePeriod get homePeriod;
  void setHomePeriod(HomePeriod period);

  /// Loans made and taken, newest first.
  List<DebtViewData> get debts;

  /// Marks an existing entry as a loan and opens the debt behind it.
  Future<void> openDebt({
    required String transactionId,
    required DebtKind kind,
    required String counterparty,
    String? note,
  });

  /// What a bulk dismissal is about to hide, captured so it can be undone.
  Map<String, String> unresolvedAlertStatuses(String? packageName);

  /// Puts dismissed alerts back exactly as they were.
  Future<void> restoreAlerts(Map<String, String> statuses);

  /// Re-files an existing debt as a different story, for history recorded
  /// before the story it needed existed.
  Future<void> changeDebtKind({required String debtId, required DebtKind kind});

  /// Records money coming back. Pass [transactionId] when a real entry in the
  /// ledger is the repayment; omit it for cash that never touched an account.
  Future<void> settleDebt({
    required String debtId,
    required MoneyViewData amount,
    String? transactionId,
    bool replacingByHand = false,
  });

  Future<void> closeDebt(String id);
  Future<void> removeDebt(String id);

  /// Every category available to file under, system and user-added.
  List<CategoryViewData> get categories;

  /// Adds one of the user's own. Returns the name actually stored, which may
  /// be an existing category if the name was already taken.
  Future<String> addCategory(String name, {String kind});

  Future<void> removeCategory(String id);

  /// Captured alerts, newest first. Defaults to the ones still unresolved.
  List<AlertViewData> alerts({String? packageName, bool onlyUnresolved = true});

  /// Alerts that read like money but reached no account.
  List<AlertViewData> get unroutedAlerts;

  /// Alerts a source sent that were judged not to be about money.
  List<AlertViewData> skippedAlerts({String? packageName});

  /// Apps that carry more than one institution, so they are never bound to a
  /// single account.
  bool isSharedSource(String packageName);

  /// What the parser is managing, per source. Read fresh each time: it is
  /// opened rarely and being a page behind would make it useless.
  ParserHealth parserHealth();

  /// What was spent per category over one window, for a screen that resolves
  /// its own rather than taking the dashboard's.
  List<CategorySpendViewData> categorySpendingIn({
    required DateTime from,
    required DateTime to,
  });

  /// Every permission this build declares, read back from the installed
  /// package. Shown in the guide so the privacy claim can be checked
  /// rather than believed.
  Future<List<String>> declaredPermissions();

  String? viewPreference(String key);
  void setViewPreference(String key, String value);
  void dismissError();
}

enum NotificationTrayScanViewStatus {
  completed,
  accessRequired,
  listenerUnavailable,
}

final class NotificationTrayScanViewData {
  const NotificationTrayScanViewData({
    required this.status,
    this.activeCount = 0,
    this.eligibleCount = 0,
    this.queuedCount = 0,
    this.duplicateCount = 0,
    this.failedCount = 0,
  });

  final NotificationTrayScanViewStatus status;
  final int activeCount;
  final int eligibleCount;
  final int queuedCount;
  final int duplicateCount;
  final int failedCount;
}

extension SpendWiseAdvancedAccess on SpendWiseViewModel {
  SpendWiseAdvancedViewModel? get _advanced =>
      this is SpendWiseAdvancedViewModel
      ? this as SpendWiseAdvancedViewModel
      : null;
  bool get uiBusy => _advanced?.busy ?? false;
  String? get uiErrorMessage => _advanced?.errorMessage;
  bool get uiDemoDataEnabled => _advanced?.demoDataEnabled ?? false;
  bool get uiShowSavingsOnHome => _advanced?.showSavingsOnHome ?? false;
  List<String> get uiOwnNames => _advanced?.ownNames ?? const [];
  DeletedAccountViewData? get uiLastDeletedAccount =>
      _advanced?.lastDeletedAccount;
  Future<void> uiCorrectTransaction(
    String id,
    TransactionCorrectionDraft draft,
  ) =>
      _advanced?.correctTransaction(id, draft) ??
      Future.error(UnsupportedError('Transaction correction is not available'));
  Future<void> uiExportLedger(ExportRequest request) =>
      _advanced?.exportLedger(request) ?? exportData();
  Future<void> uiSetDemoDataEnabled(bool enabled) =>
      _advanced?.setDemoDataEnabled(enabled) ?? Future.value();
  Future<void> uiSetShowSavingsOnHome(bool enabled) =>
      _advanced?.setShowSavingsOnHome(enabled) ?? Future.value();
  Future<void> uiSetOwnNames(List<String> names) =>
      _advanced?.setOwnNames(names) ?? Future.value();
  Future<void> uiAddDetailedAccount(AccountCreationDraft draft) =>
      _advanced?.addDetailedAccount(draft) ??
      addAccount(draft.name, draft.type, draft.openingBalance);
  Future<void> uiUpdateDetailedAccount(String id, AccountUpdateDraft draft) =>
      _advanced?.updateDetailedAccount(id, draft) ??
      Future.error(UnsupportedError('Account editing is not available'));
  Future<void> uiSetAccountCurrentBalance(String id, MoneyViewData balance) =>
      _advanced?.setAccountCurrentBalance(id, balance) ??
      Future.error(UnsupportedError('Balance adjustment is not available'));
  Future<void> uiArchiveAccount(String id) =>
      _advanced?.archiveAccount(id) ??
      Future.error(UnsupportedError('Account removal is not available'));
  Future<void> uiRestoreAccount(String id) =>
      _advanced?.restoreAccount(id) ??
      Future.error(UnsupportedError('Account restore is not available'));
  Future<NotificationTrayScanViewData> uiScanNotificationTray() =>
      _advanced?.scanNotificationTray() ??
      Future.error(
        UnsupportedError('Notification tray recovery is not available'),
      );

  /// Deletes [id], and hands back what tells the screens, for one that has to
  /// close first. Where that cannot wait they are told at once.
  Future<VoidCallback> uiDeleteQuietly(String id) async {
    if (this case final QuietLedger ledger) return ledger.deleteQuietly(id);
    await deleteTransaction(id);
    return () {};
  }

  CaptureHealth? get uiCaptureHealth => switch (this) {
    final CaptureHealthSource source => source.captureHealth,
    _ => (connected: true, lastAlert: null),
  };

  Future<void> uiCheckCapture() async {
    if (this case final CaptureHealthSource source) await source.checkCapture();
  }

  /// The ledger that is open, or this where there is only ever one.
  Object get uiBook => switch (this) {
    final QuietLedger ledger => ledger.book,
    _ => this,
  };

  List<AlertViewData> uiAlerts({
    String? packageName,
    bool onlyUnresolved = true,
  }) =>
      _advanced?.alerts(
        packageName: packageName,
        onlyUnresolved: onlyUnresolved,
      ) ??
      const [];
  List<AlertViewData> get uiUnroutedAlerts =>
      _advanced?.unroutedAlerts ?? const [];
  List<AlertViewData> uiSkippedAlerts({String? packageName}) =>
      _advanced?.skippedAlerts(packageName: packageName) ?? const [];
  bool uiIsSharedSource(String packageName) =>
      _advanced?.isSharedSource(packageName) ?? false;
  ParserHealth uiParserHealth() =>
      _advanced?.parserHealth() ?? const ParserHealth(sources: []);

  /// What the last correction taught, once. Null when nothing was filed, the
  /// lesson has already been reported, or this view model does not keep one.
  CategoryLesson? uiTakeCategoryLesson() {
    final model = _advanced;
    if (model is! CategoryLessonSource) return null;
    return (model as CategoryLessonSource).takeCategoryLesson();
  }

  MessageReading uiReadMessage(String text) => switch (this) {
    final EntryGuessSource source => source.readMessage(text),
    _ => const MessageReading(),
  };

  String? uiGuessCategory(String name, TransactionKind kind) => switch (this) {
    final EntryGuessSource source => source.guessCategory(name, kind),
    _ => null,
  };

  bool uiFilesItself(String merchant) {
    final model = _advanced;
    if (model is! CategoryLessonSource) return false;
    return (model as CategoryLessonSource).filesItself(merchant);
  }

  Future<({int filed, Undo undo})> uiFileEntries(
    Iterable<String> ids,
    String category, {
    bool learn = false,
  }) => switch (this) {
    final CategoryFiler filer => filer.fileEntries(ids, category, learn: learn),
    _ => Future.error(UnsupportedError('Entries cannot be filed')),
  };

  void uiForgetCategoryRule(String merchant) {
    final model = _advanced;
    if (model is! CategoryLessonSource) return;
    (model as CategoryLessonSource).forgetCategoryRule(merchant);
  }

  Future<List<String>> uiDeclaredPermissions() =>
      _advanced?.declaredPermissions() ?? Future.value(const []);
  HomePeriod get uiHomePeriod =>
      _advanced?.homePeriod ?? HomePeriod.calendarMonth;
  void uiSetHomePeriod(HomePeriod period) => _advanced?.setHomePeriod(period);
  List<DebtViewData> get uiDebts => _advanced?.debts ?? const [];
  List<CategorySpendViewData> uiCategorySpendingIn({
    required DateTime from,
    required DateTime to,
    String? currency,
  }) => switch (this) {
    final CurrencySource source when currency != null =>
      source.categorySpendingOf(currency, from: from, to: to),
    _ =>
      _advanced?.categorySpendingIn(from: from, to: to) ??
          dashboard.categorySpending,
  };

  CurrencySource? get _currencies => switch (this) {
    final CurrencySource source => source,
    _ => null,
  };
  CostPreviewData uiPreviewCost(String id, MoneyViewData cost) =>
      _currencies?.previewCost(id, cost) ?? const CostPreviewData();
  Future<Undo> uiPriceTransaction(
    String id,
    MoneyViewData cost, {
    bool alreadyInBalance = false,
  }) =>
      _currencies?.priceTransaction(
        id,
        cost,
        alreadyInBalance: alreadyInBalance,
      ) ??
      Future.error(UnsupportedError('Costs cannot be recorded'));
  Future<Undo> uiJoinTransactions(String a, String b) =>
      _currencies?.joinTransactions(a, b) ??
      Future.error(UnsupportedError('Entries cannot be joined'));
  String? uiCurrencyChangeRefusal(String accountId, String currency) =>
      _currencies?.currencyChangeRefusal(accountId, currency);
  Future<void> uiChangeAccountCurrency(
    String accountId,
    MoneyViewData balance,
  ) =>
      _currencies?.changeAccountCurrency(accountId, balance) ??
      Future.error(UnsupportedError('Account editing is not available'));
  Future<void> uiOpenDebt({
    required String transactionId,
    required DebtKind kind,
    required String counterparty,
    String? note,
  }) =>
      _advanced?.openDebt(
        transactionId: transactionId,
        kind: kind,
        counterparty: counterparty,
        note: note,
      ) ??
      Future.error(UnsupportedError('Loans are not available'));
  Map<String, String> uiUnresolvedAlertStatuses(String? packageName) =>
      _advanced?.unresolvedAlertStatuses(packageName) ?? const {};
  Future<void> uiRestoreAlerts(Map<String, String> statuses) =>
      _advanced?.restoreAlerts(statuses) ?? Future.value();
  Future<void> uiChangeDebtKind({
    required String debtId,
    required DebtKind kind,
  }) =>
      _advanced?.changeDebtKind(debtId: debtId, kind: kind) ??
      Future.error(UnsupportedError('Loans are not available'));
  Future<void> uiSettleDebt({
    required String debtId,
    required MoneyViewData amount,
    String? transactionId,
    bool replacingByHand = false,
  }) =>
      _advanced?.settleDebt(
        debtId: debtId,
        amount: amount,
        transactionId: transactionId,
        replacingByHand: replacingByHand,
      ) ??
      Future.error(UnsupportedError('Loans are not available'));
  Future<void> uiCloseDebt(String id) =>
      _advanced?.closeDebt(id) ?? Future.value();
  Future<void> uiRemoveDebt(String id) =>
      _advanced?.removeDebt(id) ?? Future.value();
  List<CategoryViewData> get uiCategories => _advanced?.categories ?? const [];
  Future<String> uiAddCategory(String name, {String kind = 'expense'}) =>
      _advanced?.addCategory(name, kind: kind) ??
      Future.error(UnsupportedError('Categories cannot be added'));
  Future<void> uiRemoveCategory(String id) =>
      _advanced?.removeCategory(id) ?? Future.value();
  Future<void> uiApplyReviewDecision(ReviewDecision decision) =>
      _advanced?.applyReviewDecision(decision) ??
      Future.error(UnsupportedError('Review rules are not available'));

  /// Sticky view choices. Reads are
  /// synchronous and writes are fire-and-forget so a toggle never waits on
  /// storage -- these are preferences, not data.
  String? uiViewPreference(String key) => _advanced?.viewPreference(key);
  void uiSetViewPreference(String key, String value) =>
      _advanced?.setViewPreference(key, value);

  /// For a choice that nothing draws but the widget that made it.
  void uiKeepViewPreference(String key, String value) {
    if (this case final QuietLedger ledger) {
      return ledger.keepQuietly(key, value, book: ledger.book);
    }
    uiSetViewPreference(key, value);
  }

  void uiDismissError() => _advanced?.dismissError();
}
