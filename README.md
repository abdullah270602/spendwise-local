<div align="center">

<img src="assets/spendwise-icon-512.png" width="96" alt="SpendWise">

# SpendWise

### Your bank already tells you everything.

SpendWise turns the alerts you already get into a ledger you never had to type.<br>
It runs entirely on your phone and has no internet permission at all.

[![Flutter CI](https://github.com/abdullah270602/spendwise-local/actions/workflows/flutter.yml/badge.svg)](https://github.com/abdullah270602/spendwise-local/actions/workflows/flutter.yml)
[![Latest release](https://img.shields.io/github/v/release/abdullah270602/spendwise-local?display_name=tag)](https://github.com/abdullah270602/spendwise-local/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-9FB2AC.svg)](LICENSE)

**[Download for Android →](https://github.com/abdullah270602/spendwise-local/releases/latest/download/SpendWise-arm64-v8a.apk)**

</div>

<br>

<div align="center">
<img src="assets/screenshots/home.png" width="30%" alt="Home">
&nbsp;
<img src="assets/screenshots/ledger.png" width="30%" alt="Ledger">
&nbsp;
<img src="assets/screenshots/accounts.png" width="30%" alt="Accounts">
</div>

<br>

## Why this exists

I kept losing track of my own money.

Not for lack of apps. I tried plenty. Every one of them wanted me to connect
something that does not connect here, or to sit down at the end of the week and
type in what I had already done. The banks were not integrated. The wallets
were not integrated. So the work fell back to me, by hand — and the moment I
stopped doing it, the picture went stale and the app became a lie.

Meanwhile my phone was already being told everything. Every payment, every
transfer, every salary: an alert arrives within seconds of the money moving.
The information was never missing. It was just never collected.

So I built the thing that collects it.

<br>

## How it reads an alert

<div align="center">
<img src="assets/screenshots/how-it-reads.svg" width="88%" alt="A bank alert on the left, what SpendWise takes from it in the middle, and the single ledger line it becomes on the right">
</div>

SpendWise reads the sentence, not just the numbers in it: which way the money
went, who was on the other end, and which of your accounts it touched.

That last part matters more than it sounds. The amount you spent usually sits
right next to the available balance, which is a much larger number meaning
something else entirely — and the direction comes from the verb, because most
alerts carry no plus or minus at all.

When it is unsure, it says so rather than guessing. Ten alerts uncertain for
the same reason become **one** question in Review, not ten — and an alert it
cannot read at all is not a dead end: say which way the money went and it
files the rest itself.

<br>

## What it does

**Reads your alerts.** Banks, wallets, and your messages app — but only the
ones you pick. Everything else on your phone stays invisible to it.

**Keeps one ledger.** A bank alert and its SMS twin describe one payment, not
two. Duplicates collapse, and money moved between your own accounts counts as
neither income nor spending.

**Answers one question on Home.** Of everything that arrived, how much is still
yours, over whatever stretch of time matches your pay cycle. It is drawn
in coins: everything that came in is twenty of them, some still left and some
gone, with what you lent or put away standing to one side so that it always
adds up. Drag along the days and they go back to where they stood on any evening
you stop at.

**And says more only if you ask.** Home starts at the headline and stops
there. Turn the breakdown on and it can run in full or show the five biggest
with the rest grouped into one line. The grouped option keeps a line for what
it does not name, because the bar is drawn to true proportion and dropping the
tail would stretch the rest to fill it.

**Keeps your accounts in a wallet.** A card for each, in its bank's colour and
with its bank's own icon, read from the app already on your phone. Cash is
banknotes. Take the cards out to look at them, or put them right away when
somebody is looking over your shoulder; tap one and it opens into its own page.

**Finds your subscriptions.** Nothing to type in: they are the payments that
keep coming back. See what they cost a month together, and a calendar of the
next five weeks with each one on its day. It asks when it is not sure, notices
a price going up, and if something you cancelled charges you again, it says so.

**Separates savings from spendable.** Savings stay visible and stay out of
*available to spend*. How they appear on Home is two choices, not one —
whether saving comes out of the figure, and whether a line sits beneath the
form — and each shows a live preview of Home before you keep it.

**Knows lending from spending.** Money you lent is coming back, so it stops
counting against your month.

**And knows money that was never yours.** A relative sending funds for you to
pass on, a friend parking money with you, a collection you are keeper of. That
is not borrowing: borrowed money is yours to spend until you give it back, and
held money never is — so it comes off the top of *available to spend* and stays
out of Home entirely.

**Asks once, not ten times.** When SpendWise is unsure, ten alerts uncertain
for the same reason are one question, not ten. You see the alert as it arrived
and a plain question under it. Everything a single app failed to deliver
becomes one decision with the same three answers: attach them to an account,
file them as transactions, or drop them. Dropping is the only answer with no
other way back, so it is the one that offers Undo.

**Shows you where a month went.** Insights opens with one figure, how it
compares with the same point last period, and a column for every day. Beneath
it, what you spent on, heaviest first. Touch a category and the figure, the
days and the comparison all become about that one. The breakdown can also be a
dial or a bank of faders, and what changed since last period is there if you
switch it on. "This month" means the 1st to today, compared against the same
number of days in the month before, so the 3rd never looks like a collapse in
spending.

**Fixes one thing at a time.** Open an entry and touch what is wrong: the name,
the amount, the category, the account. It changes there and then, with an undo.

**Learns where things go.** Tell SpendWise once where a shop or person goes and it
files the next one from them the same way. There is a switch under
the category that always shows whether that payee files itself; turn it off and
this payment stays where you put it while future ones are left alone. Changing
anything else about an entry leaves the rule as it was.

**Gives it all back.** A PDF report that opens with whichever drawing you
already read on Insights, or the whole ledger as CSV or JSON. Nothing here
is locked in.

**Locks, if you want.** A PIN of any length, with a fingerprint as the fast
path.

**Light or dark, or neither.** It follows your phone by default and changes
with it, at dusk, while it is open. Override it either way if you would rather
it did not. Six colour pairings, each made for both.

<div align="center">
<br>
<img src="assets/screenshots/entry.png" width="30%" alt="One entry, every fact on it changed where it stands">
&nbsp;
<img src="assets/screenshots/subscriptions.png" width="30%" alt="What renews, and on which day">
&nbsp;
<img src="assets/screenshots/review.png" width="30%" alt="One bank alert, and the question about it">
</div>

<br>

## Privacy, checked rather than claimed

**There is no internet permission.** Not disabled, not opted out of — never
requested. Android will not grant SpendWise network access, so there is no
server to send anything to and none to be breached. The app shows you its own
permission list, read from the installed package, under *Settings → How
SpendWise works → Privacy*.

**The ledger is encrypted on the phone.** SQLCipher, with a random 256-bit key
held in Keystore-backed Android secure storage. Alerts captured while the app
is stopped wait in a queue encrypted under a separate, non-exportable Android
Keystore key until SpendWise is running to read them.

**Nothing syncs or backs up.** Android backup and device-transfer extraction
are switched off. Data leaves only when you export it yourself, to a file you
choose.

There is no account, no cloud, no telemetry, no analytics, no advertising, no
crash reporter, and no AI service.

What this cannot do is protect an already-unlocked, compromised device. See
[SECURITY.md](SECURITY.md) for the exact trust boundary.

<br>

## Install

Download the APK from the [latest release](https://github.com/abdullah270602/spendwise-local/releases/latest).
Most phones want **arm64-v8a**; take the **universal** build if you are unsure.

Android 7.0 or newer. Because it is installed outside Google Play, Android will
warn you about an unknown app, and on Android 13+ the notification-access
toggle stays greyed out until you allow it:

> App info → ⋮ → **Allow restricted settings**

The app says so at the moment it matters. Notification access is an Android
Settings grant, not a normal runtime permission — SpendWise cannot turn it on
for you.

> **Note on signing.** Release APKs here are signed with the Android debug key,
> which every developer machine holds. Fine for trying it; not proof of origin.

<br>

## Build from source

Flutter 3.47+, Dart 3.13+, Android SDK 37, JDK 17+.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

## Layout

| | |
|---|---|
| `lib/domain` | money, evidence, parsing, reconciliation — pure Dart |
| `lib/data` | the SQLCipher ledger |
| `lib/platform` | the notification bridge |
| `lib/features` | the screens |
| `android/…/com/spendwise/app` | encrypted notification capture and queue |

[ARCHITECTURE.md](ARCHITECTURE.md) has the invariants and the data flow.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Use sanitized fixtures only —
never commit real notifications, statements, account numbers, or names.

Report vulnerabilities through a
[private advisory](https://github.com/abdullah270602/spendwise-local/security/advisories/new),
not a public issue.

## License

MIT, for the code. The company icons in `assets/brands` are there only to show
which company a payment went to. They are trademarks of their owners, are not
covered by the licence, and imply no connection with SpendWise.
