# Architecture

SpendWise is an offline Android ledger. It reads the alerts your bank already sends, works out what each one means, and keeps the result on the phone.

- [From an alert to an entry](#from-an-alert-to-an-entry)
- [How the code is layered](#how-the-code-is-layered)
- [Capturing alerts](#capturing-alerts)
- [The numbers](#the-numbers)
- [Loans and held money](#loans-and-held-money)
- [Backup](#backup)
- [Cash](#cash)
- [Subscriptions](#subscriptions)
- [The interface](#the-interface)
- [The home screen widget](#the-home-screen-widget)

## From an alert to an entry

> A raw event is evidence, not a financial transaction.

That is the rule everything else follows. A bank can send two alerts for one payment, repeat an alert, or send one that isn't about money at all. So an alert never becomes an entry directly.

<img src="assets/diagrams/alert-path.svg" alt="An alert from a picked app goes into an encrypted queue, then becomes a raw event, evidence, a reconciled transaction and finally something on screen. Entries typed by hand go straight to a transaction. Answers given in Review go back into reconciliation.">

| Step | What it holds | Where |
|---|---|---|
| Raw event | The alert as it arrived. Its text is never edited. | `raw_observations` |
| Evidence | What parsing read: amount, direction, payee, account. | `financial_evidence` |
| Reconciliation | Which pieces of evidence describe the same payment. | `lib/domain/reconciliation` |
| Transaction | The one entry you see. | `transactions` |

Reconciliation runs again from the stored evidence, so a better parser can improve old entries. Anything the owner has confirmed or typed is locked and stays as they left it. An entry typed by hand is already a fact, so it skips the first three steps.

## How the code is layered

<img src="assets/diagrams/code-layers.svg" alt="Screens talk to a controller. The controller uses the ledger and the Android bridges. The ledger relies on the domain rules. The bridges talk to the Kotlin notification listener and home screen widget.">

| Folder | Job |
|---|---|
| `lib/domain` | Exact money in minor units, parsing, matching, account routing, categories, subscriptions. No Flutter, storage or Android. |
| `lib/data` | The SQLCipher ledger, its backup, the check against the bank, and the exporter. |
| `lib/platform` | The bridges to Kotlin: notifications, the widget, saving a file, the reminder, and what other apps send. |
| `lib/app` | The controller, the theme, and the rules shared by more than one screen. |
| `lib/features`, `lib/widgets` | The screens and what they are drawn with. |
| `lib/security` | The app lock. |
| `lib/core` | Small shared pieces: money, currency, company icons. |

Screens read through the view model in `lib/features/shell/spendwise_view_model.dart`, which the controller implements. An Android callback never writes to the ledger by itself.

## Capturing alerts

The listener checks the list of apps the owner picked before it reads what a notification says. What it keeps is a versioned snapshot, encrypted with AES-GCM under an Android Keystore key and placed in a queue that holds up to 1,000.

Flutter reads the queue, commits to the ledger, and only then tells the queue to let go. If the app dies in between, the alert is read again and recognised as one the ledger already has. An alert can be replayed, but not silently lost.

Whether alerts can arrive is asked of the running listener, not read from a stored flag (`CaptureHealthSource`). The foot of Home says when the last one came, and warns only when access is missing, no app is chosen or the connection is really cut. A quiet week is not a warning.

**Text from other apps** arrives through `IncomingActivity`, which draws nothing, keeps the text in memory and brings the one running app forward. It is read by the same parsers and fills in the Add sheet. Taking it lets go of it, so it can't open twice.

## The numbers

> What came in, minus everything that left, is the change in the spendable balance.

Spending is not the only way money leaves. A loan made, a borrowing repaid and a transfer into savings all lower the balance without being spending. A figure that leaves one out drifts from the balances by exactly that amount.

**One window.** `homeFigures` in `lib/features/dashboard/home_savings.dart` works out every number on Home over a single stretch of time, using the shared rules in `lib/app/period_figures.dart`. The categories below it are asked for that same window through `categorySpendingIn`. Home doesn't use the dashboard's cached figures, because those resolve a window of their own and the two can disagree.

**One number you can check.** `LedgerSnapshot.accountRunningBalances` walks the entries from each account's opening balance and records what the account held after each one. The entry screen prints it either side of the amount. It can be checked against a bank statement without trusting anything SpendWise added up. Its last value for an account is that account's balance, and a test holds the two together.

**The bank's own figure.** An alert that plainly states the balance has it kept (`stated_balance_minor` on `event_candidates`), and `lib/data/bank_check.dart` holds the account against it. A gap is mentioned only when the next alert still disagrees by the same amount and nothing in the ledger explains it: an entry waiting for an answer, a fee the alert names, an alert that couldn't be read. Cards are left out, because their figure can mean credit left or money owed. Alerts read before `0.12.0` have no stored balance, so the check begins with new ones.

**Two category lists.** `SpendingAnalytics.categories` is this period's spending. `categoryChanges` covers both periods, so it can include something bought last month and not at all this month.

## Currencies

> Two currencies are never added together, and nothing is ever converted.

An account keeps one currency: PKR, USD or SAR. Every total is asked for in one of them. The home currency leads, and `lib/app/currencies.dart` answers what each screen needs to know about the rest.

**An entry can hold two figures.** `amount` is what the account moved by. `other` is the same money in a second currency: what was charged, or what arrived at the far end of a move. A balance takes whichever is in the account's own currency (`amountIn`). With neither, the entry is *waiting*: it is in no balance and no total. It says so on its row and its account, and Review asks about it; Home does not mention it.

**Only the owner says what something cost.** `priceTransaction` writes the figure and locks the entry, so a repeated alert cannot undo it. `previewCost` first looks for the two ways that would count the money twice: a later balance correction that already holds it, and the bank's own entry for the same amount. A rate is only ever read back from two given figures.

**Turning one currency into another is neither spending nor income.** It has its own term, so the sum above holds in each currency separately:

> came in − spent − loans − exchanged − saved = the change in what can be spent

A move with one side unknown already counts on the side that is known.

**The home currency is written down once.** `view_home_currency` is what the owner chose, or the currency of their oldest account at the first opening after the upgrade. If it were worked out each time, putting that account away would change which entries count.

**Changing an account's currency relabels it.** It is allowed only when every entry on the account already has a figure in the new one.

**One currency at a time on screen.** Home, Ledger, Insights and Accounts each hold which one they are showing. In the Ledger it chooses what is added up and never what is listed: every row stays, and one outside the sums has a grey figure. It is not saved, so they open on home, or on everything in the wallet's case. All of it appears only when accounts keep two currencies (`keepsManyCurrencies`); one foreign charge doesn't count. With one, Home, Insights and Accounts draw what they drew before, and `test/one_currency_looks_as_it_did_test.dart` holds them to a recording of it, less the lines since taken out for everybody. Never record that fixture again to make a change pass.

**A figure never counts from one currency to another.** No amount of one is on the way to an amount of the other. Figures crossfade (`Turning` in `lib/widgets/currency_kit.dart`); only things with no currency of their own, the coins, the columns and the pill, travel.

**The report has a section for each.** `ReportData.gather(ownEntries: true)` lists what moved that currency's accounts, and its side of an exchange. The home screen widget stays on the home currency.

## Loans and held money

A debt records two separate facts: which way the money moved (`direction`), and whether it was ever the owner's (`held`).

| Kind | What it means | Effect |
|---|---|---|
| `lent` | Theirs to return | Not counted as spending |
| `borrowed` | Yours to return | Not counted as income |
| `holding` | Never yours | Taken off what is available to spend |

Held money is stored as a borrowing with a flag, not as a third direction. A third value would mean rebuilding the `debts` table, and dropping the old one would delete every settlement and unlink every entry that points at it.

**A loan is settled in its own currency.** A dollar loan repaid in rupees has no figure to settle it with, so the owner says how much of it that covered.

**A loan is settled by attaching the entry that repaid it.** An entry leaves the month because of its `debt_id` and nothing else, so a loan closed without one would leave the repayment counted as income. Cash is the exception: it sends no alert, so an amount can be typed in alone.

**Matches are suggested, never made.** A candidate has to go the right way, in the right currency, after the loan began, for no more than is still owed. It must also either name the person or be exactly the amount outstanding. A loan the owner wrongly believes is closed is money they will never ask for again.

**A running total is a loan that amounts have been joined to.** There is no new table: once any row of `debt_settlements` says which way it went (`went_out`), the loan is a total, and both sides are added up from its rows each time. It can cross zero and turn from money owed to the owner into money they owe, which is what a committee does. A joined entry leaves spending and income like any other loan entry. Loans stay apart until the owner joins them, and held money can't be joined.

**What happened on a loan is read, not stored.** `LocalLedger.debtMoves` lists the amount it began with and everything since, each on the date of its entry, from the same query the totals are added up from, so the list always comes to what is left. `loanMessage` turns it into text for the other person and takes nothing else: no account, no bank and no note.

Changing an entry's date also moves the opening date of a loan it opened.

## Backup

A backup is the ledger itself, copied by `sqlcipher_export` under a key made from the owner's password (`lib/data/ledger_backup.dart`). Nothing lists the tables, so a new one travels by itself. The app lock's settings are taken out. The written file is opened and counted again before anything says it was saved.

Restoring builds the new ledger beside the old one, migrates and checks it there, and puts it in place with one rename. If the app dies on the way, the phone has one ledger or the other, whole. It is refused while there is any entry or loan. `LocalLedger.book` is a different object afterwards, which is how anything remembered from the old ledger knows not to write into the new one.

`ledgerSchemaVersion` has to rise with every change to the tables, or an older app won't know that it can't read a newer backup. A new built-in category is a row and not a table, so it doesn't raise it. One the owner had already made under that name is moved onto the fixed id by `_seedCategories`, at every start.

## Cash

Other transfers are found by pairing a debit on one account with a credit on another. Notes in a pocket never send the second alert, so a withdrawal becomes a transfer into Cash on its own.

- **One pocket for each currency.** Notes drawn from a dollar account go into USD Cash, which is made the first time it is needed.
- **Only from now on.** `cash_routing_from` is stamped once and never moved. Without it, reconciling again would turn every withdrawal ever made into money still in a pocket.
- **No alert can land in Cash.** It is left out of `AccountRouter`. Otherwise an account named "Cash" would match "cash withdrawn" and swallow the withdrawal.
- **Nothing automatic takes money out.** Spending, lending or holding cash is for the owner to record.

## Subscriptions

Subscriptions are found, not stored. `findSubscriptions` in `lib/domain/subscriptions` is a pure function: payments, today's date and the owner's answers go in, and a list comes out. There is no table to migrate and nothing to go stale.

1. `readPayee` separates who took the money from what it was for. If the name says too little, it reads the merchant in the original alert, but never over a name the owner typed.
2. Payments to one payee are joined into chains a week, a month or a year apart. There is room for short months, late charges, price rises, trials, plan changes and one missed alert.
3. A payment charged in another currency is followed by what was charged. What it cost moves with the rate, and a steady USD 20 would never settle.
4. Each chain is weighed against everything else that payee was paid. Top-ups, food and family are left out, and an unknown payee needs three regular payments.

It leans towards missing one, because a wrong entry costs more trust than an absent one. `sure: false` marks what the screen should ask about. Answers are kept as JSON in the view preference `subscription_answers`.

One the owner pays themselves (`byHand`) is read differently. It is told by a last payment that was sent and not taken, or by the owner, kept in `subscription_by_hand`. Such a one can have a reminder, off until it is switched on. The app hands Android the whole list of coming days whenever it changes, and `Reminders.kt` is the only code that notifies. Once they have said it is a subscription, all its payments count however late they came, and the next is due one cycle after the last.

## The interface

[DESIGN.md](DESIGN.md) is the binding description of the look. These are the parts the code depends on.

**Colour is two choices.** A `SpendWisePalette` is picked by the owner, and a `Ground` follows light or dark: `graphite` or `paper`. Their ids are stored on people's phones, so they outlive any repaint. `SpendWiseColors` joins the two for widgets and painters. A light tone keeps the hue and strength of its dark one and is darkened to 4.6:1 against paper; Slate is drawn by hand.

**Every painter has to notice the ground change.** Each `CustomPainter` mixes in `GroundAware`. A painter only compares what it was given, and none is given a colour, so without this a picture stays dark on a light screen.

**A category keeps its colour.** `CategoryTones` follows the ledger's own order, not a category's place in the list on screen, which moves whenever spending does. Dev, Gaming, Gym, Family and Fines became built in later and sort among the owner's own, so no other colour moved.

**Entries are filed from a list in one place.** `askAndFile` (`lib/features/transactions/filing.dart`) asks and files, for one held row or for many; `fileAtOnce`, beside it, files where a held finger slid to, by the same rule for new entries. `fileTransactions` changes the category and nothing else, leaves out loans, moves and corrections, and hands back an undo that restores the rows, rules and counts it touched unless they have changed again since. `Choosing` is kept by the shell, because a tab's state goes when the tab is left.

**A category's page on Insights files only what it shows.** `CategoryEntriesScreen` gathers entries by `payeeOf`: the company's mark, or the name a filing rule is kept under. Its figure is the sum of its lines.

**One place for motion.** `lib/app/motion.dart` holds the durations, the curve and the check for reduced motion.

**Home's coins and its figure can't disagree.** `monthTrail` builds one evening per day with the same `periodFigures` that prints the number above, and a test holds them together.

**Tabs are one `PageView`.** Only what is on screen is built, and the bar draws itself from where the finger has the page. Pictures read by dragging use `lib/widgets/steady_drag.dart`, which leaves a quick swipe to the page.

**Review isn't a tab.** Home and the Ledger show the way in only while something is waiting. A Review question carries a list of `ReviewAction`s, because its answers need different things: an account, a direction, or nothing.

**A saved preference announces itself.** Writing one without notifying would leave open screens showing the old choice. The exception is `keepQuietly`, for what no open screen is drawn from: whether a wallet is closed, and how Home last stood (`view_home_stood_<CUR>`), which lets Home open as it was left and show what has happened since. Neither is kept for a ledger other than the one it was seen in.

**An entry flies between its row and its page.** A row that opens one is an `EntrySeat`, and its icon, name and amount are `EntryPart`s, found by the entry's id. Open an entry with `openEntry`, never with a route of its own. Deleting writes at once and tells the screens when the page has closed.

**The app lock wraps the navigator,** not the first page, so a page or a sheet that was open is behind it too.

**Colours change under a picture.** `OneMovement` sits above `MaterialApp`, draws the whole tree again when the ground or palette changes, and fades a picture of the old screen over it. The theme itself doesn't animate.

## The home screen widget

The widget runs in its own process, often while SpendWise is closed, so it can never hold the ledger's key. The app publishes only what the drawing needs into plain `SharedPreferences`: whether there is anything to show, up to two ratios, and the colours.

No amount, balance or account name crosses. `HomeWidgetSnapshot` treats a small month and a huge one with the same split as equal, which shows that only the ratio survives. That is also why the widget is a ribbon and not Home's coins: going back through the days would need a figure for each one, stored unencrypted.

See [SECURITY.md](SECURITY.md) for everything that can enter or leave.
