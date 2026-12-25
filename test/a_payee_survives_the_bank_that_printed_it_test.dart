import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/models/event_candidate.dart';
import 'package:spendwise/domain/models/raw_observation.dart';
import 'package:spendwise/domain/parsing/notification_parser.dart';

/// Names, measured against two months of one real ledger.
///
/// The parser was reading every alert in that ledger: an amount, a direction,
/// an account, all correct, nothing in Review that belonged anywhere else. It
/// was naming the other party in **130 of 191**. Of the rest, 37 arrived with
/// no name at all — filed under the bank that sent the alert, so nineteen
/// separate payments all read "Meezan Bank" — and 24 arrived with the name
/// plus whatever the bank had printed after it.
///
/// Two things were wrong, and the second explains the first.
///
/// **The character class was doing the stop list's job.** Every reader was
/// written as "a letter, then up to forty of `[A-Za-z.\s]`, then a stop". A
/// name containing anything outside that class — a slash, a star, a bracket,
/// a digit — could not be matched *at all*, so the reader returned nothing
/// rather than returning too much. Every one of the 37 was that: a payee with
/// a `(` after it, a merchant with a `+` phone number after it, two names
/// joined by a `/`. So the classes are generous now and the stop list decides,
/// and the stops are column separators rather than words, which is why they
/// hold across banks that share no wording at all.
///
/// **The shaped rules never saw the stop list.** A rule in the parser
/// definitions captures whatever runs between two anchors, so "sent to A
/// PAYEE* THEIR BANK from your A/C" hands over all five words whatever the
/// stop list says. That is where the 24 came from, and why the cut now
/// happens in [NotificationParser.readableName] instead: the one path every
/// reader shares.
///
/// After both: **187 named, 4 unnamed, 0 mangled**. The four are two cash
/// withdrawals and two moves between the owner's own accounts, none of which
/// has a payee to find.
///
/// Every fixture below is invented. What is real is the shape and the count.
void main() {
  String? payeeOf(String body, {String currency = 'PKR'}) {
    final result = NotificationParser(currencies: {currency}).parseDetailed(
      RawObservation(
        id: 'x',
        kind: ObservationKind.notification,
        observedAt: DateTime.utc(2026, 11, 1),
        body: body,
        accountId: 'acct',
      ),
    );
    return NotificationParser.readableName(result.candidate?.counterparty);
  }

  group('what the bank printed after the name', () {
    test('a star separates a payee from their bank', () {
      // Raast prints "PAYEE* THEIR BANK". Nineteen entries in two months
      // carried the bank's full legal name in the place a person's name goes.
      expect(
        payeeOf(
          'Transaction Alert PKR 10,000 sent to S.KARIM* SAMPLE BANK LIMITED '
          'from your UBL A/C *9003 on 18-OCT-2026 11:47 via Raast. '
          'Tx ID 1234500099. For info 111825888.',
        ),
        'S.KARIM',
      );
    });

    test('a bracket opens a bank tag, and is never inside a name', () {
      expect(
        payeeOf(
          'Sample Bank PKR 300.00 sent to A PLUS PHARMACY (MBL AC from your '
          'A/C xxx9001 on 02-Oct-2026 at 09:16 TID:100001 UAN 021111000000',
        ),
        'A PLUS PHARMACY',
      );
    });

    test('three spaces is a column, not a gap in a name', () {
      // A fixed-width receipt pads the merchant out and puts the city and
      // country in the next two columns. One space can sit inside a name;
      // three is the bank's own layout.
      expect(
        payeeOf(
          '8558 Rs 141.00 paid to  SAMPLE BAKERY        LHR CITY      PAK'
          '           on 27-10-2026 at 12:39:20. Fee: Rs 0.00, '
          'TID:100005 via Debit Card',
        ),
        'SAMPLE BAKERY',
      );
    });

    test('a long run of digits is a phone number, not part of a shop', () {
      expect(
        payeeOf(
          'Card in action You spent Rs. 1,303.81 online at Cloudflare '
          '+10000000000 Us. Zero hesitation, we love it.',
        ),
        'Cloudflare',
      );
    });

    test('a card descriptor keeps the biller, not the item', () {
      // "PROCESSOR*DESCRIPTOR" is the card-network convention, and the left
      // of it is who actually billed you.
      expect(
        payeeOf(
          'Card in action You spent Rs. 5,925.35 online at '
          'Openai *Sample Subscr +10000000001 Us.',
        ),
        'Openai',
      );
    });

    test('unless the biller is only a gateway', () {
      expect(
        payeeOf(
          'Card in action You spent Rs. 500 online at '
          'Sfpy*netflix Pakistan 000000Pk. Zero hesitation, we love it.',
        ),
        'netflix',
      );
    });

    test('a trailing preposition goes with the cut', () {
      // Cutting mid-clause leaves one behind: "A PAYEE in *******0000" cuts
      // at the star to "A PAYEE in".
      expect(
        payeeOf(
          'easypaisa Dear SAMPLE OWNER, An amount of Rs. 200.0 has been '
          'successfully sent to SAMPLE PAYEE in *******0000 via Raast '
          'Payment from your account *******0001 on 2026-11-01 at 14:35:49.',
        ),
        'SAMPLE PAYEE',
      );
    });
  });

  group('the names that could not be matched at all', () {
    test('a sender with a bank tag after them', () {
      expect(
        payeeOf(
          'Sample Bank PKR 245,500.00 received from SAMPLE SENDER '
          '(MBL ACxxx9002) to your A/C xxx9001 on 02-Nov-2026 at 18:18 '
          'TID:100003',
        ),
        'SAMPLE SENDER',
      );
    });

    test('two names joined by a slash are still a payee', () {
      expect(
        payeeOf(
          "Off it goes Rs. 400 sent to Sample Person/Other Name. "
          "Your wallet's seen better days.",
        ),
        'Sample Person/Other Name',
      );
    });

    test('the amount may sit between the verb and its preposition', () {
      // "You sent Rs. 120 to A PAYEE" -- asking for "sent to" adjacent found
      // nobody, and this is how two of the three wallets here write it.
      expect(
        payeeOf('Money sent You sent Rs. 120 to Sample Person. Generous.'),
        'Sample Person',
      );
    });
  });

  group('when "as" is the only introduction there is', () {
    test('a top-up names what it bought, not who sold it', () {
      // "debited as TELCO PREPAID 0300..." names no payee and no shop,
      // because there is neither. The word after "as" is still the only
      // description of where the money went, and without it six identical
      // top-ups in one week were all called after the bank.
      expect(
        payeeOf(
          'Sample Bank PKR 1,100.00 debited as TELCO PREPAID 03000000000 '
          'from your A/C xxx9001 on 07-Oct-2026 at 05:54 TID:100002 '
          'UAN 021111000000',
        ),
        'TELCO PREPAID',
      );
    });

    test('and a salary says what it is', () {
      expect(
        payeeOf(
          'Sample Bank PKR 75,500.00 is credited as SALARY TRANSFER in your '
          'A/C xxx9001 of SAMPLE BRANCH on 03-Nov-2026 at 15:52.',
        ),
        'SALARY TRANSFER',
      );
    });

    test('but "as" after a payee is still narration', () {
      // The trade runs the other way here, and the two never collide because
      // the narration reader is consulted only once every reader that finds a
      // payee has come back empty.
      expect(
        payeeOf(
          'Sample Bank PKR 200.00 sent to S.KARIM PK00BANKxx001 as RAAST '
          'payment from your AC# xxx9001 of SAMPLE BRANCH on 02-Oct-2026 '
          'at 09:20 TID:100004.',
        ),
        'S.KARIM',
      );
    });
  });

  test('a card charged abroad keeps the currency it was charged in', () {
    // The alert quotes two figures and only one of them is the payment: the
    // other is the balance, which happens to be in the account's own
    // currency. Reading the rupee figure would turn a three dollar charge
    // into a three thousand rupee one.
    final result = const NotificationParser(currencies: {'PKR'}).parseDetailed(
      RawObservation(
        id: 'x',
        kind: ObservationKind.notification,
        observedAt: DateTime.utc(2026, 11, 1),
        body:
            'Message from SampleWallet You spent USD 3.06 at '
            'SAMPLE MERCHANT             SAN FRANCISCO CA . '
            'Your available balance is PKR 3500.45.',
        accountId: 'acct',
      ),
    );
    final entry = result.candidate;
    expect(entry, isNotNull);
    expect(entry!.amount.currency, 'USD');
    expect(entry.amount.minorUnits, 306);
    expect(entry.direction, EntryDirection.debit);
    expect(
      NotificationParser.readableName(entry.counterparty),
      'SAMPLE MERCHANT',
    );
  });
}
