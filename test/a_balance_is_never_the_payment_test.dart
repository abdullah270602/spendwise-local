import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/domain.dart';

/// An alert can name the payment in a currency the ledger does not hold and
/// the balance in one it does. The only figure left to read is then the
/// balance, and it was booked as the payment: the whole account, spent.
void main() {
  ParserResult read(String body, {Set<String> holds = const {'PKR'}}) =>
      NotificationParser(currencies: holds).parseDetailed(
        RawObservation(
          id: 'one',
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 11, 11, 9),
          title: 'Bank',
          body: body,
          accountId: 'account',
          sourcePackage: 'com.example.bank',
        ),
      );

  for (final body in [
    r'You spent $20.00 at A SHOP. Your available balance is PKR 41,300.00',
    r'You spent US$20.00 at A SHOP. Your available balance is PKR 41,300.00',
    'Your card was charged £15.00 at A SHOP. Avl Bal PKR 41,300.00',
    'You paid 15.00 CHF at A SHOP. Available limit PKR 41,300.00',
    r'You spent $20.00 at A SHOP. Fee: PKR 150.00',
    r'You spent $20.00 at A SHOP. Fee: PKR 150.00. Avl Bal PKR 41,300.00',
  ]) {
    test('asks about: $body', () {
      final result = read(body);
      expect(result.candidate, isNull);
      expect(result.status, ParseStatus.ambiguous);
    });
  }

  test('and reads the payment once the ledger holds that currency', () {
    final amount = read(
      r'You spent $20.00 at A SHOP. Your available balance is PKR 41,300.00',
      holds: {'PKR', 'USD'},
    ).candidate!.amount;
    expect(amount, const Money(minorUnits: 2000, currency: 'USD'));
  });

  test('a fee that is the whole alert is still a payment', () {
    final amount = read('PKR 500.00 debited from your account as annual fee.')
        .candidate!
        .amount;
    expect(amount.minorUnits, 50000);
    expect(
      read('Your account was debited. Annual fee: PKR 500.00').candidate,
      isNotNull,
    );
  });

  group('a payment whose only money cannot be read', () {
    // It was filed as holding no amount and never seen again.
    for (final body in [
      r'You spent $20.00 at A SHOP',
      r"You've spent $20.00 at A SHOP with card 9001",
      'Your card was charged £15.00 at A SHOP',
      r'Purchase of US$12.50 at A SHOP approved',
    ]) {
      test('is asked about: $body', () {
        final result = read(body);
        expect(result.candidate, isNull);
        expect(result.status, ParseStatus.ambiguous);
      });
    }

    for (final body in [
      r'I paid $20 for the tickets',
      r'did you get charged $20 as well?',
      r'you paid $20 for that? lol',
      r'we got charged $20 each',
      r'Save $20 on your next order',
      r'Your $20 voucher is waiting',
      r'You will be charged $20.00 on 12 December',
      'Your parcel is 3 stops away',
    ]) {
      test('and is not found in: $body', () {
        final result = read(body);
        expect(result.candidate, isNull);
        expect(result.status, isNot(ParseStatus.ambiguous));
      });
    }
  });
}
