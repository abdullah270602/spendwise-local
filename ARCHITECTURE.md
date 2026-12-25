# SpendWise architecture

SpendWise is an Android-first, offline ledger. Its central invariant is:

> A raw event is evidence, not a financial transaction.

```text
Notifications / Manual entry     
                 |
                 v
             Raw events
                 |
                 v
        Deterministic parsing
                 |
                 v
         Financial evidence
                 |
                 v
           Reconciliation
                 |
                 v
      Canonical transactions
                 |
                 v
          Analytics and UI
```

A second invariant governs what the dashboard reports:

> What came in, minus everything that left, is the change in the spendable balance.

Spending is not the only way money leaves an account. A loan made, a borrowing repaid and a transfer into savings all reduce it without being spending, and a figure that ignores any of them drifts from the balances by exactly the amount ignored. `homeFigures` in `lib/features/dashboard/home_savings.dart` is the single assembly of those numbers, and it works every one of them out over one window — the window it resolves itself, from `HomePeriod` and the `now` it was given. Earnings and spending used to come from the controller's `dashboard` instead, which resolves a window of its own against the clock when its cache is filled and holds it until a reload; that made Home two windows, and it printed the mixture under one month's name whenever they differed. The shared rules in `lib/app/period_figures.dart` answer all of it now, and the category breakdown beneath the shape is asked for the same window through `categorySpendingIn` rather than taken from the dashboard's cache -- Home reads no dashboard at all.

Debts carry two orthogonal facts: `direction` (which way the money moved) and `held` (whether it was ever the user's). Their three combinations are `DebtKind.lent`, `borrowed` and `holding`. Held money is stored as a borrowing that was never the user's rather than as a third `direction` value, because widening that column's CHECK constraint requires rebuilding the `debts` table and `transactions.debt_id` cascades on delete. Held money is subtracted from available-to-spend, and both its legs are excluded from the dashboard flow.

Two smaller contracts hold the UI together. A Review rule carries a list of `ReviewAction`s rather than one action plus an optional second, because its answers need different things — an account, a direction, nothing — and one set of flags on the rule meant the question that most needed a third answer could not have one. And a stored view preference notifies when it changes: writing to the ledger without announcing it left screens already built showing the previous choice, which made a setting look as though it did nothing.

Two contracts govern how categories are drawn. A category's colour comes from `CategoryTones`, keyed to the ledger's own category order rather than to its position in the list being drawn, because that position moves whenever spending does and a category that changes colour between two months cannot be recognised across them. And `SpendingAnalytics` exposes two lists rather than one: `categories` is this period's spending and answers "where your money went", while `categoryChanges` spans both periods and can therefore include a category that was spent on last period and abandoned this one — which the first list cannot contain, and which is among the more useful things a comparison has to say.

Every figure above is derived from another figure, which is why one is not. `LedgerSnapshot.accountRunningBalances` walks the entries oldest-first from each account's opening balance and records what each account held after each entry that touched it, and the entry screen prints that either side of the amount. It is the only number in the app an owner can check from outside, against a bank statement, without trusting a sum SpendWise made — so it is built to reconcile by construction rather than by agreement: the last value for an account is `accountBalanceMinor` for that account, a test holds the two together, and the figure before is the figure after less what the entry did. The walk runs once per snapshot, not per row, because it is over every entry there is.

A loan is settled by attaching the entry that repaid it, not by recording an amount beside it. The ledger takes an entry out of the month by its `debt_id` and by nothing else, so a settlement with no entry attached — which is the right record for cash, since banknotes send no alert — leaves a bank repayment counted as income while the loan reads as closed. `settleDebt` therefore takes an optional transaction id, and every screen that can see a candidate offers it: the entry suggests the loan it looks like, the loan lists the entries that look like it, and Review asks per loan before it asks anything else. A loan is therefore a principal with a stack of settlements against it rather than a thing that is open or closed, and the entry screen draws it that way: principal, returned, still out, and the instalments that brought it. Those instalments are read back off the entries rather than out of `debt_settlements`, which no view model surfaces -- a settlement made from an entry carries that entry's whole amount, and the leg that opened a loan moves the opposite way to every payment into it, which is the same test the matcher applies. Only what was typed in as a bare amount has no entry, and `settledByHand` is what carries it. Matching is deliberately narrow and never acts alone — right direction, right currency, not before the loan existed, never more than is still out, and then either the counterparty's name in the narration or exactly the outstanding amount — because a loan the owner believes is closed is money they will never ask for again.

Cash is the one transfer the app asserts from a single alert rather than by pairing two. Every other transfer between the owner's accounts is inferred by matching a debit on one against a credit on the other; a wallet full of notes never sends a notification, so the opposing leg cannot exist and waiting for it would mean waiting forever. A withdrawal therefore becomes a transfer from the bank into a cash account, and the money is only spent when the owner says what it bought.

Two things guard that. The first is a routing stamp, `cash_routing_from`, written once and never moved: reconciliation rebuilds automatic transactions from stored evidence on every run, so without it the first run after this arrived would reach back through every withdrawal ever made and call the lot of it money still in a pocket. It cannot be the cash account's own creation time, because that account is made while reconciling the very withdrawal that calls for it. The second is that cash is excluded from `AccountRouter`: it has no source app and no account number, so a name match is the only way an alert could ever reach it, and an account called "Cash" otherwise captures the phrase "cash withdrawn" and swallows the withdrawal that was meant to leave the bank.

Nothing automatic ever moves money *out* of cash. Spending it, holding it for somebody, lending it — those are the owner's to record, because nothing observable happens when a banknote changes hands.

A third contract governs colour itself, and it is two choices rather than one. A `SpendWisePalette` is what the user picks; a `Ground` is what the brightness preference resolves — `graphite` in the dark, `paper` in the light. The ids are stored in people's ledgers and outlive any repaint of either. `SpendWiseColors` flattens the pair into the statics that widgets and painters read directly, because a screen that had to ask which ground it was on at every call site would be a worse app than one that is simply repainted. The stored palette is always its graphite form, since that is its identity and what the picker names; `SpendWiseColors.lit` is how a screen asks for the version actually being drawn. The paper twin is derived — cap lightness at 0.35 and lift saturation a quarter, which is the exporter's own `paperTone`, then darken until the tone clears 4.5:1 against paper — except Slate, which is hand-built, because every one of its tones is above that cap and so the cap is the end of the palette rather than a relight of it.

The floor in `SpendWiseColors.category()` that stops a long list fading out encodes "away from the ground", and it inverts when the ground does, so it belongs to the `Ground` and not to the widget that spends it. Two consequences follow for anything that draws. A `ThemeData` is only half of how the app is coloured, so building one applies its ground rather than trusting a caller to have done it. And every `CustomPainter` mixes in `GroundAware`: a painter compares the values it was handed, none of them was ever handed a colour, and five returned `false` outright — correct until the ground could move underneath one, at which point the form on Home goes on painting dark glaze onto a light ground and the app looks broken rather than re-themed.

The home-screen widget adds the only other place data leaves the ledger, and it is deliberately the narrowest boundary in the app. A widget runs in its own process at times the app is not alive, so it can never hold the SQLCipher key; instead the app *publishes* what the drawing needs — a flag, one or two ratios, and the current palette's colours — into plain unencrypted `SharedPreferences`, and the widget draws from that alone. Nothing that crosses is an amount, a balance or an account name: `HomeWidgetSnapshot`'s equality is defined so that a small month and a huge one with the same split compare equal, which is the proof that only the ratio survives the trip. The widget therefore shows the shape of a month and tells a stranger glancing at the phone nothing at all. The picture is drawn natively in Kotlin, because a widget resized or restored by Android has no live engine to render with. It is a ribbon where Home is stacks of coins: a day to go back to would need a figure per day to cross in the clear, and two ratios are all that may. The colours published to it are always the graphite palette, whichever ground the app itself is on: a widget sits on somebody's wallpaper rather than on either of ours, and the renderer answers that by outlining every shape with a two-tone keyline instead of by knowing what is behind it.

The pure-Dart domain layer owns exact minor-unit money, parser definitions, match scoring, and reversible reconciliation decisions. The data layer persists accounts, independent multi-source mappings, immutable evidence, categories, debts, decisions, and canonical transactions in SQLCipher. UI code consumes canonical state and never promotes an Android callback directly into the ledger.

The Android listener applies the explicit package allowlist before capture. It extracts public `StatusBarNotification`, content, messaging, action, ranking, channel, grouping, and lifecycle fields into a versioned snapshot. The snapshot is AES-GCM encrypted under Android Keystore before entering a bounded durable queue. Flutter uses peek, idempotent ledger commit, then acknowledgement, so process death can cause a safe replay but not silent loss.

The interface has one material and one motion vocabulary, and both live in one place. `lib/widgets/glaze_kit.dart` paints the disc that rows and small pictures use, and `lib/features/dashboard/coins/` the coins Home counts the month in; `lib/app/motion.dart` holds the durations, the curve and the only check for reduced motion. `monthTrail` turns the ledger into one evening per day for Home's coins, using the same `periodFigures` that prints the figure above it, so the last evening and the number cannot disagree; a test holds them together. Review is not a tab: the shell counts the decisions waiting and Home and the Ledger offer the way in only when there is one. `DESIGN.md` is the binding description of the look.
