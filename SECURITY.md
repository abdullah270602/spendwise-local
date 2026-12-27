# Security model

SpendWise reads your bank alerts, so what it can reach matters. It has no server, account, cloud sync, analytics, advertising or crash reporting, and it never asks Android for the `INTERNET` permission. Reading, matching and storing all happen on the phone.

<img src="assets/diagrams/trust-boundary.svg" alt="Alerts from apps you allow enter an encrypted capture queue and then the encrypted ledger. Android Keystore guards both keys. Files you export and the ratios drawn by the home screen widget can leave. Other notifications cannot get in, and there is no way to the internet.">

## What gets in

Only notifications from the apps you pick. The list is checked before the content of a notification is read.

## How it is kept

| What | Protected by |
|---|---|
| The ledger | SQLCipher, with a random 256-bit key held in Keystore-backed Android secure storage |
| Alerts waiting to be read | AES-GCM, with a separate Android Keystore key that can't be exported |

Android backup, device-to-device transfer and cleartext network traffic are switched off. Alert contents and amounts are not written to the app's logs.

## What can leave

- **Files you export.** PDF, CSV and JSON files are not encrypted. They are created only when you ask, in a place you choose. Treat them as sensitive.
- **The home screen widget.** It gets one or two ratios and the colours to draw with, stored unencrypted. It never gets an amount, a balance or an account name.

## What this doesn't protect against

These protections make it harder to get your data out of a locked phone. They don't protect against:

- someone using your phone while it is unlocked, unless you turn on the app lock
- a rooted or already compromised phone
- malicious accessibility apps
- screenshots
- files you have exported

## Reporting a problem

Open a [private security advisory](https://github.com/abdullah270602/spendwise-local/security/advisories/new). Please don't put real bank alerts, account numbers or keys in a public issue.
