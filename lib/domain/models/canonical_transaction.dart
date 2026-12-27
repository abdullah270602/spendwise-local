import '../../core/money.dart';

enum TransactionKind { expense, income, transfer }

enum TransactionOrigin { automatic, manual }

enum ReconciliationState { confirmed, probable, needsReview }

enum ReconciliationDecisionType { mergeEvidence, pairTransfer, keepSeparate }

final class ReconciliationDecision {
  const ReconciliationDecision({
    required this.id,
    required this.type,
    required this.candidateIds,
    required this.score,
    required this.reasons,
    this.reversible = true,
  });
  final String id;
  final ReconciliationDecisionType type;
  final Set<String> candidateIds;
  final double score;
  final List<String> reasons;
  final bool reversible;
}

final class CanonicalTransaction {
  const CanonicalTransaction({
    required this.id,
    required this.kind,
    required this.amount,
    required this.occurredAt,
    required this.evidenceIds,
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.description,
    this.note,
    this.needsReview = false,
    this.locked = false,
    this.origin = TransactionOrigin.automatic,
    this.reconciliationState,
    this.decisionIds = const {},
    this.debtId,
    this.other,
  });

  final String id;
  final TransactionKind kind;
  final Money amount;
  final DateTime occurredAt;
  final Set<String> evidenceIds;
  final String? accountId;
  final String? fromAccountId;
  final String? toAccountId;
  final String? description;
  final String? note;
  final bool needsReview;
  final bool locked;
  final TransactionOrigin origin;
  final ReconciliationState? reconciliationState;

  /// Set when this movement is a loan being made or repaid, in which case
  /// it is neither spending nor income -- the money is only in transit
  /// between the user and somebody they trust.
  final String? debtId;
  final Set<String> decisionIds;

  /// The same movement in a second currency, once somebody has said both: what
  /// a card was charged beside what it cost, or what arrived beside what left.
  final Money? other;

  /// This entry's figure in [currency], or null: nobody has said.
  ///
  /// The one rule for what an entry does to an account. An account moves by
  /// the figure in the currency it keeps, and by nothing else.
  Money? amountIn(String currency) => amount.currency == currency
      ? amount
      : other?.currency == currency
      ? other
      : null;

  ReconciliationState get effectiveReconciliationState =>
      reconciliationState ??
      (needsReview
          ? ReconciliationState.needsReview
          : ReconciliationState.confirmed);

  /// The same entry with its figures said again.
  CanonicalTransaction restated(Money amount, Money? other) =>
      _with(amount: amount, other: other);

  CanonicalTransaction copyWith({Set<String>? evidenceIds}) =>
      _with(amount: amount, other: other, evidenceIds: evidenceIds);

  CanonicalTransaction _with({
    required Money amount,
    required Money? other,
    Set<String>? evidenceIds,
  }) => CanonicalTransaction(
    id: id,
    kind: kind,
    amount: amount,
    occurredAt: occurredAt,
    evidenceIds: evidenceIds ?? this.evidenceIds,
    accountId: accountId,
    fromAccountId: fromAccountId,
    toAccountId: toAccountId,
    description: description,
    note: note,
    needsReview: needsReview,
    locked: locked,
    origin: origin,
    reconciliationState: reconciliationState,
    decisionIds: decisionIds,
    debtId: debtId,
    other: other,
  );
}
