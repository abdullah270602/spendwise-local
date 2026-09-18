import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/models/event_candidate.dart';
import 'package:spendwise/domain/models/raw_observation.dart';
import 'package:spendwise/domain/parsing/notification_parser.dart';
import 'package:spendwise/domain/parsing/parser_definition.dart';

/// What a bank outside Pakistan writes, and what the parser made of it.
///
/// Every rule in this app was written against a sentence. A Pakistani bank
/// says "Rs.500 has been debited from your account and sent to A PAYEE", and
/// the parser finds the verb, then reads outward from it. Gulf banks -- and
/// the wallets that have grown up beside them -- do not write sentences at
/// all. They write a stack of labelled lines:
///
/// ```
/// Debit Transfer Local
/// Bank:Stc bank
/// From:3311
/// Amount:SR 300
/// To:A PAYEE
/// Fees:SR 0.58
/// ```
///
/// There is no verb anywhere in that except the two words at the top, and
/// nothing the counterparty readers recognise. Run over sixteen alerts in
/// this shape the parser read nine of them, and named the other party in
/// **none**: every single entry would have arrived in the ledger with an
/// amount, a direction, and no idea who it went to -- which is also an entry
/// no correction can teach the app anything about.
///
/// Five changes took that to thirteen read and eleven named. Each one is a
/// structural property of a labelled alert rather than any one bank's
/// template, because banks do not publish those and a rule written against a
/// guessed format is a rule that misfiles real money.
///
/// The fixtures are invented. What is real is the shape.
void main() {
  EventCandidate? read(String text) =>
      const NotificationParser(currencies: {'SAR'}).parse(
        RawObservation(
          id: 'x',
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 9, 18),
          body: text,
          accountId: 'acct',
        ),
      );

  group('the amount is the line labelled "Amount"', () {
    test('a purchase quoting VAT, a fee and a total is not ambiguous', () {
      // Five figures, four of them carrying a currency marker. The balance
      // filter took one, and the alert still read as having three amounts
      // and was thrown away. "Total due amount" is the bank adding the
      // payment to its fee, and the app sets fees aside everywhere else.
      final entry = read('''Online Purchase
Via: *9074,Visa
Amount: 69.99 SAR
From: GOOGLE
Exchange rate: 1
VAT: 0.00 SAR
Fees: 1.4 SAR
Total due amount: 71.39 SAR
Remaining balance: 339.7 SAR
Country: US
At: 17/09/26 20:53''');
      expect(entry, isNotNull);
      expect(entry!.amount.currency, 'SAR');
      expect(entry.amount.minorUnits, 6999);
      expect(entry.counterparty, 'GOOGLE');
    });

    test('a foreign charge is read in the currency it was made in', () {
      // The card is in riyals and the purchase was in dollars. Three
      // amounts survive the balance filter -- the charge, the VAT line and
      // the riyal total -- and the labelled one is the charge.
      final entry = read('''Online Purchase
Via: *1287,Visa
Amount: 25 USD
From: GOOGLE
Exchange rate: 3.7576
VAT: 0.00 SAR
Fees: 1.88 SAR
Total due amount: 95.82 SAR
Remaining balance: 10.13 SAR
Country: US
At: 16/09/26 04:46''');
      expect(entry!.amount.currency, 'USD');
      expect(entry.amount.minorUnits, 2500);
    });
  });

  group('the first line says what happened', () {
    test('an incoming transfer is not a contradiction', () {
      // "Incoming International Transfer" over "From Account: 2476.23" said
      // money arrived and money left at once, so the parser refused to
      // choose and sent it to Review. One of those is a headline and the
      // other is a field. The headline is consulted only when the whole
      // text cannot decide, so it can never overturn a clear read.
      final entry = read('''Incoming International Transfer
Amount: 3750* SAR
Fees: 0 SAR
From: Karen Sample Reed
To: SG
From Account: 2476.23
To Account: SAR
Via: [VISA Direct]
Country: SG
At: 2026-09-15 19:50''');
      expect(entry, isNotNull);
      expect(entry!.direction, EntryDirection.credit);
      // The star is this bank's footnote for a converted figure, and
      // without allowing for it the amount was not found at all: the alert
      // fell back to the only other number in it, which was the zero fee.
      expect(entry.amount.minorUnits, 375000);
      expect(entry.counterparty, 'Karen Sample Reed');
    });

    test('an outgoing transfer is money leaving', () {
      // Neither "outgoing" nor "incoming" was a direction word at all, and
      // between them they are how one whole bank writes every transfer.
      final entry = read('''Outgoing Local Transfer
Amount 3,000 SAR
Fee 1.15 SAR
To JOHN SAMPLE
To Account: **2065
On 26-09-16 20:31''');
      expect(entry!.direction, EntryDirection.debit);
      expect(entry.amount.minorUnits, 300000);
      expect(entry.counterparty, 'JOHN SAMPLE');
    });
  });

  group('the other party is on its own line', () {
    test('a payee named after the amount, with the machinery below', () {
      final entry = read('''Debit Transfer Local
Bank:Stc bank
From:3311
Amount:SR 300
To:JOHN SAMPLE
To:2065
Fees:SR 0.58
26/7/25 01:10''');
      expect(entry!.direction, EntryDirection.debit);
      expect(entry.amount.minorUnits, 30000);
      // "To:2065" is the same label carrying an account number. A value is
      // rejected for containing no word at all rather than for failing to
      // look like a name -- see the Arabic case below for why.
      expect(entry.counterparty, 'JOHN SAMPLE');
      expect(entry.description, 'JOHN SAMPLE');
    });

    test('a beneficiary named among three other "To" lines', () {
      final entry = read('''Debit Transfer International
Alinma Express
Amount: 118048.92 PKR
To beneficiary: JILL SAMPLE
To Bank: International
To Account *4423
Country: Pakistan
From Account: **8820
On: 2026-09-05 14:56
Fees: 13.80 SAR
Reference Number: 3040071593ABCD2''');
      expect(entry!.amount.currency, 'PKR');
      expect(entry.amount.minorUnits, 11804892);
      expect(entry.counterparty, 'JILL SAMPLE');
    });

    test('a payee written in Arabic is a payee', () {
      // The reason the check asks whether a value carries a word rather
      // than whether it looks like a name: any list of what a name looks
      // like would have excluded every script nobody thought to put in it,
      // and these alerts name people in Arabic as a matter of course.
      final entry = read('''Debit Transfer Local
Bank:INMA
From:3311
Amount:SR 540
To:سمير الحارثي
To:6612
Fees:SR 0.58
26/7/11 21:23''');
      expect(entry!.counterparty, 'سمير الحارثي');
    });

    test('a sender named among the bank and the account it came from', () {
      final entry = read('''Credit Transfer Local
Via:INMA
Amount:SR 50
To:3311
From:JANE SAMPLE
From:8820
26/8/30 00:48''');
      expect(entry!.direction, EntryDirection.credit);
      expect(entry.counterparty, 'JANE SAMPLE');
    });

    test('a shop named by "At" with no space after it', () {
      // The merchant reader wanted "at SHOP" with a space. A labelled alert
      // writes "At:SHOP", and one missing colon cost every card purchase
      // its shop name.
      final entry = read('''International Online Purchase
Traveler card:*3096
Account:*8820
Amount:36.30 USD
At:SUPERHIVE
Country:United States of America
On:2026-09-04 19:49
Transaction fee:0 USD
Rate:1
Balance:0.70 USD''');
      expect(entry!.amount.currency, 'USD');
      expect(entry.amount.minorUnits, 3630);
      // Without a stop at the end of the line the name ran on into the
      // country underneath it.
      expect(entry.counterparty, 'SUPERHIVE');
    });
  });

  group('what this still does not read, deliberately', () {
    test('a move between two of your own accounts goes to Review', () {
      // Both sides belong to the owner, and one notification cannot say
      // which of them this app is watching. Guessing would either invent
      // spending or invent income. Review is the honest answer, and the
      // person answering it has the one fact the message is missing.
      final result = const NotificationParser(currencies: {'SAR'})
          .parseDetailed(
            RawObservation(
              id: 'x',
              kind: ObservationKind.notification,
              observedAt: DateTime.utc(2026, 9, 18),
              body: '''Transfer between my accounts
Amount: 400.00 SAR
from: ***4180
To: ***2065
At: 17/09/26 17:27''',
              accountId: 'acct',
            ),
          );
      expect(result.status, ParseStatus.ambiguous);
    });

    test('the code confirming a transfer is not the transfer', () {
      // It quotes the amount of something that has not happened yet; the
      // bank sends the settlement separately. This one already worked, and
      // is here because it is the case a wider reader would break first.
      final result = const NotificationParser(currencies: {'SAR'})
          .parseDetailed(
            RawObservation(
              id: 'x',
              kind: ObservationKind.notification,
              observedAt: DateTime.utc(2026, 9, 18),
              body: '''OTP Code:4471
Reason:Local Transfer - Mobile App
Amount:300.00 SAR''',
              accountId: 'acct',
            ),
          );
      expect(result.status, ParseStatus.unsupported);
      expect(result.candidate, isNull);
    });
  });
}
