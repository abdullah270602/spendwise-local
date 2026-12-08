import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/models/event_candidate.dart';
import 'package:spendwise/domain/models/raw_observation.dart';
import 'package:spendwise/domain/parsers/pakistan/default_parsers.dart';
import 'package:spendwise/domain/parsing/notification_parser.dart';
import 'package:spendwise/domain/parsing/parser_definition.dart';

/// The SadaPay complaint, and the reason a green suite did not catch it.
///
/// "JONATHAN SAMPLE WINTER sent you PKR 5,000" is money arriving. The parser
/// booked it as money leaving, at 0.9 confidence, which posts without asking.
///
/// Two separate faults made it, and either alone would have been caught:
///
/// **The shaped debit rule had no guard.** `pk.generic.debit` matched
/// `(?:debited|paid|sent)` with no word boundary and no "not followed by
/// you". The fallback's word list has had that guard since the day a salary
/// was booked as a purchase — but a shaped rule runs first, so the fallback
/// never got the chance to be right.
///
/// **The phone and the suite ran different parsers.** The registry was built
/// `ORDER BY is_builtin, id`, so the device tried `pk.card.purchase`,
/// `pk.generic.credit`, `pk.generic.debit`, `pk.ibft` — alphabetical, with
/// the most specific reader last. Tests build a registry straight from the
/// shipped list, which is ordered by specificity. A test of a shaped rule
/// therefore proved nothing about the device.
///
/// The second fault is why this looked random. `pk.generic.credit` scans
/// `\D{0,30}` from its verb to the amount, and that window is the sender's
/// name plus eleven characters. A short name fitted and read as a credit; a
/// long one overflowed and fell through to the debit rule:
///
/// - `JANE SAMPLEWOOD` — 15 characters — arrived as a credit.
/// - `JONATHAN SAMPLE WINTER` — 22 — arrived as a debit.
///
/// Same wallet, same sentence, opposite answers, decided by how long your
/// friend's name is.
///
/// Every case below runs in both orders, because "it works in one of them"
/// is exactly the state this shipped in.
void main() {
  /// Alphabetical by id — what the database used to hand back.
  final byId = [...pakistanParserDefinitions]
    ..sort((a, b) => a.id.compareTo(b.id));

  final orders = <String, List<ParserDefinition>>{
    'shipped order': pakistanParserDefinitions,
    'alphabetical order': byId,
  };

  EventCandidate? read(String body, List<ParserDefinition> definitions) =>
      NotificationParser(registry: ParserRegistry(definitions)).parse(
        RawObservation(
          id: 'x',
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 12, 1),
          body: body,
          accountId: 'acct',
        ),
      );

  orders.forEach((name, definitions) {
    group(name, () {
      test('a long sender name is still money arriving', () {
        final entry = read(
          'Money Received SAMPLE LONG SENDER NAME sent you PKR 5000',
          definitions,
        );
        expect(entry, isNotNull);
        expect(entry!.direction, EntryDirection.credit);
        expect(entry.amount.minorUnits, 500000);
      });

      test('and so is a short one', () {
        final entry = read(
          'Money Received A SENDER sent you PKR 5000',
          definitions,
        );
        expect(entry!.direction, EntryDirection.credit);
      });

      test('"you sent" is still money leaving', () {
        final entry = read(
          'Off it goes You sent PKR 1,200 to A PAYEE from your wallet',
          definitions,
        );
        expect(entry!.direction, EntryDirection.debit);
      });

      test('a salary paid into the account is money arriving', () {
        final entry = read(
          'Sample Bank PKR 75,500.00 is credited as SALARY TRANSFER in '
          'your A/C xxx9001',
          definitions,
        );
        expect(entry!.direction, EntryDirection.credit);
      });

      test('an unpaid notice is not a payment', () {
        // "paid" with no word boundary matched inside "unpaid", so a demand
        // for money posted as money already gone.
        final result = NotificationParser(registry: ParserRegistry(definitions))
            .parseDetailed(
              RawObservation(
                id: 'x',
                kind: ObservationKind.notification,
                observedAt: DateTime.utc(2026, 12, 1),
                body:
                    'Unpaid challan Rs. 2,000 is pending against your '
                    'vehicle. Settle it to avoid further action.',
                accountId: 'acct',
              ),
            );
        expect(result.candidate, isNull);
      });
    });
  });

  group('nothing settled, nothing posted', () {
    const parser = NotificationParser();
    ParseStatus statusOf(String body) => parser
        .parseDetailed(
          RawObservation(
            id: 'x',
            kind: ObservationKind.notification,
            observedAt: DateTime.utc(2026, 12, 1),
            body: body,
            accountId: 'acct',
          ),
        )
        .status;

    test('a declined card is not a purchase', () {
      expect(
        statusOf('Your card was declined for Rs. 4,500 at A SHOP.'),
        ParseStatus.ambiguous,
      );
    });

    test('a failed transfer is not a payment', () {
      expect(
        statusOf('Transaction failed: Rs. 2,000 could not be sent to A PAYEE.'),
        ParseStatus.ambiguous,
      );
    });

    test('a reversal is not a second debit', () {
      // The dangerous one. A refund arriving as more spending is wrong
      // twice: the original charge stays, and the money coming back is
      // counted as going out again.
      expect(
        statusOf('Rs. 500 sent to A PAYEE has been reversed to your account.'),
        ParseStatus.ambiguous,
      );
    });

    test('a request for money is not money received', () {
      expect(
        statusOf('You received a payment request of Rs. 500 from A PAYEE'),
        ParseStatus.ambiguous,
      );
    });

    test('but a fee charged for failures is a real charge', () {
      // Named after the failures it is charging for, and the money really
      // did leave. A bare "failed" in the gate would have swallowed it.
      final entry = read(
        'You have paid Failed Int. Transactions Fees of Rs. 333.46',
        pakistanParserDefinitions,
      );
      expect(entry, isNotNull);
      expect(entry!.direction, EntryDirection.debit);
      expect(entry.amount.minorUnits, 33346);
    });
  });

  group('an advert is not an expense', () {
    test('a spending threshold is not a sum anybody was charged', () {
      // Booked as a PKR 500 expense on a real ledger: the only figure in
      // the message, with "purchases" supplying the direction.
      final result = const NotificationParser().parseDetailed(
        RawObservation(
          id: 'x',
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 12, 1),
          body:
              'Your online shopping could score a win! Your ad spends and '
              'gaming purchases count. Pay with SampleWallet (Rs. 500+) to '
              'unlock your prize card.',
          accountId: 'acct',
        ),
      );
      expect(result.candidate, isNull);
    });
  });

  group('a name is not cut inside a word', () {
    String? nameOf(String body) => NotificationParser.readableName(
      read(body, pakistanParserDefinitions)?.counterparty,
    );

    test('"as" does not stop a payee whose surname starts with "as"', () {
      expect(
        nameOf(
          "Off it goes Rs. 110 sent to Sample Ashton. Your wallet's "
          'seen better days.',
        ),
        'Sample Ashton',
      );
    });

    test('"in" does not stop a payee whose surname starts with "in"', () {
      expect(
        nameOf('Off it goes Rs. 110 sent to Sample Ingram.'),
        'Sample Ingram',
      );
    });

    test('a narrated charge does not keep "from your"', () {
      expect(
        nameOf(
          'Sample Bank PKR 120.00 debited as SMS ALERT ANNUAL FEE from '
          'your A/C xxx9001 on 02-Dec-2026',
        ),
        'SMS ALERT ANNUAL FEE',
      );
    });

    test('and a payee does not keep the wallet they bank with', () {
      expect(
        nameOf(
          'Sample Bank PKR 500.00 sent to A SAMPLE PAYEE with easypaisa '
          'account 03001234567 on 02-Dec-2026',
        ),
        'A SAMPLE PAYEE',
      );
    });
  });
}
