<div align="center">

<img src="assets/spendwise-icon-512.png" width="88" alt="">

# SpendWise

### Your apps already tell you everything.

An expense tracker that automatically logs transactions from your bank and wallet notifications.<br>
Everything runs locally on your phone.

[![Flutter CI](https://github.com/abdullah270602/spendwise-local/actions/workflows/flutter.yml/badge.svg)](https://github.com/abdullah270602/spendwise-local/actions/workflows/flutter.yml)
[![Latest release](https://img.shields.io/github/v/release/abdullah270602/spendwise-local?display_name=tag)](https://github.com/abdullah270602/spendwise-local/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-9FB2AC.svg)](LICENSE)

**[Download for Android →](https://github.com/abdullah270602/spendwise-local/releases/latest/download/SpendWise-arm64-v8a.apk)**

</div>

## Why I built this

I've tried quite a few expense trackers. I could never get any of them to work with the banks and wallets I use here in Pakistan, so I'd end up adding every transaction myself.

If I missed a few days, I'd have to go through my bank messages one by one and type everything into the app to catch up. That's usually where I'd give up.

So I figured, if I'm already getting a notification every time I pay for something, why can't the app just read it and add the transaction for me?

That's how SpendWise started.

<div align="center">
<br>
<img src="assets/screenshots/home.png" width="30%" alt="Home: what is left this month, drawn as stacks of coins">
&nbsp;
<img src="assets/screenshots/accounts.png" width="30%" alt="Accounts: a card in a wallet for each account">
&nbsp;
<img src="assets/screenshots/subscriptions.png" width="30%" alt="Subscriptions, and the day each one renews">
<br><br>
</div>

## How it works

You pick which apps SpendWise should listen to and give it notification access. If your bank sends you texts, you can include your SMS app too.

<div align="center">
<br>
<img src="assets/screenshots/how-it-reads.svg" width="88%" alt="A bank alert on the left, what SpendWise takes from it in the middle, and the ledger entry it becomes on the right">
<br><br>
</div>

Say you spend Rs 2,450 on groceries. Your bank sends you both an SMS and a push notification for the same payment. SpendWise matches the two and records a single expense.

If it can't figure something out, it'll ask you to review it.

## What it does

- Automatically tracks income and expenses.
- Keeps track of multiple bank accounts, wallets and cash.
- Keeps accounts in Pakistani rupees, US dollars or Saudi riyals, each with its own totals.
- Detects duplicate transactions and transfers between your own accounts.
- Tracks subscriptions, upcoming payments and price changes.
- Separates savings from money available to spend.
- Tracks money you've lent, borrowed or are holding for someone else, with every date, and writes it up as a message you can send them.
- Remembers how you categorize transactions. Hold one and slide to change its category, or move many at once.
- Shows spending for any month or dates you pick, compared with the time before.
- Exports your data as PDF, CSV or JSON.

## Subscriptions

I also wanted to see how much I was paying for all my subscriptions combined.

SpendWise spots recurring payments, adds up the monthly cost and shows the next five weeks of renewals on a calendar. You don't have to enter each subscription yourself.

In the screenshots above, Home tells you Spotify renews tomorrow. Open Subscriptions and you can see it'll cost Rs 349, and that ChatGPT and Google One are both due on January 9.

If a price goes up or you get charged again after marking a subscription as cancelled, SpendWise flags it.

## What actually counts as spending?

This is something I wanted to get right.

| What happened | How SpendWise handles it |
|---|---|
| I transferred Rs 10,000 from my bank to my wallet | My spending stays the same. |
| I lent a friend Rs 5,000 | Tracks what they owe me. |
| Someone sent me money to pass on to a relative | Excludes it from my available balance. |
| I moved money into savings | Keeps it separate from my spending money. |
| I turned rupees into dollars | Neither spending nor income. Each currency shows its own side. |

<div align="center">
<br>
<img src="assets/screenshots/ledger.png" width="30%" alt="Ledger: every transaction, by day">
&nbsp;
<img src="assets/screenshots/entry.png" width="30%" alt="One transaction, with everything on it editable">
&nbsp;
<img src="assets/screenshots/review.png" width="30%" alt="Review: a bank alert and a question about it">
<br><br>
</div>

## More than one currency

Bank, savings and cash accounts can each be kept in PKR, USD or SAR. You choose which one leads. Home, Ledger and Insights add up one currency at a time and Accounts gives each its own total, because adding rupees to dollars gives a number that means nothing.

If you pay USD 20 with a rupee card and the alert doesn't say what it cost, SpendWise doesn't guess. It has no internet access and so no exchange rates. It asks you what the bank took, and until you answer, the payment isn't counted and says so.

## Privacy

Given the kind of information this app has access to, I wanted everything to stay on the device.

- No account or sign-up required.
- No internet permission.
- No analytics, ads or telemetry.
- Encrypted local database using SQLCipher.
- Optional PIN and fingerprint lock.

There's no automatic backup, so save one before switching phones: **Settings → Backup** puts everything in one file, locked with a password you choose. On the new phone, tap **I have a backup** on the first screen. If you forget the password, nobody can open the file, including me.

[SECURITY.md](SECURITY.md) covers what this does and doesn't protect against.

## Install

You need Android 7.0 or newer. [Download the APK](https://github.com/abdullah270602/spendwise-local/releases/latest/download/SpendWise-arm64-v8a.apk) and open it. If it won't install on an older phone, try the [32-bit version](https://github.com/abdullah270602/spendwise-local/releases/latest/download/SpendWise-armeabi-v7a.apk).

It isn't on Google Play, so Android will warn you about an unknown app. On Android 13 and newer you may also find the notification access switch greyed out. To turn it on, go to **App info → ⋮ → Allow restricted settings**.

The APKs are signed with Android's standard debug key, so the signature alone doesn't prove a copy came from me. Download it from this page.

## Building it yourself

You'll need Flutter 3.47+, Android SDK 37 and JDK 17+.

```bash
flutter pub get
flutter test
flutter build apk --release
```

[ARCHITECTURE.md](ARCHITECTURE.md) explains how it's put together, and [CONTRIBUTING.md](CONTRIBUTING.md) is the place to start if you'd like to help. Please never include real bank messages, account numbers or names in an issue or a pull request. For security problems, use a [private report](https://github.com/abdullah270602/spendwise-local/security/advisories/new).

## License

[MIT](LICENSE), for the code. The company logos in `assets/brands` belong to their owners and are only there to show who a payment went to. SpendWise isn't connected to any of them.
