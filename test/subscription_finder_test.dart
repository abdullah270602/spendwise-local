import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/subscriptions/subscription.dart';
import 'package:spendwise/domain/subscriptions/subscription_finder.dart';

// Every payee, price and date here is invented.

var _id = 0;

SubscriptionCharge _paid(
  String payee,
  DateTime at,
  double amount, {
  String currency = 'PKR',
  String category = 'Other',
  String hint = '',
}) => SubscriptionCharge(
  hint: hint,
  id: 'c${_id++}',
  payee: payee,
  at: at,
  minor: (amount * 100).round(),
  currency: currency,
  category: category,
);

DateTime _on(int month, int day, [int hour = 9, int minute = 0]) =>
    DateTime(2031, month, day, hour, minute);

const _digital = 'Subscriptions & digital services';

void main() {
  List<Subscription> find(
    List<SubscriptionCharge> charges,
    DateTime now, [
    Map<String, bool> answers = const {},
  ]) => findSubscriptions(charges, now: now, answers: answers);

  group('is one', () {
    test('monthly, drifting with the exchange rate', () {
      final found = find([
        _paid('Spotify', _on(1, 6), 1000),
        _paid('Spotify', _on(2, 6), 1045),
        _paid('Spotify', _on(3, 6), 1012),
      ], _on(3, 20)).single;
      expect(found.name, 'Spotify');
      expect(found.key, 'spotify');
      expect(found.cycle, SubscriptionCycle.monthly);
      expect(found.state, SubscriptionState.active);
      expect(found.nextAt, DateTime(2031, 4, 6));
      expect(found.sure, isTrue);
      expect(found.minor, 101200);
      expect(found.charges, hasLength(3));
    });

    test('on a day that moves about, and says so', () {
      final found = find([
        _paid('Spotify', _on(1, 24), 1000),
        _paid('Spotify', _on(2, 27), 1000),
        _paid('Spotify', _on(3, 25), 1000),
      ], _on(4, 2)).single;
      expect(found.state, SubscriptionState.active);
      expect(found.usualDays, (24, 27));
      final steady = find([
        for (final month in [1, 2, 3]) _paid('Netflix', _on(month, 8), 700),
      ], _on(3, 20)).single;
      expect(steady.usualDays, isNull);
    });

    test('once converted and once in dollars', () {
      final found = find([
        _paid('VERCEL', _on(1, 14), 5600),
        _paid('VERCEL', _on(2, 14), 20, currency: 'USD'),
      ], _on(2, 20)).single;
      expect(found.sure, isTrue);
      expect(found.currency, 'USD');
      expect(found.nextAt, DateTime(2031, 3, 14));
    });

    test('under a name that changes, and once under none', () {
      final found = find([
        _paid('expense', _on(1, 4, 22), 700.4, category: _digital),
        _paid('Google Google', _on(2, 3), 700.9),
        _paid('Google One', _on(3, 3), 699.8),
      ], _on(3, 10)).single;
      expect(found.name, 'Google One');
      expect(found.key, 'googleone');
      expect(found.charges, hasLength(3));
    });

    test('nobody known, filed as a subscription, name cut short', () {
      final found = find([
        _paid('QUILLBARN MONT', _on(1, 9), 450, category: _digital),
        _paid('Quillbarn Monthly', _on(2, 9), 450, category: _digital),
      ], _on(2, 12)).single;
      expect(found.key, 'quillbarnmont');
      expect(found.sure, isTrue);
    });

    test('nameless throughout is only ever a guess', () {
      final charges = [
        _paid('expense', _on(1, 9), 451, category: _digital),
        _paid('Payment', _on(2, 9), 452, category: _digital),
      ];
      final found = find(charges, _on(2, 12)).single;
      expect(found.sure, isFalse);
      expect(found.name, 'Unnamed subscription');
      expect(find(charges, _on(2, 12), {found.key: false}), isEmpty);
    });

    test('two products of one store, and not its games', () {
      final found = find([
        _paid('Google Hevy Gym Log 650-', _on(1, 20), 800),
        _paid('Google Moss Diary Plus 650-', _on(1, 25), 300),
        _paid('Google Hevy Gym Log 650-', _on(2, 20), 801),
        _paid('Google Moss Diary Plus 650-', _on(2, 25), 300),
        for (final minute in [0, 8, 17])
          _paid('Google Orc Battle 650-', _on(1, 21, 23, minute), 300),
        _paid('Google Orc Battle 650-', _on(2, 21, 23), 300),
        _paid('Google Orc Battle 650-', _on(2, 22), 800),
      ], _on(2, 26));
      expect(found.map((item) => item.name), ['Hevy', 'Moss Diary Plus']);
      expect(found.map((item) => item.key), ['hevy', 'google/moss diary']);
    });

    test('two plans under one bare name keep separate, lasting keys', () {
      final first = [
        _paid('Openai', _on(1, 5), 3000),
        _paid('Openai', _on(2, 5), 3000),
      ];
      final second = [
        _paid('Openai', _on(2, 18), 900),
        _paid('Openai', _on(3, 18), 900),
      ];
      expect(find(first, _on(2, 6)).single.key, 'openai');
      final both = find([
        ...first,
        ...second,
        _paid('Openai', _on(3, 5), 3000),
      ], _on(3, 20));
      expect(
        {for (final item in both) item.minor: item.key},
        {300000: 'openai', 90000: 'openai~2031-02-18'},
      );
    });

    test('a shop, for the one thing it charges by the clock', () {
      final found = find([
        for (var day = 1; day < 28; day += 2)
          _paid(
            'Foodpanda',
            _on(1 + day % 3, day, 20, day),
            500 + day * 13,
            category: 'Food & dining',
          ),
        _paid('Foodpanda', _on(1, 24, 22, 11), 249, category: 'Food & dining'),
        _paid('Foodpanda', _on(2, 24, 22, 12), 249, category: 'Food & dining'),
      ], _on(3, 1)).single;
      expect(found.minor, 24900);
      expect(found.sure, isFalse);
    });

    test('an unknown club, at its own steady hour', () {
      final charges = [
        for (var month = 1; month < 5; month++)
          _paid(
            'Lark Squash Club',
            _on(month, 2, 6, month * 20),
            2500,
            category: 'Bills',
          ),
      ];
      expect(find(charges.sublist(0, 2), _on(2, 5)), isEmpty);
      expect(find(charges.sublist(0, 3), _on(3, 5)).single.sure, isFalse);
      expect(find(charges, _on(4, 5)).single.sure, isTrue);
    });

    test('weekly and yearly', () {
      final weekly = find([
        for (var week = 0; week < 5; week++)
          _paid('Substack', _on(1, 1 + 7 * week), 200),
      ], _on(1, 31)).single;
      expect(weekly.cycle, SubscriptionCycle.weekly);
      expect(weekly.nextAt, DateTime(2031, 2, 5));

      final yearly = find([
        _paid('Canva', DateTime(2029, 6, 3), 9000),
        _paid('Canva', DateTime(2030, 6, 3), 9400),
      ], _on(1, 1)).single;
      expect(yearly.cycle, SubscriptionCycle.yearly);
      expect(yearly.nextAt, DateTime(2031, 6, 3));
      expect(yearly.state, SubscriptionState.active);
    });

    test('a yearly fee that says so, from one charge', () {
      final found = find([
        _paid('CARD ANNUAL FEE', _on(3, 8), 1500, category: 'Fees'),
      ], _on(5, 1)).single;
      expect(found.name, 'Card Annual Fee');
      expect(found.cycle, SubscriptionCycle.yearly);
      expect(found.nextAt, DateTime(2032, 3, 8));
      expect(found.sure, isFalse);
    });

    test('one charge from a company that sells nothing else', () {
      final charges = [_paid('Spotify', _on(1, 6), 600)];
      expect(find(charges, _on(1, 9)).single.sure, isFalse);
      expect(find(charges, _on(2, 9)), hasLength(1));
      expect(find(charges, _on(2, 20)), isEmpty, reason: 'it never renewed');
    });
  });

  group('what the alert says', () {
    test('a gateway in front of the merchant', () {
      final found = find([
        _paid('Sfpy', _on(1, 13), 500, hint: 'Sfpy*netflix Pakistan'),
        _paid('Netflix', _on(2, 13), 590, hint: 'Netflix.com Los Gatos Sg'),
      ], _on(2, 20)).single;
      expect(found.name, 'Netflix');
      expect(found.charges, hasLength(2));
      expect(found.sure, isTrue);
    });

    test('the product after the company', () {
      final found = find([
        _paid('Openai', _on(1, 5), 3000),
        _paid('Openai', _on(2, 5), 3000, hint: 'Openai *Chatgpt Subscr'),
      ], _on(2, 6)).single;
      expect(found.name, 'ChatGPT');
      expect(found.key, 'openai', reason: 'an earlier answer still finds it');
      expect(found.charges, hasLength(2));
    });

    test('an entry with no name of its own', () {
      final found = find([
        _paid('expense', _on(1, 10), 750, hint: 'Google*g1ai100m Mountain Vie'),
        _paid('Google Google', _on(2, 9), 751, hint: 'Google Google*one 01M'),
        _paid('Payment', _on(2, 14), 333, hint: 'Subscription Fee Quillbarn'),
      ], _on(2, 15));
      expect(found.map((item) => (item.name, item.sure)), [
        ('Google One', true),
        ('Quillbarn', false),
      ]);
    });

    test('but a name the owner typed stands', () {
      final found = find([
        for (final month in [1, 2])
          _paid(
            'Choir Hall',
            _on(month, 5),
            700,
            hint: 'Netflix.com Los Gatos',
          ),
      ], _on(2, 6));
      expect(found.where((item) => item.name == 'Netflix'), isEmpty);
    });

    test('one Apple charge asks, several do not', () {
      final one = _paid('APPLECOMBILL', _on(1, 4), 150);
      final found = find([one], _on(1, 20)).single;
      expect(found.name, 'Apple');
      expect(found.sure, isFalse);
      final next = _paid('APPLECOMBILL', _on(2, 4), 150);
      expect(find([one, next], _on(2, 5)).single.key, found.key);
      expect(
        find([one, _paid('APPLECOMBILL', _on(1, 9), 900)], _on(1, 20)),
        isEmpty,
      );
    });
  });

  group('dates', () {
    test('the 31st survives short months', () {
      final charges = [
        _paid('Netflix', _on(1, 31), 700),
        _paid('Netflix', _on(2, 28), 700),
      ];
      expect(find(charges, _on(3, 1)).single.nextAt, DateTime(2031, 3, 31));
      charges.add(_paid('Netflix', _on(3, 31), 700));
      expect(find(charges, _on(4, 1)).single.nextAt, DateTime(2031, 4, 30));
    });

    test('a charge that ran late does not move the day', () {
      final found = find([
        _paid('Netflix', _on(1, 30), 700),
        _paid('Netflix', _on(3, 1), 700),
        _paid('Netflix', _on(3, 30), 700),
        _paid('Netflix', _on(5, 2), 700),
      ], _on(5, 3)).single;
      expect(found.charges, hasLength(4));
      expect(found.nextAt, DateTime(2031, 5, 30));
    });

    test('late, then ended', () {
      final charges = [
        _paid('Tapmad', _on(1, 11), 450),
        _paid('Tapmad', _on(2, 11), 450),
      ];
      SubscriptionState at(int month, int day) =>
          find(charges, _on(month, day)).single.state;
      expect(at(3, 11), SubscriptionState.active);
      expect(at(3, 15), SubscriptionState.active);
      expect(at(3, 16), SubscriptionState.late);
      expect(at(4, 10), SubscriptionState.late);
      expect(at(4, 11), SubscriptionState.ended);
      expect(find(charges, _on(3, 20)).single.nextAt, DateTime(2031, 3, 11));
    });

    test('soonest first, then late, then ended', () {
      final found = find([
        for (final (name, month, day) in [
          ('Netflix', 1, 3),
          ('Spotify', 3, 1),
          ('Canva', 3, 28),
          ('Figma', 4, 2),
        ]) ...[
          _paid(name, _on(month, day), 700),
          _paid(name, _on(month + 1, day), 700),
        ],
      ], _on(5, 10));
      expect(found.map((item) => item.name), [
        'Canva',
        'Figma',
        'Spotify',
        'Netflix',
      ]);
    });
  });

  group('prices', () {
    test('a rise, a double charge and a missed alert are one subscription', () {
      final found = find([
        _paid('Netflix', _on(1, 8), 800),
        _paid('Netflix', _on(2, 8), 800),
        _paid('Netflix', _on(2, 9), 800),
        _paid('Netflix', _on(4, 8), 1100),
        _paid('Netflix', _on(5, 8), 1100),
      ], _on(5, 9)).single;
      expect(found.charges, hasLength(4));
      expect(found.minor, 110000);
    });

    test('a trial comes first', () {
      final month = find([
        _paid('ElevenLabs', _on(1, 10), 280),
        _paid('ElevenLabs', _on(2, 10), 1400),
      ], _on(2, 11)).single;
      expect(month.minor, 140000);
      final week = find([
        _paid('ElevenLabs', _on(1, 10), 20),
        _paid('ElevenLabs', _on(1, 17), 1400),
      ], _on(1, 18)).single;
      expect(week.nextAt, DateTime(2031, 2, 17));
    });

    group('through a change of plan', () {
      // Half price for a month, then a smaller plan, then a bigger one taken
      // before the month was up, with credit bought beside it.
      final plans = [
        _paid('Grok Xai', _on(1, 19), 4000),
        _paid('Grok Xai', _on(2, 14), 1400),
        _paid('Grok Xai', _on(2, 19), 2200),
        _paid('Grok Xai', _on(3, 3), 1400),
        _paid('Grok Xai', _on(3, 5), 7000),
      ];

      test('down, and then up on another day', () {
        final found = find(plans, _on(3, 25)).single;
        expect(found.key, 'grok');
        expect(
          [for (final paid in found.charges) paid.minor],
          [400000, 220000, 700000],
        );
        expect(found.nextAt, DateTime(2031, 4, 5));
        // It also sells credit, so it is asked about.
        expect(found.sure, isFalse);
        expect(find(plans, _on(3, 25), {'grok': true}).single.sure, isTrue);
        expect(find(plans, _on(3, 25), {'grok': false}), isEmpty);
      });

      test('and is the same one once it renews, whatever it is called', () {
        for (final name in ['SPACEXAI', 'SpaceX AI', 'X.AI']) {
          final later = [
            ...plans,
            _paid(name, _on(4, 5), 7100),
            _paid(name, _on(5, 5), 7050),
          ];
          final found = find(later, _on(5, 8), {'grok': true}).single;
          expect(found.name, 'Grok');
          expect(found.charges, hasLength(5));
          expect(found.nextAt, DateTime(2031, 6, 5));
        }
      });

      test('one that sells nothing else is not asked about', () {
        final found = find([
          _paid('ChatGPT', _on(1, 4), 6000),
          _paid('ChatGPT', _on(2, 4), 6000),
          _paid('ChatGPT', _on(2, 15), 50000),
        ], _on(2, 20)).single;
        expect(found.charges, hasLength(3));
        expect(found.nextAt, DateTime(2031, 3, 15));
        expect(found.sure, isTrue);
      });
    });

    test('stopped and taken up again on another day is still one', () {
      final found = find([
        _paid('Netflix', _on(1, 3), 700),
        _paid('Netflix', _on(2, 3), 700),
        _paid('Netflix', _on(5, 20), 700),
      ], _on(5, 21)).single;
      expect(found.charges, hasLength(3));
      expect(found.nextAt, DateTime(2031, 6, 20));
      expect(found.key, 'netflix');
    });
  });

  group('is not one', () {
    void none(String what, List<SubscriptionCharge> charges, DateTime now) =>
        test(what, () => expect(find(charges, now), isEmpty));

    none('credit bought as it runs out', [
      _paid('Openrouter', _on(1, 21), 1500),
      _paid('Openrouter', _on(2, 21), 1500),
      _paid('Grok Xai', _on(1, 5), 1500),
      _paid('Grok Xai', _on(1, 11), 2300),
      _paid('Grok Xai', _on(1, 24), 1500),
      _paid('Grok Xai', _on(1, 27), 7000),
    ], _on(2, 22));

    none('a phone topped up every month', [
      for (var month = 1; month < 6; month++)
        _paid('ZONG PREPAID', _on(month, 7), 1000, category: 'Bills'),
    ], _on(5, 9));

    none('daily food at one price', [
      for (var day = 1; day < 60; day++)
        if (day % 3 != 0)
          _paid(
            'Fig Tree Bakery',
            DateTime(2031, 1, day, 9, day % 50),
            140,
            category: 'Food & dining',
          ),
    ], _on(3, 1));

    none('a corner shop nobody has filed', [
      for (var day = 1; day < 120; day += 4)
        _paid('Plum Corner', DateTime(2031, 1, day, 18), 100.0 + day % 7 * 45),
    ], _on(5, 1));

    none('a person paid by hand', [
      for (final (month, day, hour) in [
        (1, 1, 11),
        (2, 1, 19),
        (3, 2, 8),
        (4, 1, 22),
      ])
        _paid('Wren Tabor', _on(month, day, hour), 5000),
    ], _on(4, 5));

    none('family, however regular', [
      for (var month = 1; month < 6; month++)
        _paid('Mum', _on(month, 1), 20000, category: 'Family'),
    ], _on(5, 5));

    none('strangers who share a first name', [
      for (var month = 1; month < 6; month++)
        _paid('Wren ${'ABCDEF'[month]}lder', _on(month, 4), 129),
    ], _on(5, 5));

    none('one purchase from a store', [
      _paid('Google', _on(1, 4), 150),
    ], _on(1, 5));

    test('no payments at all', () => expect(find([], _on(1, 1)), isEmpty));
  });

  group('answers', () {
    final spotify = [
      _paid('Spotify', _on(1, 6), 600),
      _paid('Spotify', _on(2, 6), 600),
    ];

    test('no takes it off, and stays said as payments arrive', () {
      expect(find(spotify, _on(2, 7), {'spotify': false}), isEmpty);
      expect(
        find(
          [...spotify, _paid('Spotify', _on(3, 6), 600)],
          _on(3, 7),
          {'spotify': false},
        ),
        isEmpty,
      );
    });

    test('yes settles a guess', () {
      expect(
        find([spotify.first], _on(1, 9), {'spotify': true}).single.sure,
        isTrue,
      );
    });

    test('yes adds a payee seen once', () {
      final key = subscriptionKeyFor('Lark Squash Club');
      final found = find(
        [_paid('LARK SQUASH CLUB', _on(1, 9), 2500)],
        _on(1, 12),
        {key: true},
      ).single;
      expect(found.name, 'Lark Squash Club');
      expect(found.nextAt, DateTime(2031, 2, 9));
      expect(found.sure, isTrue);
    });

    test('one given before the product had a name still holds', () {
      final early = [
        _paid('Google', _on(1, 20), 800),
        _paid('Google', _on(2, 20), 800),
      ];
      final key = find(early, _on(2, 21)).single.key;
      expect(key, 'google~2031-01-20');
      final later = [...early, _paid('Google Hevy Gym', _on(3, 20), 800)];
      expect(find(later, _on(3, 21), {key: false}), isEmpty);
      expect(find(later, _on(3, 21), {key: true}).single.name, 'Hevy');
    });
  });

  test('the order payments are given in changes nothing', () {
    final charges = [
      for (var month = 1; month < 6; month++) ...[
        _paid('Openai', _on(month, 5), 3000),
        _paid('Openai', _on(month, 19), 900),
        _paid('Payment', _on(month, 12), 450, category: _digital),
      ],
    ];
    String read(List<SubscriptionCharge> from) => [
      for (final item in find(from, _on(5, 20)))
        '${item.key} ${item.charges.map((charge) => charge.id)}',
    ].join('|');
    expect(read(charges.reversed.toList()), read(charges));
  });

  test('ten thousand payments', () {
    final charges = [
      for (var i = 0; i < 10000; i++)
        _paid(
          'Shop${i % 60} Lane',
          DateTime(2021).add(Duration(hours: i * 8)),
          100 + (i * 7919) % 900,
        ),
      for (var month = 1; month < 13; month++)
        _paid('Netflix', DateTime(2029, month, 8), 700),
    ];
    final watch = Stopwatch()..start();
    expect(find(charges, DateTime(2030, 1, 2)), hasLength(1));
    // Generous: it only has to catch the work turning quadratic.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
