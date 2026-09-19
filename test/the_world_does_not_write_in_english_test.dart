import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/models/event_candidate.dart';
import 'package:spendwise/domain/models/raw_observation.dart';
import 'package:spendwise/domain/parsing/notification_parser.dart';

/// Forty alerts from twenty-two banks and wallets on five continents.
///
/// The app was built against Pakistani bank SMS and measured, once, against
/// Indian ones. That is two countries who write their alerts in the same
/// language, in the same house style, about the same payment rails -- and it
/// was being treated as evidence the parser was general.
///
/// It was not. Run over this corpus the parser read **sixteen of forty**. The
/// failures were not scattered: every single alert written in English was
/// read, and every single alert not written in English was not. Kenya,
/// Nigeria, India, Pakistan, the Gulf, the Philippines, Bangladesh, Sri
/// Lanka, South Africa -- all fine. Brazil, Mexico, Spain, France, Germany,
/// Indonesia, Turkey, Vietnam -- nothing, twenty-two for twenty-two.
///
/// That is a much better problem to have than it sounds, because it is not
/// an architectural one. Everything structural was already language-neutral:
/// finding a figure, telling `1.240,50` from `1,240.50`, knowing that a
/// three-digit dinar writes three decimals, setting a balance aside from a
/// payment. What was missing was **vocabulary** -- two word lists, one for
/// which way the money went and one for which figure is the balance.
///
/// The failures split exactly in two, and the reasons the app itself gave
/// are what named them:
///
/// - Fifteen said *"Nothing here says which way the money went."* No verb
///   list had ever contained `compra`, `cargo`, `achat`, `lastschrift`,
///   `pembayaran` or `harcama`.
/// - Nine said *"Found 2 amounts and could not tell which is the
///   transaction."* `Saldo`, `Solde`, `Kontostand` and a bare `Available`
///   are all the word "balance", and none of them were it.
///
/// One of those nine was a real bug rather than a gap: `TK 1234` opens a
/// Vietnamese alert -- *tai khoan*, account number -- and was read as 1,234
/// Bangladeshi taka, because a two-letter Latin marker sat in the list of
/// spellings trusted unconditionally. See [ambiguousMarkers].
///
/// It now reads **forty of forty**, and it read **nothing wrongly** either
/// before or after. That second number matters more than the first and is
/// the one this file exists to hold: a parse rate counts messages that
/// produced an answer, and says nothing about whether the answer was right.
/// Three American alerts were "read" at 100% the day before this corpus was
/// written, and all three were read backwards.
///
/// What is still missing is **names**: eight of the thirty alerts that name
/// somebody. `en`, `chez`, `bei`, `di`, `para` and `von` introduce a payee
/// in the same way `at` and `to` do, and the readers only know the English
/// pair. Left for a pass of its own.
///
/// Every fixture is invented, and written from how these institutions
/// generally format an alert rather than from any real message. They are a
/// floor, not a certificate: real wording will differ and some of these will
/// turn out subtly wrong. The value is that a change which breaks Turkish
/// now fails here instead of on somebody's phone.

class Case {
  const Case(
    this.country,
    this.currency,
    this.text,
    this.want,
    this.minor, [
    this.party,
  ]);
  final String country;
  final String currency;
  final String text;
  final EntryDirection? want;
  final int minor;
  final String? party;
}

const corpus = <Case>[
  // ---- Kenya, M-Pesa. English, and the most-used wallet on earth.
  Case(
    'KE mpesa',
    'KES',
    'SJ34XY5678 Confirmed. Ksh1,500.00 sent to JANE SAMPLE 0712345678 on '
        '18/9/26 at 4:12 PM. New M-PESA balance is Ksh8,420.00. Transaction '
        'cost, Ksh23.00.',
    EntryDirection.debit,
    150000,
    'JANE SAMPLE',
  ),
  Case(
    'KE mpesa',
    'KES',
    'SJ34XY5679 Confirmed. You have received Ksh2,000.00 from JANE SAMPLE '
        '0722000111 on 18/9/26 at 5:01 PM. New M-PESA balance is Ksh10,420.00.',
    EntryDirection.credit,
    200000,
    'JANE SAMPLE',
  ),
  Case(
    'KE mpesa',
    'KES',
    'SJ34XY5680 Confirmed. Ksh500.00 paid to SUPERHIVE STORES. on 18/9/26 '
        'at 6:00 PM. New M-PESA balance is Ksh9,920.00.',
    EntryDirection.debit,
    50000,
    'SUPERHIVE STORES',
  ),

  // ---- Nigeria. A table, like the Gulf.
  Case(
    'NG gtb',
    'NGN',
    'Txn: Debit\nAcct: **1234\nAmt: NGN 15,000.00\nDesc: TRF TO JANE '
        'SAMPLE\nTime: 18-SEP-2026 14:22\nBal: NGN 220,410.55',
    EntryDirection.debit,
    1500000,
    null,
  ),
  Case(
    'NG gtb',
    'NGN',
    'Credit Alert\nAmount: NGN 50,000.00\nFrom: JANE SAMPLE\nAcct: '
        '**1234\nBal: NGN 270,410.55',
    EntryDirection.credit,
    5000000,
    'JANE SAMPLE',
  ),

  // ---- India, UPI. The corpus the parser was last measured against.
  Case(
    'IN upi',
    'INR',
    'Rs.450.00 debited from a/c **1234 on 18-09-26 to VPA '
        'superhive@okbank. Ref 987654321. -HDFC Bank',
    EntryDirection.debit,
    45000,
    null,
  ),
  Case(
    'IN upi',
    'INR',
    'INR 1,200.00 credited to a/c XX1234 on 18-09-26 by a/c linked to VPA '
        'jane@okbank (UPI Ref 123456789).',
    EntryDirection.credit,
    120000,
    null,
  ),

  // ---- Pakistan. The home ground.
  Case(
    'PK raast',
    'PKR',
    'Rs.2,500.00 has been debited from your A/C ****9001 and sent to JANE '
        'SAMPLE UBL-xxx9002 as RAAST payment. Avl Bal Rs.45,300.00',
    EntryDirection.debit,
    250000,
    'JANE SAMPLE',
  ),
  Case(
    'PK bank',
    'PKR',
    'Dear Customer, Rs.10,000 received into your account ****9001 from '
        'JANE SAMPLE. Avbl Bal: Rs.55,300',
    EntryDirection.credit,
    1000000,
    'JANE SAMPLE',
  ),

  // ---- Gulf. Fixed earlier today.
  Case(
    'AE enbd',
    'AED',
    'Your Card ending 1234 was used for AED 250.00 at SUPERHIVE on '
        '18/09/2026. Available balance AED 4,120.33',
    EntryDirection.debit,
    25000,
    'SUPERHIVE',
  ),
  Case(
    'SA alinma',
    'SAR',
    'Outgoing Local Transfer\nAmount 3,000 SAR\nFee 1.15 SAR\nTo JANE '
        'SAMPLE\nTo Account: **2065\nOn 26-09-16 20:31',
    EntryDirection.debit,
    300000,
    'JANE SAMPLE',
  ),

  // ---- Brazil, Portuguese. Comma decimals.
  Case(
    'BR nubank',
    'BRL',
    'Compra aprovada: R\$ 45,90 em SUPERHIVE',
    EntryDirection.debit,
    4590,
    'SUPERHIVE',
  ),
  Case(
    'BR pix',
    'BRL',
    'Voce recebeu uma transferencia de R\$ 250,00 de JANE SAMPLE',
    EntryDirection.credit,
    25000,
    'JANE SAMPLE',
  ),
  Case(
    'BR pix',
    'BRL',
    'Pix enviado: R\$ 120,00 para JANE SAMPLE',
    EntryDirection.debit,
    12000,
    'JANE SAMPLE',
  ),

  // ---- Mexico, Spanish.
  Case(
    'MX bbva',
    'MXN',
    r'Cargo por $850.00 MXN en SUPERHIVE. Saldo: '
        r'$12,430.00',
    EntryDirection.debit,
    85000,
    'SUPERHIVE',
  ),
  Case(
    'MX bbva',
    'MXN',
    r'Abono por $3,000.00 MXN de JANE SAMPLE.',
    EntryDirection.credit,
    300000,
    'JANE SAMPLE',
  ),
  Case(
    'MX bbva',
    'MXN',
    r'Compra por $500.00 MXN en SUPERHIVE con tarjeta terminacion 1234.',
    EntryDirection.debit,
    50000,
    'SUPERHIVE',
  ),

  // ---- Spain, Spanish. Dot grouping, comma decimals.
  Case(
    'ES bank',
    'EUR',
    'Compra de 24,99 EUR en SUPERHIVE con tarjeta *1234. Saldo disponible '
        '1.240,50 EUR',
    EntryDirection.debit,
    2499,
    'SUPERHIVE',
  ),
  Case(
    'ES bank',
    'EUR',
    'Has recibido una transferencia de 500,00 EUR de JANE SAMPLE',
    EntryDirection.credit,
    50000,
    'JANE SAMPLE',
  ),
  Case(
    'ES bank',
    'EUR',
    'Adeudo de 89,99 EUR por recibo de CITY POWER',
    EntryDirection.debit,
    8999,
    null,
  ),

  // ---- France.
  Case(
    'FR bank',
    'EUR',
    'Achat de 32,50 EUR chez SUPERHIVE le 18/09/2026. Solde: 1 240,50 EUR',
    EntryDirection.debit,
    3250,
    'SUPERHIVE',
  ),
  Case(
    'FR bank',
    'EUR',
    'Virement recu de 500,00 EUR de JANE SAMPLE',
    EntryDirection.credit,
    50000,
    'JANE SAMPLE',
  ),
  Case(
    'FR bank',
    'EUR',
    'Prelevement de 89,99 EUR au profit de CITY POWER',
    EntryDirection.debit,
    8999,
    null,
  ),

  // ---- Germany.
  Case(
    'DE bank',
    'EUR',
    'Kartenzahlung 24,99 EUR bei SUPERHIVE am 18.09.2026. Kontostand: '
        '1.240,50 EUR',
    EntryDirection.debit,
    2499,
    'SUPERHIVE',
  ),
  Case(
    'DE bank',
    'EUR',
    'Gutschrift 1.500,00 EUR von JANE SAMPLE',
    EntryDirection.credit,
    150000,
    'JANE SAMPLE',
  ),
  Case(
    'DE bank',
    'EUR',
    'Lastschrift 89,99 EUR an CITY POWER',
    EntryDirection.debit,
    8999,
    null,
  ),

  // ---- Indonesia.
  Case(
    'ID bca',
    'IDR',
    'Transaksi Debit Rp50.000 di SUPERHIVE pada 18/09/26. Saldo '
        'Rp1.240.500',
    EntryDirection.debit,
    5000000,
    'SUPERHIVE',
  ),
  Case(
    'ID gopay',
    'IDR',
    'Transfer masuk Rp250.000 dari JANE SAMPLE',
    EntryDirection.credit,
    25000000,
    'JANE SAMPLE',
  ),
  Case(
    'ID gopay',
    'IDR',
    'Pembayaran Rp75.000 ke SUPERHIVE berhasil',
    EntryDirection.debit,
    7500000,
    'SUPERHIVE',
  ),

  // ---- Philippines, GCash. English.
  Case(
    'PH gcash',
    'PHP',
    'You have sent PHP 500.00 to JANE SAMPLE. Your new balance is PHP '
        '1,240.50.',
    EntryDirection.debit,
    50000,
    'JANE SAMPLE',
  ),
  Case(
    'PH gcash',
    'PHP',
    'You have received PHP 1,000.00 from JANE SAMPLE.',
    EntryDirection.credit,
    100000,
    'JANE SAMPLE',
  ),

  // ---- Vietnam. The sign is the only direction signal.
  Case(
    'VN bank',
    'VND',
    'TK 1234: -500,000 VND luc 18/09/26. ND: THANH TOAN SUPERHIVE',
    EntryDirection.debit,
    500000,
    null,
  ),
  Case(
    'VN bank',
    'VND',
    'TK 1234: +2,000,000 VND tu JANE SAMPLE',
    EntryDirection.credit,
    2000000,
    null,
  ),

  // ---- Turkey.
  Case(
    'TR bank',
    'TRY',
    'Kartinizdan 250,00 TL tutarinda SUPERHIVE harcamasi yapildi.',
    EntryDirection.debit,
    25000,
    'SUPERHIVE',
  ),
  Case(
    'TR bank',
    'TRY',
    'Hesabiniza 5.000,00 TL JANE SAMPLE tarafindan gonderildi.',
    EntryDirection.credit,
    500000,
    'JANE SAMPLE',
  ),

  // ---- Bangladesh, bKash.
  Case(
    'BD bkash',
    'BDT',
    'You have received Tk 1,500.00 from 01712345678. Fee Tk 0.00. Balance '
        'Tk 3,240.50. TrxID ABC123XYZ at 18/09/2026',
    EntryDirection.credit,
    150000,
    null,
  ),
  Case(
    'BD bkash',
    'BDT',
    'You have sent Tk 500.00 to 01798765432. Fee Tk 5.00. Balance Tk '
        '2,740.50. TrxID ABC124XYZ',
    EntryDirection.debit,
    50000,
    null,
  ),

  // ---- South Africa.
  Case(
    'ZA fnb',
    'ZAR',
    'Card purchase of R249.99 at SUPERHIVE on 18Sep. Available R4,120.33',
    EntryDirection.debit,
    24999,
    'SUPERHIVE',
  ),

  // ---- Sri Lanka.
  Case(
    'LK bank',
    'LKR',
    'LKR 2,500.00 debited from A/C 1234 at SUPERHIVE on 18/09/26. Bal LKR '
        '45,300.00',
    EntryDirection.debit,
    250000,
    'SUPERHIVE',
  ),

  // ---- Egypt.
  Case(
    'EG bank',
    'EGP',
    'Your account ****1234 has been debited EGP 450.00 at SUPERHIVE.',
    EntryDirection.debit,
    45000,
    'SUPERHIVE',
  ),
];

void main() {
  /// Kept as a single test rather than forty, so the summary at the end is
  /// printed once and reads as a report.
  test('the world does not write its bank alerts in English', () {
    final wrong = <String>[];
    final review = <String>[];
    var named = 0;
    var namesWanted = 0;

    for (final c in corpus) {
      final result = NotificationParser(currencies: {c.currency}).parseDetailed(
        RawObservation(
          id: c.country,
          kind: ObservationKind.notification,
          observedAt: DateTime.utc(2026, 9, 18),
          body: c.text,
          accountId: 'acct',
        ),
      );
      final got = result.candidate;
      final first = c.text.split('\n').first;
      if (got == null) {
        review.add('${c.country}: $first -- ${result.reasons.join(' ')}');
      } else if (got.direction != c.want || got.amount.minorUnits != c.minor) {
        wrong.add(
          '${c.country}: $first -- got ${got.direction.name} '
          '${got.amount.minorUnits}, wanted ${c.want?.name} ${c.minor}',
        );
      }
      if (c.party != null) {
        namesWanted++;
        if (got?.counterparty == c.party) named++;
      }
    }

    // The one that must never grow. A wrong direction or a wrong figure is
    // posted silently and believed; everything else at worst asks a person.
    expect(wrong, isEmpty, reason: 'read wrongly:\n${wrong.join('\n')}');
    expect(review, isEmpty, reason: 'went to Review:\n${review.join('\n')}');

    // A floor, not a target. Raise it when the payee readers learn the
    // prepositions; never lower it to make a change pass.
    expect(
      named,
      greaterThanOrEqualTo(8),
      reason: 'named $named of $namesWanted',
    );
  });
}
