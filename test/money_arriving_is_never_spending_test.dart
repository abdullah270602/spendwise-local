import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/models/event_candidate.dart';
import 'package:spendwise/domain/models/raw_observation.dart';
import 'package:spendwise/domain/parsing/notification_parser.dart';

/// Four English idioms the direction word list had no answer for.
///
/// The parser decides which way money went by looking for a verb, and the
/// list of verbs was built from Pakistani and Indian bank wording. Run over
/// a set of American and British alerts, most of what it could not read went
/// to Review, which is the safe failure. Three did something worse: they
/// were read confidently, and backwards.
///
/// A wrong direction is the one error this app must not make. Money arriving
/// booked as money spent is wrong twice over -- it invents spending that
/// never happened and hides income that did -- and it is wrong silently,
/// because a confident read never asks anybody.
///
/// None of these are American or British as such. They are ordinary English,
/// and any wallet could send them.
///
/// The fixtures are invented.
void main() {
  EventCandidate? read(String text, String currency) =>
      NotificationParser(currencies: {currency}).parse(
        RawObservation(
          id: 'x',
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 9, 18),
          body: text,
          accountId: 'acct',
        ),
      );

  group('the pronoun after the verb is the direction', () {
    test('you paid somebody is money leaving', () {
      final entry = read(r'You paid Jane Sample $45.00', 'USD');
      expect(entry!.direction, EntryDirection.debit);
    });

    test('somebody paid you is money arriving', () {
      // Same verb, opposite direction, and nothing else in the sentence to
      // tell them apart. Every payment a friend sent the owner was being
      // filed as the owner's own spending.
      final entry = read(r'Jane Sample paid you $30.00', 'USD');
      expect(entry, isNotNull);
      expect(entry!.direction, EntryDirection.credit);
      expect(entry.amount.minorUnits, 3000);
    });

    test('somebody sent you is money arriving', () {
      final entry = read(r'Jane Sample sent you $75.00.', 'USD');
      expect(entry!.direction, EntryDirection.credit);
    });

    test('you sent somebody is still money leaving', () {
      final entry = read(
        r'You sent $200.00 to Jane Sample. Your payment is complete.',
        'USD',
      );
      expect(entry!.direction, EntryDirection.debit);
    });
  });

  test('a salary paid into an account is not a purchase', () {
    // The same trap wearing a preposition, and the most expensive instance
    // of it: this is the largest single credit most people receive, and it
    // was being booked as the largest single purchase of their month.
    final entry = read(
      'Your salary of £2,800.00 has been paid into your account.',
      'GBP',
    );
    expect(entry, isNotNull);
    expect(entry!.direction, EntryDirection.credit);
    expect(entry.amount.minorUnits, 280000);
  });

  test('a deposit is money arriving even when nothing was deposited', () {
    // "Deposited" was a direction word and "a deposit of" was not. An alert
    // writes the noun, so the message had no direction at all and went to
    // Review -- safe, but it is a plain statement of what happened.
    final entry = read(
      r'A deposit of $2,450.00 was posted to your account ending in 1234 '
          'on 09/13/26.',
      'USD',
    );
    expect(entry!.direction, EntryDirection.credit);
    expect(entry.amount.minorUnits, 245000);
  });

  test('money that has left your account has left your account', () {
    // A bank that never uses the word "debited" still says where the money
    // went, in a sentence nobody could mistake.
    final entry = read(
      'A payment of £300.00 has left your account ending 1234.',
      'GBP',
    );
    expect(entry!.direction, EntryDirection.debit);
    expect(entry.amount.minorUnits, 30000);
  });

  test('a withdrawal is still a withdrawal', () {
    // Guarding the pair above: "deposit of" must not have made every
    // "withdrawal of" read both ways at once.
    final entry = read(
      r'A withdrawal of $80.00 was posted to your account ending in 1234.',
      'USD',
    );
    expect(entry!.direction, EntryDirection.debit);
  });
}
