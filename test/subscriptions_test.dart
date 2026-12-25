import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/subscriptions/subscription.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

class _Model extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Model(this.transactions);

  @override
  List<TransactionViewData> transactions;
  final stored = <String, String>{};

  @override
  String? viewPreference(String key) => stored[key];
  @override
  void setViewPreference(String key, String value) => stored[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _today = DateTime.now();

TransactionViewData _entry(
  String title,
  int monthsAgo, {
  TransactionKind kind = TransactionKind.expense,
  String category = 'Other',
  String? debtId,
  String said = '',
}) => TransactionViewData(
  id: '$title$monthsAgo$kind$debtId',
  title: title,
  subtitle: '',
  amount: const MoneyViewData(-70000),
  kind: kind,
  // Early in the month, so that no month is too short for it.
  occurredAt: DateTime(_today.year, _today.month - monthsAgo, 1, 9),
  category: category,
  debtId: debtId,
  evidence: [
    if (said.isNotEmpty)
      EvidenceViewData(
        id: said,
        sourceLabel: '',
        observedAt: _today,
        state: EvidenceState.accepted,
        body: said,
      ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only spending counts', () {
    final model = _Model([
      for (final ago in [1, 0]) ...[
        _entry('Netflix', ago),
        _entry('Spotify', ago, kind: TransactionKind.transfer),
        _entry('Canva', ago, kind: TransactionKind.income),
        _entry('Figma', ago, debtId: 'loan'),
        _entry('Notion', ago, category: 'Balance adjustment'),
      ],
    ]);
    expect(model.subscriptions.single.name, 'Netflix');
  });

  test('the alert names what the entry could not', () {
    final model = _Model([
      _entry('Sfpy', 1, said: 'You spent Rs. 700 online at Sfpy*netflix Xx.'),
      _entry('Payment', 0, said: 'You spent Rs. 700 online at Netflix +# Us.'),
    ]);
    final found = model.subscriptions.single;
    expect(found.name, 'Netflix');
    expect(found.charges, hasLength(2));
  });

  test('worked out once until something changes', () {
    final model = _Model([_entry('Netflix', 1), _entry('Netflix', 0)]);
    final first = model.subscriptions;
    expect(identical(model.subscriptions, first), isTrue);

    model.answerSubscription('netflix', false);
    expect(model.subscriptions, isEmpty);
    model.answerSubscription('netflix', true);
    expect(model.subscriptions, hasLength(1));

    model.transactions = [_entry('Spotify', 0)];
    expect(model.subscriptions.single.name, 'Spotify');
  });

  test('a damaged answer is no answer', () {
    final model = _Model([_entry('Netflix', 1), _entry('Netflix', 0)]);
    model.stored['subscription_answers'] = '{"netflix":';
    expect(model.subscriptions, hasLength(1));
  });

  test('answers are kept by the real ledger, one beside another', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    final controller = SpendWiseController.forTests(ledger);
    addTearDown(controller.dispose);
    controller
      ..answerSubscription('netflix', false)
      ..answerSubscription('spotify', true);
    expect(
      controller.viewPreference('subscription_answers'),
      '{"netflix":false,"spotify":true}',
    );
    expect(controller.subscriptions, isEmpty);
  });

  group('cancelled', () {
    String day(DateTime at) => at.toIso8601String().substring(0, 10);
    void saidOn(_Model model, String key, DateTime at) {
      model.answerSubscription(key, true);
      model.stored['subscription_cancelled'] = '{"$key":["${day(at)}"]}';
    }

    DateTime month(int ago, [int on = 1]) =>
        DateTime(_today.year, _today.month - ago, on);

    test('is over at once, and undone at once', () {
      final model = _Model([
        for (final ago in [2, 1, 0]) _entry('Netflix', ago),
      ]);
      expect(model.subscriptions.single.state, SubscriptionState.active);
      model.cancelSubscription('netflix');
      expect(model.subscriptions.single.state, SubscriptionState.ended);
      expect(model.subscriptions.single.charges, hasLength(3));
      expect(
        model.subscriptionCancelledOn('netflix'),
        DateTime(_today.year, _today.month, _today.day),
      );
      model.cancelSubscription('netflix', undo: true);
      expect(model.subscriptions.single.state, SubscriptionState.active);
      expect(model.subscriptionCancelledOn('netflix'), isNull);
    });

    test('a payment on the day it was said is the last one', () {
      final model = _Model([
        for (final ago in [2, 1, 0]) _entry('Netflix', ago),
      ]);
      saidOn(model, 'netflix', month(0));
      expect(model.subscriptions.single.state, SubscriptionState.ended);
    });

    test('a payment after that brings it back', () {
      final model = _Model([
        for (final ago in [2, 1, 0]) _entry('Netflix', ago),
      ]);
      saidOn(model, 'netflix', month(1, 5));
      final item = model.subscriptions.single;
      expect(item.state, SubscriptionState.active);
      expect(
        chargedSince(item.charges, month(1, 5))!.at,
        _entry('', 0).occurredAt,
      );
      // Cancelled again, and that taken back: the earlier word still stands.
      model.cancelSubscription('netflix');
      expect(model.subscriptions.single.state, SubscriptionState.ended);
      model.cancelSubscription('netflix', undo: true);
      expect(model.subscriptionCancelledOn('netflix'), month(1, 5));
      expect(model.subscriptions.single.state, SubscriptionState.active);
    });

    test('so does one that comes after months of nothing', () {
      final model = _Model([
        for (final ago in [9, 8, 7, 0]) _entry('Netflix', ago),
      ]);
      saidOn(model, 'netflix', month(7, 20));
      final item = model.subscriptions.single;
      expect(item.state, SubscriptionState.active);
      expect(item.charges, hasLength(4));
      expect(item.nextAt, month(-1));
    });

    test('is held to while the finder learns a fuller name', () {
      final before = [
        _entry('Google', 2, category: 'Subscriptions & digital services'),
        _entry('Google', 1, category: 'Subscriptions & digital services'),
      ];
      final model = _Model(before);
      final key = model.subscriptions.single.key;
      saidOn(model, key, month(1, 5));
      expect(model.subscriptions.single.state, SubscriptionState.ended);
      model.transactions = [
        ...before,
        _entry(
          'Google',
          0,
          category: 'Subscriptions & digital services',
          said: 'You spent Rs. 700 online at Google*youtube Xx.',
        ),
      ];
      final item = model.subscriptions.single;
      expect(item.key, key);
      expect(chargedSince(item.charges, month(1, 5)), isNotNull);
      expect(item.state, SubscriptionState.active);
    });

    test('damaged words are no words', () {
      final model = _Model([_entry('Netflix', 1), _entry('Netflix', 0)]);
      for (final bad in ['{', '{"netflix":["soon"]}', '{"netflix":[]}']) {
        model.stored['subscription_cancelled'] = bad;
        expect(model.subscriptions.single.state, SubscriptionState.active);
      }
    });
  });

  test('an answer taken back leaves the guess a guess', () {
    final model = _Model([_entry('Netflix', 0)]);
    expect(model.subscriptions.single.sure, isFalse);
    model.answerSubscription('netflix', true);
    expect(model.subscriptions.single.sure, isTrue);
    model.answerSubscription('netflix', true, undo: true);
    expect(model.subscriptions.single.sure, isFalse);
  });
}
