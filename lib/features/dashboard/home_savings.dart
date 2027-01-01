import '../../core/now.dart';
import '../../app/currencies.dart';
import '../../app/period_figures.dart';
import '../shell/spendwise_view_model.dart';

/// How saving appears on Home, if at all.
///
/// This used to be one list of seven, and it conflated two unrelated
/// decisions. Five of them changed the figure Home reports; two of them
/// changed nothing about it and simply added a line underneath. Reading a
/// single list you had to work out which was which from the wording, and
/// picking one meant giving up the other for no reason.
///
/// So it is two choices now. [HomeSavingsStyle] decides whether saving comes
/// out of the number and whether the shape draws it. [HomeSavingsExtra] adds
/// a line beneath, and composes freely with any of them.
enum HomeSavingsStyle {
  /// Home stays a picture of money you can spend, with saving left out of it.
  off(
    id: 'off',
    title: "Don't count savings",
    detail: 'Saving changes nothing about the figure.',
  ),

  /// Saving is taken out of the figure and off the stack of what is left. Its
  /// coins stand to one side without an amount, so the picture still adds up.
  available(
    id: 'available',
    title: 'Only what I can spend',
    detail:
        'Saving comes out of the figure. Its coins stand to one side, without '
        'an amount.',
  ),

  /// What came in stands in three places, each with its amount.
  siblings(
    id: 'siblings',
    title: 'Saving counted on its own',
    detail: 'Out of the figure, and named beside what came in and what left.',
  ),

  /// Kept keeps its meaning; the saved coins are marked inside it.
  divided(
    id: 'divided',
    title: 'Marked inside what is still yours',
    detail:
        'The figure keeps it. Its coins are a colour of their own in what is '
        'left.',
  );

  const HomeSavingsStyle({
    required this.id,
    required this.title,
    required this.detail,
  });

  final String id;
  final String title;
  final String detail;

  /// Whether the shape itself has to draw the saved portion.
  bool get changesTheShape => this == siblings || this == divided;

  /// Whether saving is counted out of the headline figure, which is what
  /// turns "still yours" into "available".
  bool get setsSavingAside => this == available || this == siblings;

  /// Whether the saved amount is named beside the headline. Taking it out
  /// without naming it is a deliberate option, not an oversight.
  bool get namesTheSaving => this == siblings;

  /// The default is [available]: Home's one job is to say what is left, and
  /// money deliberately put away is not left.
  ///
  /// `balance` and `moved` were values here before the split. They never
  /// touched the figure, so anything stored under those names resolves to
  /// [off] and is picked up by [HomeSavingsExtra] instead.
  static HomeSavingsStyle fromId(String? id) {
    for (final style in values) {
      if (style.id == id) return style;
    }
    // A second way of drawing the same thing, folded into the first.
    if (id == 'seam') return divided;
    if (id == 'balance' || id == 'moved') return off;
    return available;
  }
}

/// A line beneath the shape, reporting something the figure does not.
///
/// These are additions, not alternatives. Neither changes the headline or the
/// coins, which is exactly why they were the wrong thing to have been
/// choosing *between* alongside the five that do.
enum HomeSavingsExtra {
  none(id: 'none', title: 'Nothing', detail: 'No extra line.'),

  /// The total sitting in savings accounts. This is what the original on/off
  /// switch drew.
  balance(
    id: 'balance',
    title: 'What I have set aside',
    detail: 'The total in your savings accounts. A balance, not a movement.',
  ),

  /// The same band, reporting movement over the window instead of a balance.
  moved(
    id: 'moved',
    title: 'What I put away',
    detail: 'Money moved into savings over the time Home covers.',
  );

  const HomeSavingsExtra({
    required this.id,
    required this.title,
    required this.detail,
  });

  final String id;
  final String title;
  final String detail;

  /// Resolves the stored choice, inheriting from the single setting these
  /// were split out of when this one has never been set.
  static HomeSavingsExtra resolve(
    String? extraId,
    String? styleId, {
    required bool legacyOn,
  }) {
    for (final extra in values) {
      if (extra.id == extraId) return extra;
    }
    if (extraId != null) return none;
    if (styleId == 'balance') return balance;
    if (styleId == 'moved') return moved;
    // Before any of this was a choice it was a switch, and the switch drew a
    // balance. Anyone who had it on keeps seeing what they already had.
    if (styleId == null && legacyOn) return balance;
    return none;
  }
}

/// What was moved into savings over [from]..[to].
///
/// Net, because moving money out of a savings account during the period is the
/// opposite of putting it away, and reporting only the inflow would let a
/// person who emptied their savings still be told they saved.
///
/// Clamped at zero for display: the shape divides money that *arrived*, and a
/// negative branch has no meaning there. The band styles report the signed
/// figure, which is why they take it from here rather than re-deriving it.
int savedInWindow({
  required Iterable<TransactionViewData> transactions,
  required Set<String> savingsAccountIds,
  required DateTime from,
  required DateTime to,
  required String currency,
}) {
  if (savingsAccountIds.isEmpty) return 0;
  var net = 0;
  for (final item in transactions) {
    final local = item.occurredAt.toLocal();
    if (local.isBefore(from) || !local.isBefore(to)) continue;
    final between = item.between;
    if (between == null && !item.countsIn(currency)) continue;
    final amount = item.figureIn(currency)?.minorUnits.abs();
    if (amount == null) continue;
    switch (item.kind) {
      case TransactionKind.transfer:
        // A transfer's `accountId` is the leg it left from; `toAccountId` is
        // where it landed. A transfer between two savings accounts therefore
        // cancels itself out, which is right -- nothing new was put away.
        // Between two currencies only one side is this one's.
        if (savingsAccountIds.contains(item.toAccountId) &&
            (between == null || between.to == currency)) {
          net += amount;
        }
        if (savingsAccountIds.contains(item.accountId) &&
            (between == null || between.from == currency)) {
          net -= amount;
        }
      case TransactionKind.income:
        if (savingsAccountIds.contains(item.accountId)) net += amount;
      case TransactionKind.expense:
        if (savingsAccountIds.contains(item.accountId)) net -= amount;
    }
  }
  return net;
}

/// Money that left the spendable accounts over [from]..[to] for reasons that
/// are not spending: lending it out, and handing back something borrowed.
///
/// [heldDebtIds] names debts that were never the user's money. Both legs of
/// those are skipped here and in [debtInflowInWindow], because money that only
/// passed through never belonged to the picture Home draws. Counting it would
/// show a windfall in the period it arrived and a loss in the period it left,
/// and neither ever happened to the user.
///
/// Home's headline used to be `received - spent`, which quietly assumes
/// spending is the only way money leaves. It is not, and when it is not the
/// figure drifts from reality by exactly the amount ignored — far enough that
/// Home and Accounts cannot be reconciled by hand.
///
/// Both directions are expenses carrying a debt: lending money out, and
/// paying money back. Both leave the account, and neither is spending.
int debtOutflowInWindow({
  required Iterable<TransactionViewData> transactions,
  required DateTime from,
  required DateTime to,
  required String currency,
  Set<String> heldDebtIds = const {},
}) {
  var total = 0;
  for (final item in transactions) {
    if (!item.countsIn(currency) || item.debtId == null) continue;
    if (heldDebtIds.contains(item.debtId)) continue;
    if (item.kind != TransactionKind.expense) continue;
    final local = item.occurredAt.toLocal();
    if (local.isBefore(from) || !local.isBefore(to)) continue;
    total += item.amount.minorUnits.abs();
  }
  return total;
}

/// Money that arrived in the spendable accounts over [from]..[to] for reasons
/// that are not income: a loan being repaid to you, and money handed to you to
/// pass on.
///
/// The mirror of [debtOutflowInWindow], and the half that was missing. Home
/// excludes debt-linked movement from income so a repayment is not mistaken
/// for earnings -- correct, but it was then counted nowhere at all, while the
/// matching outflow *was* counted. Money leaving moved the headline and the
/// same money arriving did not, so the two sides no longer met: a repayment
/// left the headline flat while the balance rose, and money passed straight
/// through showed as a loss the accounts never took.
///
/// It belongs in "what came in" rather than beside it. The figure it feeds is
/// the change in the spendable balance, and this money genuinely arrived; what
/// it is not is *earnings*, which is a different question that income answers.
int debtInflowInWindow({
  required Iterable<TransactionViewData> transactions,
  required DateTime from,
  required DateTime to,
  required String currency,
  Set<String> heldDebtIds = const {},
}) {
  var total = 0;
  for (final item in transactions) {
    if (!item.countsIn(currency) || item.debtId == null) continue;
    if (heldDebtIds.contains(item.debtId)) continue;
    if (item.kind != TransactionKind.income) continue;
    final local = item.occurredAt.toLocal();
    if (local.isBefore(from) || !local.isBefore(to)) continue;
    total += item.amount.minorUnits.abs();
  }
  return total;
}

/// Everything Home needs to draw itself.
///
/// One function, so the settings previews cannot drift from Home. They used
/// to each assemble the figures separately -- Home from the dashboard, the
/// savings preview from the same numbers minus a term, the period screen
/// straight from the ledger -- and three implementations of one sum is three
/// chances for a picture to disagree with the thing it is a picture of.
///
/// Every figure here is worked out over one window, the one [homeFigures]
/// resolves. Earnings and spending used to be taken from the controller's
/// `dashboard` instead, which resolves a window of its own against the clock
/// at the moment its cache is filled. Two windows meant two answers: with the
/// app open across midnight on the 1st, Home printed the old month's earnings
/// under the new month's label, and every preview that passes an explicit
/// `now` was reading somebody else's month.
class HomeFigures {
  const HomeFigures({
    required this.received,
    required this.spent,
    required this.kept,
    required this.saved,
    required this.held,
    required this.from,
    required this.to,
    required this.currency,
    this.exchanged = 0,
  });

  /// Everything that arrived: earnings, plus debt money that genuinely landed
  /// in the account without being earnings.
  final int received;
  final int spent;

  /// What is left once everything that left has left.
  final int kept;

  /// Net movement into savings accounts over the window.
  final int saved;

  /// The balance held in savings accounts right now. A stock, not a flow,
  /// which is why it is reported separately and never enters the shape.
  final int held;

  final DateTime from;
  final DateTime to;

  /// The one currency every figure here is in.
  final String currency;

  /// Net into another currency of the owner's own: not spending, and already
  /// off [kept]. Below zero when more arrived than left.
  final int exchanged;
}

/// The savings accounts kept in [currency].
Set<String> savingsIn(SpendWiseViewModel viewModel, String currency) => {
  for (final account in viewModel.accounts)
    if (!account.isIncluded && account.currency == currency) account.id,
};

/// Home's figures in one [currency], the home one unless another is asked for.
HomeFigures homeFigures(
  SpendWiseViewModel viewModel, {
  DateTime? now,
  String? currency,
}) {
  final counted = currency ?? viewModel.homeCurrency;
  final (from, to) = viewModel.uiHomePeriod.resolve(now ?? clockNow());
  final heldDebtIds = {
    for (final debt in viewModel.uiDebts)
      if (debt.isHeld) debt.id,
  };

  // One window governs all of it. The shared rules -- earnings, spending,
  // loan money netted and held money dropped -- live in one place, so the
  // report and Home cannot disagree about the words they both print, and
  // every figure Home shows is measured over the stretch of time Home names.
  final figures = periodFigures(
    transactions: viewModel.transactions,
    from: from,
    to: to,
    currency: counted,
    heldDebtIds: heldDebtIds,
  );

  return HomeFigures(
    received: figures.received,
    spent: figures.spent,
    kept: figures.kept,
    exchanged: figures.exchanged,
    currency: counted,
    saved: savedInWindow(
      transactions: viewModel.transactions,
      savingsAccountIds: savingsIn(viewModel, counted),
      from: from,
      to: to,
      currency: counted,
    ),
    held: viewModel.balanceIn(counted).saved,
    from: from,
    to: to,
  );
}
