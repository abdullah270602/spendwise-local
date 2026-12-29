import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/parsing/written_date.dart';

/// The day a message says it is about. Every message is invented.
void main() {
  final now = DateTime(2026, 12, 29, 16, 23);
  DateTime? read(String text) => readWrittenDate(text, now);

  test('the ways a bank writes a day', () {
    final day = DateTime(2026, 12, 8, 12);
    for (final written in [
      '2026-12-08',
      '08-12-2026',
      '8/12/26',
      '08.12.2026',
      '08-Dec-26',
      '08-DEC-2026',
      '8 Dec 2026',
      '8th December, 2026',
      'Dec 8, 2026',
      'December 8',
      '8 Dec',
    ]) {
      expect(
        read('PKR 2,350 paid at SAMPLE MART on $written.'),
        day,
        reason: written,
      );
    }
  });

  test('its time goes with it', () {
    expect(
      read('Paid on 08-12-2026 at 14:20:07'),
      DateTime(2026, 12, 8, 14, 20),
    );
    expect(read('08-Dec-26 02:20 PM'), DateTime(2026, 12, 8, 14, 20));
    expect(read('08-Dec-26 12:05 am'), DateTime(2026, 12, 8, 0, 5));
    expect(read('29 Dec 2026'), DateTime(2026, 12, 29, 12));
    expect(read('29 Dec 2026 23:59'), now, reason: 'never still to come');
  });

  test('without a year it is the last one there was', () {
    expect(read('on 30 Dec'), DateTime(2025, 12, 30, 12));
  });

  test('day first, unless only the other way is a day', () {
    expect(read('03/04/2026'), DateTime(2026, 4, 3, 12));
    expect(read('04/23/2026'), DateTime(2026, 4, 23, 12));
  });

  test('what is not the day of this payment is not taken', () {
    for (final text in [
      '',
      'PKR 2,350 paid at SAMPLE MART.',
      'Due 31-12-2026',
      'Card valid from 01-01-2019',
      '31-06-2026',
      'Ref 20261208114502',
      'Call 021-111-222-333',
      'Balance 1.12.265',
      'You may pay 12 at 14:20',
      'at 14:20 only',
    ]) {
      expect(read(text), isNull, reason: text);
    }
    expect(
      read('Due 31-12-2026. Paid 08-12-2026.'),
      DateTime(2026, 12, 8, 12),
      reason: 'the first that has been',
    );
  });
}
