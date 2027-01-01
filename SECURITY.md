# Security model

SpendWise reads your bank alerts, so what it can reach matters. It has no server, account, cloud sync, analytics, advertising or crash reporting, and it never asks Android for the `INTERNET` permission. Reading, matching and storing all happen on the phone.

<img src="assets/diagrams/trust-boundary.svg" alt="Alerts from apps you allow enter an encrypted capture queue and then the encrypted ledger. Android Keystore guards both keys. Files you save and the ratios drawn by the home screen widget can leave. Other notifications cannot get in, and there is no way to the internet.">

## What gets in

- **Notifications from the apps you pick.** The list is checked before the content of a notification is read.
- **Text you send to SpendWise yourself,** with "Add to SpendWise" in another app's share or text menu. Any app can hand over plain text this way. It is cut to 2,000 characters, held in memory, shown behind the app lock, and nothing is saved until you tap Add.
- **A backup you bring back.** It is treated as a stranger's file until it has been checked: its fingerprint, its password, its tables, and that it holds nothing that could run by itself. It only goes into an empty SpendWise.

## How it is kept

| What | Protected by |
|---|---|
| The ledger | SQLCipher, with a random 256-bit key held in Keystore-backed Android secure storage |
| Alerts waiting to be read | AES-GCM, with a separate Android Keystore key that can't be exported |
| The words and dates of a reminder you switched on | The same key as the waiting alerts. Removed when the ledger is erased |

Android backup, device-to-device transfer and cleartext network traffic are switched off. Alert contents and amounts are not written to the app's logs.

## What can leave

- **A backup you save.** It is the whole ledger, encrypted with SQLCipher under your password. The password is never stored, so a forgotten one cannot be recovered. Your PIN and this phone's own key are not in it.
- **Files you export.** PDF, CSV and JSON files are not encrypted. They are created only when you ask, in a place you choose. Treat them as sensitive.
- **A loan you share.** The share button on a loan writes a message with the other person's name, the dates and the amounts. It leaves out your accounts and your note, and you see it before it goes to the clipboard or to the app you pick. Once there, SpendWise has no say over it.
- **The home screen widget.** It gets one or two ratios and the colours to draw with, stored unencrypted. It never gets an amount, a balance or an account name.
- **A reminder, if you switch one on.** On the day a payment you make yourself is due, one notification names it and what it cost last time. On a phone set to hide private content, the lock screen says only that a payment is due. SpendWise sends no other notification.

## What this doesn't protect against

These protections make it harder to get your data out of a locked phone. They don't protect against:

- someone using your phone while it is unlocked, unless you turn on the app lock
- a rooted or already compromised phone
- malicious accessibility apps
- screenshots
- files you have exported

## Reporting a problem

Open a [private security advisory](https://github.com/abdullah270602/spendwise-local/security/advisories/new). Please don't put real bank alerts, account numbers or keys in a public issue.
