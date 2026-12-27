import '../core/currency.dart';
import '../features/shell/spendwise_view_model.dart';
import 'money_words.dart';

const _homeKey = 'home_currency';
const _unknownKey = 'costs_unknown';
const _shownKey = 'home_currencies';

/// Where an entry stands with the currency its account keeps.
enum CostState {
  /// One figure, in the account's own currency. Nearly every entry.
  counted,

  /// Nobody has said what it came to there, so no balance or total holds it.
  waiting,

  /// Both figures are known.
  answered,
}

/// The money on one entry, ready to be written down.
typedef EntryMoney = ({
  CostState state,

  /// What the entry leads with, signed: what the account moved by, or the
  /// charge itself while that is waiting.
  MoneyViewData lead,

  /// The figure beside it once both are known: the charge, or what arrived.
  MoneyViewData? beside,

  /// "works out at PKR 280 per USD", once both are known.
  String? rate,

  /// While waiting: the currency to ask for, and the account it is about.
  String? asks,
  String? accountId,
});

/// What the accounts in one currency come to.
typedef CurrencyBalance = ({
  String currency,

  /// In the everyday accounts, less what is held there for somebody else.
  int available,
  int saved,
  int held,

  /// Out on loan, and owed to others.
  int lent,
  int owed,
});

/// Every question about which currency, answered in one place.
///
/// No two currencies are ever added together here, and nothing is converted.
/// The home one leads and the rest are named beside it.
extension CurrenciesOf on SpendWiseViewModel {
  /// The currency that leads. Until one has been written down, the currency of
  /// the first account that is not a pocket.
  String get homeCurrency =>
      uiViewPreference(_homeKey) ??
      (accounts.where((item) => !item.isCash).firstOrNull ??
              accounts.firstOrNull)
          ?.currency ??
      'PKR';

  /// Changes which currency leads. It converts nothing and moves no balance.
  void setHomeCurrency(String currency) {
    if (ledgerCurrencies.contains(currency)) {
      uiSetViewPreference(_homeKey, currency);
    }
  }

  /// The currencies the accounts are kept in, home first.
  List<String> get currencies {
    final kept = {for (final item in accounts) item.currency};
    final rest = [
      ...ledgerCurrencies.where(kept.contains),
      ...kept.where((it) => !ledgerCurrencies.contains(it)),
    ];
    return {homeCurrency, ...rest}.toList();
  }

  /// Whether there are accounts in two currencies, cash included. One foreign
  /// charge is not a second currency: it changes its own row and nothing else.
  bool get keepsManyCurrencies =>
      accounts.map((item) => item.currency).toSet().length > 1;

  /// Whether Home names every currency, or only the one that leads.
  bool get homeShowsAllCurrencies => uiViewPreference(_shownKey) != 'home';

  void setHomeShowsAllCurrencies(bool all) =>
      uiSetViewPreference(_shownKey, all ? 'all' : 'home');

  /// The currencies Home has to show, home first.
  List<String> get currenciesOnHome =>
      homeShowsAllCurrencies ? currencies : [homeCurrency];

  /// [currency], where it has to be said beside a figure: not the home one,
  /// which goes without saying.
  String? unlessHome(String currency) =>
      currency == homeCurrency ? null : currency;

  /// [money] written where the home currency goes without saying: bare in it,
  /// and named in any other.
  String wordsFor(
    MoneyViewData money, {
    bool signed = false,
    bool cents = true,
  }) => money.currency == homeCurrency
      ? formatAmount(money, signed: signed, cents: cents)
      : formatMoney(money, signed: signed, cents: cents);

  /// What the accounts keeping [currency] come to.
  CurrencyBalance balanceIn(String currency) {
    final kept = accounts.where((item) => item.currency == currency);
    int sum(bool everyday) => kept
        .where((item) => item.isIncluded == everyday)
        .fold(0, (sum, item) => sum + item.balance.minorUnits);
    final open = uiDebts.where(
      (item) => !item.isSettled && item.outstanding.currency == currency,
    );
    int owing(DebtKind kind) => open
        .where((item) => item.kind == kind)
        .fold(0, (sum, item) => sum + item.outstanding.minorUnits);
    // Money you are holding for somebody else sits in the bank looking
    // exactly like your own. It is the one thing a balance cannot tell you,
    // so it comes off the top -- a balance is not a permission to spend.
    // Only what landed in an everyday account. Somebody's funds paid
    // straight into savings were never part of this total, so subtracting
    // them from it showed the owner less of their own money than they had.
    final everyday = {
      for (final item in accounts)
        if (item.isIncluded) item.id,
    };
    final held = open
        .where(
          (item) =>
              item.isHeld &&
              (item.accountId == null || everyday.contains(item.accountId)),
        )
        .fold(0, (sum, item) => sum + item.outstanding.minorUnits);
    return (
      currency: currency,
      available: sum(true) - held,
      saved: sum(false),
      held: held,
      lent: owing(DebtKind.lent),
      owed: owing(DebtKind.borrowed),
    );
  }

  /// One set of totals for each currency, home first.
  List<CurrencyBalance> get balances => [
    for (final currency in currencies) balanceIn(currency),
  ];

  /// How the money on [entry] should be written.
  EntryMoney moneyOf(TransactionViewData entry) {
    final other = entry.other;
    final transfer = entry.kind == TransactionKind.transfer;
    if (entry.uncounted) {
      final asks =
          entry.asks ??
          accounts
              .where((item) => item.id == entry.accountId)
              .firstOrNull
              ?.currency ??
          homeCurrency;
      return (
        state: CostState.waiting,
        lead: entry.amount,
        beside: other,
        rate: null,
        asks: asks,
        accountId: transfer && entry.between?.to == asks
            ? entry.toAccountId
            : entry.accountId ?? entry.toAccountId,
      );
    }
    return (
      state: other == null ? CostState.counted : CostState.answered,
      lead: entry.amount,
      beside: other,
      rate: other == null ? null : rateWords(other, entry.amount),
      asks: null,
      accountId: null,
    );
  }

  /// Entries nobody has said the cost of, newest first, on one account or all.
  List<TransactionViewData> waitingEntries({String? accountId}) => [
    for (final item in transactions)
      if (item.uncounted &&
          (accountId == null ||
              (item.kind == TransactionKind.transfer
                  ? moneyOf(item).accountId == accountId
                  : item.accountId == accountId)))
        item,
  ];

  /// The same entries as questions for Review, but for those somebody has said
  /// they do not know the cost of.
  List<ReviewViewData> get waitingReviews {
    final waiting = waitingEntries();
    if (waiting.isEmpty) return const [];
    final unknown = _unknownCosts;
    return [
      for (final item in waiting)
        if (!unknown.contains(item.id)) _asking(item),
    ];
  }

  /// Answers Review with "I don't know yet": [id] is not asked about there
  /// again. It is still counted nowhere, and still says so where it stands.
  void leaveUncounted(String id) => uiSetViewPreference(
    _unknownKey,
    {
      // Only what is still waiting is worth remembering.
      for (final item in waitingEntries())
        if (item.id == id || _unknownCosts.contains(item.id)) item.id,
    }.join(','),
  );

  Set<String> get _unknownCosts =>
      (uiViewPreference(_unknownKey) ?? '').split(',').toSet();

  ReviewViewData _asking(TransactionViewData item) {
    final money = moneyOf(item);
    final name = accounts
        .where((it) => it.id == money.accountId)
        .firstOrNull
        ?.name;
    final charge = formatMoney(money.beside ?? money.lead.absolute);
    final arrived = item.between?.to == money.asks;
    final (ask, missing) = switch (item.kind) {
      TransactionKind.transfer when arrived => (
        'What arrived in\n${name ?? 'the account'}?',
        'what arrived in',
      ),
      TransactionKind.transfer => (
        'What left\n${name ?? 'the account'}?',
        'what left',
      ),
      TransactionKind.income => (
        'What did this\n$charge add?',
        'what it added to',
      ),
      TransactionKind.expense => (
        'What did this\n$charge cost?',
        'what it took from',
      ),
    };
    return ReviewViewData(
      id: item.id,
      reason: ReviewReason.unknownCost,
      title: ask,
      description:
          '${item.evidence.isEmpty ? 'Nobody has said' : 'The alert does not say'} '
          '$missing ${name ?? 'your account'}, so it is not counted yet.',
      transactions: [item],
    );
  }

  /// Entries [entry] could be made one with: the other half of the same money
  /// in another currency, nearest in time first. Offered, never assumed.
  List<TransactionViewData> joinableWith(TransactionViewData entry) {
    if (entry.isLoanMovement ||
        entry.other != null ||
        entry.uncounted ||
        entry.accountId == null ||
        entry.kind == TransactionKind.transfer) {
      return const [];
    }
    Duration apart(TransactionViewData item) =>
        item.occurredAt.difference(entry.occurredAt).abs();
    return transactions
        .where(
          (item) =>
              item.kind != TransactionKind.transfer &&
              item.kind != entry.kind &&
              item.accountId != null &&
              !item.isLoanMovement &&
              !item.uncounted &&
              item.other == null &&
              item.amount.currency != entry.amount.currency &&
              apart(item) <= const Duration(days: 35),
        )
        .toList()
      ..sort((a, b) => apart(a).compareTo(apart(b)));
  }

  /// What came in and went out across [items], one line for each currency
  /// anything moved in, home first. Moves between accounts are in neither.
  List<({String currency, int inMinor, int outMinor})> flowOf(
    Iterable<TransactionViewData> items,
  ) {
    final sums = <String, (int, int)>{};
    for (final item in items) {
      if (item.uncounted || item.kind == TransactionKind.transfer) continue;
      final (came, went) = sums[item.amount.currency] ?? (0, 0);
      final minor = item.amount.minorUnits.abs();
      sums[item.amount.currency] = item.kind == TransactionKind.income
          ? (came + minor, went)
          : (came, went + minor);
    }
    return [
      for (final currency in {homeCurrency, ...currencies, ...sums.keys})
        if (sums[currency] case (final came, final went))
          (currency: currency, inMinor: came, outMinor: went),
    ];
  }
}
