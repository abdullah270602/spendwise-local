# SpendWise project handoff

Last updated: 2027-01-01

## Current release

- Version: `0.13.0+64`
- Android package: `com.spendwise.app` — keep this stable so upgrades retain data.
- Public repository: <https://github.com/abdullah270602/spendwise-local>
- Latest release: <https://github.com/abdullah270602/spendwise-local/releases/tag/v0.13.0> — the tag and the code are the same commit.
- Shipped APK is the optimized split-per-ABI release build, not a Flutter debug
  build. Build with `flutter build apk --release --split-per-abi`; a plain
  `--release` writes only the universal APK and leaves the per-ABI files from
  the *previous* build sitting in the output directory, which is an easy way to
  install a stale binary and believe it is current. Check the APK's mtime
  against the commit before installing.
- Split-per-ABI adds 2000 to the version code for arm64: `50` becomes `2050`
  (and 1000 for armeabi-v7a: `1050`).
- Release assets are named `SpendWise-arm64-v8a.apk` and
  `SpendWise-armeabi-v7a.apk`, with no version in the filename, so that
  `README.md` can link at `releases/latest/download/<name>`. `AGENTS.md` has
  the rule and the reason; do not reintroduce a versioned asset name.
- The owner's Pixel 9 is upgraded in place from the same APK as the release,
  with `adb install -r`.

## On a branch, not released

- Insights reads any month or any two dates (`AnalyticsResolution.dates` with a
  `DateSpan`). Up to 62 days are drawn as days and anything longer as months. A
  month is measured against the month before it, other dates against as many
  days before them. Picked dates are not remembered. The arrows are
  `stepPeriod`.
  The period is asked for in one sheet that closes on a tap; its months, a
  year at a time (`MonthGrid`), are the Ledger's month picker too.
- Tests that need a day of their own set `debugNow` (`lib/core/now.dart`).
  Entries dated "two days ago" are last month's when a month begins.
- A loan lists what happened on it and can be shared as text. Nothing new is
  stored: no table or column changed.

## Several currencies, since `0.11.0`

Accounts can keep PKR, USD or SAR;
`ARCHITECTURE.md` has the rules. The ledger gains two nullable columns,
`transactions.other_amount_minor` and `other_currency`, and no existing row is
rewritten. `test/an_upgrade_leaves_every_row_alone_test.dart` opens a ledger
with the exact `0.10.3` schema, twice and half migrated, and compares every
column. `test/no_currency_leaks_into_another_test.dart` compares every total
in one currency with the same ledger holding only that one: **add any new
total to it.** Undo for a cost or a join lasts as long as the message that
offers it; nothing is stored to undo it later.

Two switches decide what a screen shows: `keepsManyCurrencies` (accounts in two
currencies) and the owner's `home_currencies` preference. A ledger in one
currency must look as it always did: `test/one_currency_looks_as_it_did_test.dart`
holds Home, Accounts and Insights to a recording made before this work, and
`test/one_currency_sees_todays_app_test.dart` does so for the rest.

Then Home and the Ledger were cleared for every currency alike, on the owner's
word. Home lost its lines for what is waiting, exchanged and moved between own
accounts. The Ledger no longer repeats the balance: it has In and Out in one
currency, and a day has a total only when it adds two or more. Both recordings
were changed for that and nothing else.

Onboarding asks which currency leads; its word budget is still held by
`test/onboarding_test.dart`.

## What `0.12.0` added

The owner chose 23 ideas from a report. `ARCHITECTURE.md` and `DESIGN.md`
describe them; these are the parts that need care later.

- **Three nullable columns:** `event_candidates.stated_balance_minor` and
  `stated_balance_currency`, and `debt_settlements.went_out`. No existing row is
  rewritten. `test/an_upgrade_leaves_every_row_alone_test.dart` opens a ledger
  with the exact `0.11.1` schema (`test/fixtures/schema_0_11_1.sql`).
- **`user_version` is now read,** so raise `ledgerSchemaVersion` with every
  change to the tables. A backup from a newer app is refused by it.
- **The JSON export is not a backup** and nothing may call it one again. It
  leaves out loans, learned shops and settings, and cannot be loaded.
- **The reminder learns of a payment only when the app is opened,** and a list
  of three due days is handed over at a time.
- `tool/shots.dart` draws the movements frame by frame: `entry-flight`,
  `ledger-moves`, `ledger-deletes` and `home-reopens`.

## What `0.13.0` added

Filing from a list, one entry or many. `ARCHITECTURE.md` and `DESIGN.md` describe
it; these are the parts that need care later.

- **Five categories the owner had made are built in:** Dev, Gaming, Gym, Family
  and Fines. At every start one made by hand under the same name is taken in,
  with its entries, rules and counts, in one step.
  `test/an_owners_categories_become_built_in_test.dart` holds it. No table
  changed, so `ledgerSchemaVersion` did not.
- **"Subscriptions & digital services" is "Digital services".** The id is still
  `subscriptions`; the name is the constant `digitalServices`.
- **The wheel files when the category lands,** half a second after the finger
  lifts, and at once if the row goes first. Undo lasts as long as its message.
- **What the wheel offers is worked out once a day,** so that filing one entry
  does not move the next under the thumb.
- `tool/shots.dart` draws it: `ledger-wheel`, and `ledger-landing` frame by frame.

## Known reliability issues

**The phone and the test suite ran different parsers — fixed at `0.9.41`.**
The registry was built `ORDER BY is_builtin, id`, so the device tried the
shaped rules alphabetically and reached `pk.ibft`, the most specific reader,
**last**. Tests build a registry straight from `pakistanParserDefinitions`,
which is ordered by specificity, so they tried it **first**. A test of a
shaped rule therefore proved nothing about the device, and a wrong-direction
bug lived on a real ledger with a green suite. The getter now sorts built-ins
by their index in the shipped list. **When adding a shaped rule, test it in
both orders** — `test/a_wallet_receipt_is_not_a_payment_test.dart` shows how.

**A diagnostic that was a constant — fixed at `0.9.41`.**
`evidenceForTransaction` hard-coded `parserId: 'pakistan.generic.notification'`
and a fixed reason code on every row, for every source, while the real values
sat unused in `event_candidates`. An export showing all 191 captures read by
one parser id is damning evidence of a stale definition; the evidence was
fabricated by the line that printed it, and it cost a full investigation and
a commit built on a wrong premise. **Check `Settings -> Reading accuracy`,
which reads the real column, before trusting a parser id from an export.**

**Repair passes are one-shot and gated on a key.** `refresh_stored_evidence_*`
and `clean_payee_names_*` only ever run once. A reader fix that does not bump
them reaches new alerts only, and the owner sees nothing change. Bump both,
and the `version` on any `ParserDefinition` whose `rules_json` changed —
`_seedBuiltinParserDefinitions` skips an id whose stored version is `>=` the
shipped one.


**A retired built-in parser definition outlives its release — fixed at
`0.9.40`.** `parser_definitions` is re-seeded only when the shipped code
carries a *newer version of the same id*. A built-in that was **replaced**
rather than revised has an id the code no longer mentions, so the re-seed
never reached it and it stayed in the table, enabled, forever. The Pixel was
still reading every alert with `pakistan.generic.notification`, from a build
months old — all 191 captures recorded that parser id — so every parser
improvement since had looked, from the outside, like it simply had not
worked. Definitions are tried in order and the first matching rule wins.
Built-ins the shipped set does not name are now dropped on open; definitions
the owner wrote are never touched. **If a parser fix seems to do nothing on a
real device, check the recorded `parserId` on the evidence before touching
the parser.**

**Capture silently stopping — root-caused.** Symptom: accounts update but
nothing reaches the Ledger, with `outcome=SKIPPED (not configured)` and
`drain peeked 0` in logcat. Capture is gated natively by
`sourceStore.isConfigured(pkg)` in `SpendWiseNotificationListenerService.kt`,
and that list is written *only* by `setNotificationSources` / `setSourceEnabled`
from Settings → Notification sources. Anything that clears it — including
`NotificationBridge().clear()` — silently disables all capture, and sources do
**not** re-attach themselves. Recovery is re-enabling the apps in Settings →
Notification sources. Never call `clear()` against a real install.

**Historic (fixed at `0.9.6`):** manual "scan tray" froze the app because
`scanCurrentTray()` blocked on the main thread.

Detail on that fix: `SpendWiseNotificationListenerService.scanCurrentTray()`
blocked with `writer.submit(...).get(15, TimeUnit.SECONDS)`, and that call ran
directly on Android's main thread because the `com.spendwise.app/notifications`
`MethodChannel` had no background `TaskQueue`. `MainActivity.kt` now creates
the channel with `BinaryMessenger.makeBackgroundTaskQueue()`, which also moves
`listNotificationSources()`'s per-app icon rendering off the main thread —
that heavy call ran during startup via `_refreshPlatform()` and was a second
contributor to the cold-start freeze. `SpendWiseController._drainNotificationQueue()`
also now yields every 25 events so a large backlog (e.g. accumulated while the
old bug was blocking drains) can't hold the Dart UI isolate in one unbroken
synchronous stretch.

Still open / not yet root-caused: background auto-capture occasionally missing
events entirely, with zero trace even in Review. Current suspicion is
`SpendWiseNotificationListenerService.captureNow()` swallowing an extraction
exception via `runCatching { }.getOrNull() ?: return FAILED` with no logging —
needs `adb logcat` captured live during a reproduction to confirm (no device
was connected during this investigation). Consider adding a lightweight
"last capture failure reason" field to ingestion health so this is diagnosable
without logcat next time.

## Dev environment note (resolved)

`flutter test` and `flutter build apk` previously failed during a "native
assets" build-hook step for the `objective_c` package (pulled in transitively
by `path_provider_foundation`, unused on this Android-only app), because the
Flutter SDK was installed at `C:\Users\Your Full Name\...` — a path
containing a space — and the native-assets hook runner doesn't quote it when
shelling out to `dart compile kernel`. `flutter analyze` was never affected
(it doesn't build native assets).

Fixed by relocating the Flutter SDK to `C:\dev\flutter` (a straight file copy
of the existing install, so no re-download) and pointing the User `PATH` at
`C:\dev\flutter\bin` instead of the old `AppData\Local\Programs\flutter\bin`
entry. The old install was left in place, untouched, in case anything still
references it. After the move: `flutter test` (79/79) and
`flutter build apk --release` both succeed again. If a fresh terminal still
resolves the old path, check `[Environment]::GetEnvironmentVariable('Path','User')`
for a stale `AppData\Local\Programs\flutter\bin` entry — it should only list
`C:\dev\flutter\bin` now.

Version names must continue to start with `0.` until the user explicitly changes
that policy. Increment both the semantic patch version and Android build number
for every installed or published build.

## Product and privacy boundaries

SpendWise is an Android-first, local-only Flutter finance ledger. Raw
notifications and statement rows are evidence; canonical transactions are the
reconciled ledger. There is no backend, authentication, analytics, telemetry,
advertising, remote crash reporting, or implicit network use. The Android
manifest must not request `INTERNET`.

The SQLite ledger is SQLCipher-encrypted and its key is held through secure
storage/Android Keystore. Native notification staging is encrypted separately.
Do not weaken either boundary. BYOK AI remains out of the shipped core.

Never commit real statements, notification bodies, account identifiers,
financial values, database files, keys, device screenshots containing financial
information, or temporary probes containing private paths. Tests use synthetic
fixtures only.

## Connected-device rule

The physical Pixel contains irreplaceable user data. Follow the full safety rules
in `AGENTS.md`. In particular:

- Never uninstall SpendWise or clear its storage/cache.
- Never mutate real accounts, sources, transactions, categories, imports, or
  notification evidence for testing.
- Read-only launch/navigation/package inspection is allowed.
- Verify analysis, tests, package ID, version code, permissions, and build before
  a device upgrade.
- Upgrade only with `adb install -r`; never use uninstall/reinstall.

## Shipped functionality

- Premium Material 3 shell: Home, Ledger, Review, Accounts, Settings, drawn on
  either of two grounds — graphite, or the warm paper the PDF export already
  prints on. Light / Dark / Follow the system, defaulting to the system.
- Android `NotificationListenerService` ingestion with encrypted durable queue,
  configured global source selection/search, and notification-tray recovery.
- Deterministic Pakistani banking/SMS parsing and evidence reconciliation,
  including duplicate legs and internal transfers.
- Manual transactions, transaction correction/deletion, review actions, account
  creation/edit/archive/restore, savings accounts, and current-balance correction.
- Three debt stories: lent out, borrowed, and **held for someone else** — money
  that landed in an account and was never the user's. Held money is subtracted
  from available-to-spend and excluded from both sides of Home's flow; borrowed
  money is not, because it is spendable until repaid. `changeDebtKind` re-files
  history recorded before the third story existed.
- Home reports the change in the spendable balance: what came in, minus
  everything that left. Loans made, borrowings repaid and transfers into
  savings all leave without being spending, and each is counted.
- Home's appearance is chosen through one shared pattern — a pinned live
  preview of Home drawn by Home's own widgets, with plain option rows beneath.
  It covers the window ("How much time Home shows"), savings (two independent
  questions: whether saving comes out of the figure, and what line sits
  underneath), and colour.
- Deleted transactions stay deleted: `deleted_transactions` tombstones survive
  the reconciler's rebuild of automatic entries.
- Review asks one question per app, covering everything that app failed to
  deliver whichever way it failed, with the same three answers each time:
  attach to an account, file as transactions, or drop. The alert is drawn as
  it arrived (`alert_card.dart`) over a plain question. Dropping is a soft flag
  and is the only answer that offers Undo, restoring each alert's exact prior
  parse status. The answer is stated where the question was rather than in a
  toast, and clears itself.
- The category breakdown on Home is a choice: every category, the five biggest
  with the rest folded into one line, or none at all. The fold keeps the
  remainder because the bar is drawn to true proportion. It defaults to none:
  Home's answer is the shape and the two figures, and the breakdown is turned
  on by whoever wants it rather than met on a first run.
- Home is the month in coins (`lib/features/dashboard/coins/`): twenty for all
  that came in, standing as what is left, what has gone, and a third place for
  money lent or set aside. They fall in on first open; after that only the
  coins that changed move, including on the way back from another tab. A drag
  goes through the evenings, and a screen reader steps through them as a
  slider. Two fragment shaders draw the coins, with a plain painted fallback.
  Reduced motion turns all movement off (`Motion.reduced`).
- Navigation is four icons -- Home, Ledger, Insights, Accounts, the open one
  saying its name (`nav_bar.dart`) -- and one round button that adds an entry.
  The tabs are pages (`tab_pages.dart`): a swipe goes to the next and the bar
  follows the finger. Pictures read by dragging use `SteadyTouch`, which
  leaves a swipe to the pages. The Ledger's months turn by their arrows only. Review is a page rather than a tab, reached from
  Home or the Ledger while something is waiting and absent otherwise.
- Subscriptions (`lib/features/subscriptions/`) are found from the ledger, not
  typed in or stored; only the owner's answers are kept, in view preferences.
  One paid by hand (`byHand`) is due a cycle after its last payment, with no
  days of grace, and Home says so while it is unpaid.
  A change of plan is followed through its change of price and day
  (`_addPlanChanges`); a company that also sells credit is asked about.
- `assets/brands` holds icons of well-known companies, which are trademarks of
  their owners. Deleting the folder and `lib/core/brands.dart` falls back to
  category glyphs.
- The look is described in `DESIGN.md`, which is binding. `tool/shots.dart`
  renders every screen on both grounds from demo data into `build/shots`, on
  a desktop, with no device: `flutter test tool/shots.dart`.
- The bundled type is Glaze Sans, renamed from the font it is cut from because
  the licence reserves that name; `assets/fonts/OFL-GlazeSans.txt` says what
  was changed. Archivo and JetBrains Mono remain only for the PDF.
- `Adjust balance` writes the difference as a locked `Balance adjustment`
  entry, so Home can see money that appeared or vanished and the ledger says
  why the balance moved. It does not touch the opening balance.
- CSV/XLS/XLSX statement import with preview, multi-file/multi-sheet selection,
  atomic commit, Meezan-style metadata/header recognition, Excel serial dates,
  split Debit/Credit handling, and occurrence-aware cross-file deduplication.
- Local deterministic categorization including entertainment, subscriptions,
  dining, groceries, bills/utilities, fees, cash withdrawal, health, education,
  travel, insurance, government/taxes, income, and transfers.
- Insights is three questions, each answered separately and each able to be
  turned off: **over time** (the spine of days), **where your money went**
  (ranked discs, the Chronograph dial, or the Mixing Desk fader bank), and **what
  changed** against the previous period (the Seismograph trace or the Gate's
  corridor). "What changed" is off by default — it is the only section that
  makes a claim about the past rather than reporting the present.
- Insights' two day windows are calendar-aligned, not rolling: **this week**
  is Monday to today and **this month** is the 1st to today. The comparison
  window is cut to the same number of elapsed days, so the 3rd of a month is
  measured against the first three days of the previous month rather than
  against all thirty-one. Rolling windows named "This month" would have been
  showing most of the previous month under this month's name.
- The period is chosen through a chooser with a live preview, not a segmented
  control. Four segments named honestly want 424 logical pixels and a 360px
  phone has 316; the old four-way toggle had been overflowing a real phone by
  108px unnoticed, because every widget test ran at the 800x600 default.
- A category's colour is keyed to the ledger's own category order
  (`CategoryTones`, `lib/app/category_tones.dart`), not to its position in
  whatever list is being drawn. Position moved every time spending did, so a
  category changed colour between one period and the next, and two screens
  showing the same month could disagree.
- Selecting a category no longer hides the breakdown. The totals behind it are
  computed across every category regardless of the filter, so the picture can
  stay on screen, dimmed, at the moment somebody is examining one part of it.
- Appearance is one door in Settings covering Home, Insights, the two wallets'
  leather, light-or-dark and colour. Colour is no longer filed under "Home": it repaints the whole app and
  only lived there because that was the section that existed.
- Light mode is a ground of its own, cooler than the paper the PDF prints on.
  Each palette's light twin keeps the hue and strength of the dark tone and is
  darkened to 4.6:1 on paper; tones that would look alike are pushed apart
  (`relitForPaper`). Slate's is hand-built, because a grey has no hue to keep.
  Known limitation: the Android splash resolves from the *system* theme alone, so
  somebody who overrides to Light on a dark phone still gets a dark splash. With
  System as the default that is right for nearly everyone, and the preference
  lives in an encrypted ledger that cannot be opened before that window is drawn.
- Onboarding asks for the account holder's name on a fifth card, optional and
  visibly so — the button reads "Skip for now" until something is typed. Own
  names feed `OwnIdentity`, which is how the reconciler recognises a transfer
  between the user's own accounts. Asking at setup matters because
  reconciliation runs on ingest and skips anything already resolved by hand:
  a transfer misfiled while this was blank and then corrected manually can
  never be re-derived correctly, whatever is typed later.
- `setOwnNames` now reconciles. It previously wrote the names and stopped, so
  nothing changed until the next bank alert happened to arrive and the setting
  looked broken for the whole gap.
- The spending report opens with one of the app's own drawings rather than a
  layout invented for paper: **the ribbon** (what came in, splitting into what stayed and what went), **the dial**
  (the Chronograph), **the desk** (the Mixing Desk) or **the trace** (the
  Seismograph against the previous period). Each carries the same summary and
  the same register beneath, so nothing is lost by preferring one, and the
  choice defaults to whatever Insights is already drawing. Drawing them for
  paper was not a recolour: the desk's two-tone bevel inverts on white and
  carries its machined feel in line weight instead, and every tone is the
  palette's light one (`onPaper`, `categoryOnPaper`).
- The report is one `pw.MultiPage`. It was a fixed `pw.Page` bounded only by
  curation, and a plain `Page` does not clip -- a busy month could push content
  past the physical edge, invisible rather than ugly, on a document whose whole
  job is to be a record.
- Settings, Appearance, Export and Notification sources keep the Material
  `Card`/`ListTile` look, deliberately, while every other screen is drawn from
  `DESIGN.md`'s kit. They were redrawn flat in one pass and the owner asked for the
  boxy version back after seeing it on the device. `AGENTS.md` says not to
  redo it; a review will keep proposing it.
- An entry is corrected in place: its name, amount, kind, category and account
  each open one small sheet, apply at once and leave an Undo. There is no
  correction form. Only a change of category says anything about its payee's
  rule (`rememberPayeeCategory` null leaves the rule alone); before `0.10.0`
  fixing an amount could overwrite it. Balances read before to after. "Whose
  money was this?" and the evidence are folded, and each fact is stated once,
  which a test counts. Kind and category are locked on an entry a loan owns:
  that is changed from the loan. "Not a loan" and writing one off ask first.
- Accounts is a wallet (`lib/features/accounts/wallet/`): cash as banknotes at
  the back, a card per account in its bank icon's colour, savings in a
  wallet of their own with their total above it. The leather of each is one of
  `Leather`'s six, kept as `wallet_leather` and `savings_leather`. Tapping the leather closes a
  wallet, strap and snap, over cards that then say nothing, and opens it again;
  each is remembered by itself, as the view preferences `wallet_tucked` (the name
  is older than the strap) and `pouch_closed`. `TakeOutButton` at the top lays
  every card out whole. The leather stays in view while its cards are on screen.
  A finger that rests and then slides goes through the pack (`SteadyPull`), and a
  flick is left to the page. The leather (`leather.dart`, `wallet_leather.frag`)
  is drawn once into an image per size, colour and ground, and only moved after
  that. Its shader loads as the app opens. Every shade, thread and stamp follows
  from the colour, so another is one line in `Leather`. `CardPocket` has a cue for
  each part (`_Cue`), and the parts are on springs, which is what lets it turn
  round anywhere. Both wallets and the page
  under them run on one `WalletClock`. Every part is sent to where it will end
  with the others at rest, and a limit (the leather staying in sight, the page
  having no more to scroll) is put on that end and never on the way to it: a
  limit on the way stops a part dead, and a test holds the change of speed from
  frame to frame. Whether a wallet is closed is saved once it has stopped, so
  the disk does not hold up its first frames. That save is also what says a
  wallet has been used: until there is one, `SnapGlint` passes over the snap
  three times a visit. The arrow in the snap is baked with the leather. A tap
  rebuilds only the wallets and the button (`_turned`), and a pocket keeps the
  cards it made (`_made`) until its accounts, sizes or currency change.
- A card goes to its page and back on a `CardFlight` (`card_flight.dart`), not a
  `Hero`. It is on springs, so it can be pulled down from the top of the page
  (`PullBack`), let go of at the speed of the finger, or caught on its way. The
  arrow, the phone's back and `pop` all call `close`. The card is drawn twice in
  one place: by the wallet, in its order among the others, and by the page over
  everything. The page's own clears, so what lands is the wallet's. Both are the
  same face at the same size, scaled, or the two would not lie on each other.
  The route is popped once the page's card has gone, not when it is asked for,
  and `WalletClock` finishes the flight. The wallet is asked for the card's place
  every frame, so an edit or a scroll cannot make it land wrong. With less motion
  the page only fades.
  An account opens to a page of its own with Adjust, Edit and Sources behind
  one sheet each. The Map/Plain switch, the Ledger's River view and the seam
  savings style are gone; a stored `seam` reads as `divided`.
- Every empty state that promises alerts will arrive says so when they
  cannot: Home, the Ledger, Review and Insights all report a capture gap --
  access never granted, or granted with every source switched off -- and each
  offers the control that closes it. `lib/features/capture/capture_state.dart`
  owns both sentences and both buttons (`captureGap` returns the pair),
  because four screens reporting one fact in four copies of the wording is
  four chances for them to disagree. Home still spells its own out inline.
  Review had been reporting that "every alert SpendWise captured was clear
  enough to file on its own" with nothing captured, and Insights promising
  that transactions would reach the ledger, in the state a new install starts
  in.
- A register row prints a sign and carries one merged `Semantics` label, so a
  screen reader hears whether money came in or went out. It had encoded that
  in colour alone.
- Erasing all local data is four gates rather than a dialog: the PIN if one is
  set (PIN only -- a fingerprint can be used on somebody asleep or unwilling),
  a full screen rather than a dismissable dialog, the word ERASE typed out,
  and a thirty-second countdown that leaving the screen or closing the app
  cancels. A pending erase is never resumed on next launch: that would take
  the data of somebody who had already changed their mind. It reports back to
  Settings, which says the device was erased -- the screen used to close onto
  a list that looked untouched, which is how a finished wipe reads as a failed
  one.
- Removing one of your own categories asks first, and names what goes:
  `removeCategory` re-files every entry under it to Other and deletes the
  rules the app had learned for it, so the next alert from that merchant
  arrives as Other too. It was one unconfirmed tap on a 16px glyph beside the
  row you tap to choose that category.
- An Android home-screen widget draws the ribbon and nothing else: no digits,
  no percentage, no words. It follows Home's own savings style, so the two
  cannot disagree about the same month, and it is resizable, falling
  back to a flat proportional bar where a cell is too short for a curve to
  read as one. The background is transparent; every filled shape carries a
  two-tone hairline, because a dark outline vanishes on a black wallpaper and
  a light one vanishes on white, and both are drawn on every edge so whichever
  ring loses contrast locally the other holds the boundary.
- Cash is an account. A withdrawal is recognised structurally -- a withdrawal
  verb and a cash or ATM marker close together, and nothing that reads as a
  merchant -- and becomes a transfer from the bank into a cash bucket rather
  than an expense, so the money is only spent when the owner records what it
  bought. Nothing automatic ever takes money out of cash. The bucket is made
  when setup finishes, or on the first withdrawal if setup was skipped, and a
  `cash_routing_from` stamp keeps every withdrawal made before the feature
  existed exactly as it was filed.
- A loan can be settled with the entry that repaid it, from the entry, from
  the loan, or from a Review question that names the loan. Attaching the entry
  is what stops the money counting twice -- the ledger excludes an entry from
  the month by its `debt_id` and by nothing else -- and a loan already settled
  by hand can be corrected afterwards. Nothing settles by itself: a loan the
  owner believes is closed is money they will never ask for again.
- Every entry says what each account it touched held before it and after it.
  It is the only figure in the app that can be checked from outside, against a
  bank statement, without trusting a sum SpendWise made.
- One place decides what came in, what was spent and what is still yours:
  `lib/app/period_figures.dart`. Home and the report read it, and a test holds
  the two screens to the same answers over a month containing earnings,
  spending, a loan still out, held money and a transfer to savings.
- Local export, insights, notification-source health, demo-data controls, and
  Settings version/build display with a user-invoked GitHub link.

## Performance state

Release `0.9.6` replaced the shell's eager `IndexedStack` with page-isolated
navigation and caches derived Accounts/Transactions/Dashboard/Review view data
until `_reload()` invalidates it. This prevents tab taps from rebuilding all
destinations and eliminates repeated synchronous SQLite/evidence queries.

Measured on the connected Pixel 9:

- Previous debug APK cold start: approximately `2621–2826 ms`.
- Optimized release APK cold start: approximately `782–831 ms`.
- Improvement: roughly 70%.

Do not publish debug APKs as releases. Preserve the lazy page isolation and cache
invalidation behavior when changing the shell/controller.

**Writes no longer rebuild the ledger (2026-09-17).** Reconcile re-derives every
automatic entry from the evidence on file, and it used to delete all of them and
write them back on every ingest, every correction and every filed review —
classifying, inserting and re-linking hundreds of rows that had not changed, on
the isolate the screen waits on. Measured in a test ledger of 500 entries:

| | before | after |
|---|---|---|
| one write | 466 ms | 51 ms |
| building the ledger from 500 alerts | 212 s | 9.9 s |

Three changes, in order of what they were worth:

1. Reconcile writes only entries that actually differ from the row on file
   (`_sameEntry`). A learned rule now re-files what it applies to explicitly,
   because the old full rebuild was doing that by accident.
2. `category_rules` is read once per pass and cached (`_categoryRuleCache`),
   not once per transaction. Every write to the table clears it.
3. `CategoryClassifier` normalises each rule term once instead of building and
   running two regular expressions per term per transaction.

`test/a_write_leaves_settled_entries_alone_test.dart` is the guard: an entry
nothing has changed about keeps its `updated_at`.

## Verification baseline

At `0.13.0`, the analyzer is clean and all 1871 tests pass. Before shipping:

1. Run `dart format` on changed Dart files.
2. Run `flutter analyze --no-pub`.
3. Run focused tests while iterating, then `flutter test --no-pub`.
4. Build with `flutter build apk --release --split-per-abi`, after deleting the
   previous per-ABI APKs so a stale file cannot be installed by mistake.
5. Inspect the APK with `aapt dump badging`; require package
   `com.spendwise.app`, the intended higher version code, and no `INTERNET`.
6. Hash the APK with SHA-256 and include it in release notes.
7. Commit locally, push `main`, and publish the exact verified per-ABI APKs under their
   fixed names.
8. If explicitly requested, upgrade the connected device only with
   `adb install -r`, then verify installed package metadata.

The local toolchain previously used Flutter 3.47.1 / Dart 3.13.1, Android SDK at
`C:\Android\Sdk`, and Android Studio's bundled JDK. Agents should discover the
current configured paths rather than assume another user's home directory.

## Working rules learned the hard way

- **Two screens that answer the same question separately will disagree.** Six
  money figures drifted across Home, the report and the Ledger, and every one
  of them was locally reasonable -- reading any single file found nothing
  wrong. What catches this class is not a better implementation but a test
  that asserts two screens reach the same number over one awkward month.
- **One screen, one window -- and check every figure on it, not the loud
  ones.** Home took earnings from a cached dashboard that resolved its own
  window against the clock when the cache was filled, and loans from a window
  resolved fresh on every build. Across midnight on the 1st it printed last
  month's earnings beside this month's loans. That was fixed for the shape and
  the legend, written down here as closed, and left open for the category
  breakdown underneath them, which went on reading the cache. Home now reads
  no dashboard at all. A claim that a class of bug is fixed has to be checked
  against every place the class occurs.
- **A fake that reports totals its own ledger cannot produce cannot catch a
  sum going wrong.** Nineteen Home tests asserted layouts against a dashboard
  claiming money their transaction lists never moved, which is why a whole
  class of arithmetic bug survived under a green suite.
- **A test you have not seen fail is not evidence.** Every fix in this round
  was proved by reverting it and reading the failure, twice catching a test
  that passed for the wrong reason -- including one that compared an
  expression to itself.
- **Never mint a key without asking whether there is data to lose.** Secure
  storage coming back empty is not proof there is no ledger; it is proof the
  key is missing. Writing a new one over it destroys the only key to a
  database still on disk, and the owner may never have saved a backup.
- **A label is part of the arithmetic.** "Call it settled" recorded no money
  and touched no entry, so somebody used it to close a loan that had been
  repaid and the repayment went on counting as income. It is "Write it off"
  now, with a line saying what it does not do.
- **A stored setting must notify.** `setViewPreference` wrote to the ledger and
  told nobody, so screens already built kept the previous choice and the whole
  setting looked broken. Every earlier setting had masked this by also calling
  something that notified. The one exception is `keepQuietly`, for what no open
  screen is drawn from.
- **Test the screen, not just the helper.** The category fold was unit-tested
  and its preview was widget-tested, and both passed while the feature did
  nothing on Home. A setting is only real if the screen it configures obeys it.
- **Reduced motion is not automatic.** A raw `TweenAnimationBuilder` gets none
  of the help Flutter gives the `Animated*` widgets; it has to be honoured by
  hand or it is not honoured at all.
- **Test at the size of a phone.** Every widget test ran at the 800x600
  default, where a header can hold almost anything, and the Insights period
  toggle had been overflowing a real 360px device by 108 pixels with nothing
  to catch it. A layout assertion is worth only as much as the viewport it
  was made in.
- **A label is a claim about the data.** Renaming a rolling thirty-day window
  to "This month" is not a copy change; it is either a lie or a reason to
  change the window. The window was changed.
- **A test double that throws is doing its job.** Six fakes refused a member
  the app had never asked them for, which is how a new dependency announces
  itself. Widening one of them from the plain interface to the advanced one
  silently reroutes every other call away from the safe defaults a dozen
  unrelated tests are relying on — give the new need its own fake instead.
- **Every figure needs the same exclusions.** The report counted debt
  movements as ordinary income and spending for as long as it existed, while
  Home and Insights had always left them out: money held for somebody else
  was counted twice, once arriving and once leaving, and "Transfer" could
  outrank every real category on a page meant to be handed to someone. The
  ledger knew all along -- `TransactionViewData.isLoanMovement` -- and the
  report simply never asked. When a figure excludes something the list beside
  it still shows, say so on the page; otherwise the two disagree in silence.
- **A Container with an `alignment` and no width takes every pixel it is
  offered.** Centring a segmented control's labels that way turned three
  segments into three stacked full-width rows on a real phone. The test that
  should have caught it asserted the control's *width*, which a full-width
  block does not violate. Assert the dimension that can actually go wrong.
- **Text scale is a test dimension, and it was never set.** The suite pinned
  the screen size and let the font size default, so a whole class stayed
  invisible: at `textScaleFactor` 2.0 the committed suites produced 43
  overflows across seven widgets. `platformDispatcher.textScaleFactorTestValue`
  turns the existing tests into the detector.
- **A guideline is not a decision.** `ViewToggle` is knowingly under the 48dp
  tap-target minimum: raised to 48 it read as a slab in a header, and the
  owner reverted it on the device. The test now pins it *compact* and says
  why, because a test asserting a guideline the product has deliberately
  declined is a test that lies.
- **Naming a thing can rewire the app around it.** Creating an account called
  "Cash" made `AccountRouter` match the word "cash" in "cash withdrawn" and
  attribute the withdrawal to the cash account itself rather than the bank it
  left. Anything matched by name has to be asked whether it should be
  matchable at all.
- **A row that always exists is a row that can never be absent.** Seven places
  ask `accounts.isEmpty` to decide whether the owner has set anything up --
  onboarding's "add your first account" among them. A cash bucket present
  from the first launch answers all seven "yes" forever, and a new arrival is
  never asked for their bank. Found by a Review test looking for a message
  that had quietly stopped appearing.
- **The escape sequence is not the escape sequence.** A Dart regex written
  through a shell heredoc turned every `\b` into a literal backspace byte.
  The pattern compiled and matched nothing. This is written in the project's
  own notes and was walked into anyway: write the script to a file.
- **A consistency finding is not automatically a defect.** Four screens using
  a different vocabulary from the rest of the app reads as an oversight and
  was reported as one; unified, it turned out the owner preferred the
  original. Taste questions go to the person whose app it is before a sweep,
  not after.
- **One screen, one window.** Home resolved its own window for loans and
  savings and took earnings and spending from the controller's `dashboard`,
  which resolves a window of its own against `DateTime.now()` when its cache
  is filled and keeps it until a reload. Both halves were locally right and
  the pair was wrong: the period chooser's preview asked about last month and
  was answered about this one, and the app left open across midnight on the
  1st printed the old month's earnings under the new month's name. A figure
  assembled from two sources is also assembled from two clocks unless
  something forces them to be the same one. `homeFigures` now takes all of it
  from `periodFigures` over the window it names.
- **A snackbar is not a log line.** Two dozen failure messages interpolated
  the caught object into the sentence shown to the owner, which prints
  `Instance of 'SqliteException'` as often as anything readable -- addressed
  to whoever reads the stack trace, and there is nobody, because this app
  reports no crashes anywhere by design. `lib/app/failure_text.dart` keeps the
  action the app itself wrote and appends the error's own words only when they
  read as words.
- **A cancel is not a loss.** Dismissing the report's save dialog said "Report
  discarded", which describes work thrown away rather than a file not written.
  What a control says happened has to match what happened, including when
  nothing did.
- **Percentages rank the wrong things.** A category that went from 350 to 900
  has risen further in percent than one that rose by 6,500 rupees, and only
  one of those belongs at the top of a list. Order by money moved, and gate
  "did this matter" on an absolute floor as well as a percentage.

## Open work

- **The review receipt understates when alerts merge.** `fileAlerts` returns
  a count that `applyReviewDecision` still discards, so the screen measures
  the ledger either side of an answer instead. If reconciliation merges two
  alerts into one entry the receipt says "1 of 2". It can never overstate,
  which was the defect; closing it properly means widening
  `applyReviewDecision` to `Future<int>` across the view model, the
  controller and every test fake.
- **The shell still rebuilds every review rule for a badge count** inside an
  `AnimatedBuilder`, and `SpendWiseController.transactions` runs a three-way
  join per transaction. Both are now small next to what a write used to cost
  (see *Performance state*), and neither has been measured since.
- **Two widget contracts are narrower than their designs.** The Chronograph's
  hub cannot name the period because the period is not passed to it, and the
  Mixing Desk cannot draw dead channels — a channel that exists with nothing
  spent on it this period — because it receives only the active categories.
  `CategoryTones` already holds the full list; it just does not expose it.
- **CSV/XLS import is slated for removal.** The user has asked for the whole
  import path to be carved out, along with the orphaned `csv_mappings`,
  `csv.user-mapping` and the dead `parser_definitions` table.
- **Home's wording.** "Available" reads as a balance when it is a change over
  the selected window, and Accounts legitimately differs from it by whatever
  was carried in from before that window. The agreed fix is to show both
  figures on Home rather than to reword one of them; not yet built.

## Backlog before this ships

Ordered by what would most change whether the app is worth having. Everything
here is either measured or reproduced; nothing is speculative.

### 1. Parser accuracy — the whole product

The app is a ledger built from notifications, so a missed alert is a missing
transaction and a misread one is a wrong balance. Where it stands:

- 96.3% of money-looking alerts read without asking, across a corpus of 25
  Pakistani and Indian banks the parser had never seen. 99.97% direction
  accuracy on the 5,863 messages where the direction is checkable.
- Settings → Parser health already names, per source, what was read, what was
  held, the parser's own words for why, and how much of a source is being
  carried by a rule of last resort. That screen is the work queue; it is not
  yet being worked.

What to do, in order:

1. **Rank rules by how much they say, not by registration order.** A rule that
   supplies only a direction (`pk.generic.debit` is a verb and an amount)
   answered before the generic reader that would have named the payee, because
   it was asked first. Fixed for the counterparty on 2026-09-17 by having a
   rule that names nobody defer to the reader that does — but the ordering
   problem is general, and the same shape can still lose a reference or a date.
2. **Work the last-resort column.** Any source whose alerts are read mostly by
   `pk.generic.*` is one reworded message away from silence. Write shaped
   definitions for those sources first; the table takes rows, not code
   (`parser_definitions`, already wired and tested).
3. **A merchant that leads the sentence is still not recognised.**
   `template_skeleton_test.dart` records this deliberately: "CORNER BAKERY
   Rs141 with Everyday" has no preposition to anchor on, so two such alerts
   stay two templates and the shop is never named.
4. **Balance-label coverage is corpus-derived and will keep needing widening.**
   Every bank writes "available balance" differently, and reading one as the
   transaction amount is the failure that silently invents money.

### 2. Money that is wrong on screen

- **Account balances drifted against the banks** (reported 2026-09-17: about
  35k on one account, 10k on another). The likely cause is a re-parse
  (`refresh_stored_evidence_v13`) rebuilding automatic entries under newer
  parser rules, while the locked "Balance adjustment" entries the owner had
  created against the *old* numbers survived unchanged — they are manual and
  reconcile is right not to touch them. Not confirmed: confirming it needs the
  device. Setting the balance again writes a fresh adjustment for the new
  difference, so it is recoverable, but the adjustments stack and nothing on
  screen explains why one is there.
- **A debt's counterparty cannot be renamed.** The name comes from the alert
  and nothing in the app edits it, which is why a name the owner wants gone
  stays on screen.

### 3. Before it can be given to anyone else

- **Release signing is wired, and needs its keystore.** See *Release signing*
  below: the gradle side is done and falls back to the debug key until
  `android/key.properties` and its keystore exist.
- **Privacy policy is published** at
  `https://abdullah270602.github.io/spendwise-local/privacy.html`, from
  `site/`. It still needs a contact email filled in.
- **CSV/XLS import is slated for removal**, along with `csv_mappings` and
  `csv.user-mapping`.

### 4. Smaller, already understood

- The review receipt understates when alerts merge (*Open work*).
- Home's "Available" reads as a balance when it is a change over a window
  (*Open work*).
- The Chronograph hub and the Mixing Desk are narrower than their designs
  (*Open work*).

## Release signing

`android/app/build.gradle.kts` reads `android/key.properties` -- gitignored,
and holding the keystore path and its two passwords. When that file and the
keystore it names are both present, the release build is signed with the
upload key. When either is missing, it falls back to the debug key, so CI and
a fresh clone still build; what they produce simply cannot be published, which
is the intended failure rather than a broken build.

`android/key.properties.example` documents the shape. Keep the keystore
**outside** the repository so no future `git add -A` can reach it.

Generating it (the owner runs this; the password must not pass through an
agent's transcript):

```
keytool -genkeypair -v -keystore <path-outside-the-repo>/spendwise-upload.jks   -keyalg RSA -keysize 4096 -validity 10000 -alias upload
```

**The signature change is one-way.** Every build installed by hand during
development was signed with the debug key. An upload-key build has a different
signature, so Android refuses to install it over the existing app: the Play
lineage starts from an uninstall, and the local database does not survive it
(`allowBackup="false"`, and the data is app-private). The owner has accepted a
fresh start on the Play lineage -- decided 2026-09-18 -- so no export or
restore path gates this.

Enrol in Play App Signing when the first bundle is uploaded. With it, a lost
upload key is recoverable through Play support; without it, a lost key ends
the app's update lineage permanently.

## Publishing to Google Play

The Console account was approved on 2026-09-18. What the store needs, and
where this repository stands on each:

- **App Bundle, not APKs.** `flutter build appbundle --release` is verified
  working. Play generates the per-ABI splits itself, so the `+2000` version
  code offset that `--split-per-abi` applies is not used on this path:
  `versionCode` is the plain number from `pubspec.yaml`.
- **Notification access is the policy risk.** The app binds
  `BIND_NOTIFICATION_LISTENER_SERVICE`, which Play reviews closely. It needs a
  core-functionality justification and, commonly, a demo video. The app does
  **not** request `READ_SMS` or any Call Log permission -- it reads bank
  alerts as notifications, including the ones a messaging app posts -- which
  keeps it clear of the declaration that most often blocks finance apps.
- **Data safety: nothing collected, nothing shared,** and provably so. The
  manifest declares `USE_BIOMETRIC`, `USE_FINGERPRINT`, `POST_NOTIFICATIONS` and
  `RECEIVE_BOOT_COMPLETED` (both for the one reminder) and a dynamic-receiver
  permission. There is no `INTERNET` permission and there must never be one.
- **Privacy policy** is served from `site/` by `.github/workflows/pages.yml`
  at `/privacy.html`. It is deliberately not built from `docs/`, which this
  repository gitignores as local notes -- pointing Pages there produced a
  build of a folder that does not exist on GitHub. A contact email is still
  to be filled in, in both `site/privacy.html` and the Console listing.
- **Store listing** needs an icon, a feature graphic, and screenshots. Those
  must come from the sandbox install with demo data
  (`local/sandbox-flavour.patch`), never from a real ledger. The ones in
  `README.md` are stale from before `0.9.8`.
- **Closed testing.** A personal developer account must run a closed test
  with a minimum number of testers for a continuous period before it can
  apply for production. Confirm the current threshold in the Console -- it is
  pure calendar time and therefore the longest-lead item on this list.

Owning a matching web domain is not required. The visible app name, website, and
repository can change later without affecting data, provided the Android package
ID and compatible signing lineage remain stable.

## Working conventions

- The user prefers implementation over plans and wants frequent concise status
  updates during longer operations.
- Commit completed work locally and keep the public repository/releases current.
- Prefer a small complete feature with regression coverage over broad scaffolding.
- Verify by exit code, never by grepping command output: a grep that fails to
  match reads exactly like a clean run.
- The user requires explicit approval before pushing or publishing a release.
- Preserve the established near-black/navy UI, restrained green accent, compact
  financial hierarchy, and the line `Private. Local. Yours.`
