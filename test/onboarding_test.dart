import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/onboarding/onboarding_figures.dart';
import 'package:spendwise/features/onboarding/onboarding_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'support/backup.dart';
import 'support/fonts.dart';
import 'support/money.dart';

/// First run is the only screen every single person sees, and the only one
/// they see before they trust the app with anything. It is also the easiest
/// place in an app for prose to creep back in, so the word budget is a test
/// rather than an intention.
void main() {
  Future<_Recorder> pump(
    WidgetTester tester, {
    Size size = const Size(360, 640),
    _Recorder? model,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final viewModel = model ?? _Recorder();
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: OnboardingScreen(viewModel: viewModel),
      ),
    );
    return viewModel;
  }

  Future<void> tapOn(WidgetTester tester, String label) async {
    // The last card is longer than the smallest phone.
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('it opens by showing the app doing its job', (tester) async {
    await pump(tester);

    // No welcome, no mission statement, no privacy essay: the demo is the
    // pitch. The three cut explainer pages must not have crept back.
    expect(
      find.text('Your bank already tells you everything.'),
      findsOneWidget,
    );
    expect(find.text('Valley Mart'), findsOneWidget);
    expect(find.textContaining('cannot go online'), findsNothing);
  });

  testWidgets('a backup can be brought back before anything is set up', (
    tester,
  ) async {
    final model = FakeKeeper();
    Future<void> show({VoidCallback? onDone}) => tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: SpendWiseTheme.dark,
        home: OnboardingScreen(viewModel: model, onDone: onDone),
      ),
    );
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show();
    await tapOn(tester, 'I have a backup');
    expect(find.text('Bring everything back'), findsOneWidget);

    await show(onDone: () {});
    await tester.pumpAndSettle();
    expect(find.text('I have a backup'), findsNothing, reason: 'a replay');
  });

  testWidgets('it is six cards, and each one changes something', (
    tester,
  ) async {
    await pump(tester);
    await tapOn(tester, 'Set it up');
    expect(find.text('Done. It can see your alerts.'), findsOneWidget);

    await tapOn(tester, 'Next');
    expect(find.text('Which apps talk about money?'), findsOneWidget);

    await tapOn(tester, 'Next');
    expect(find.text('What name is on your alerts?'), findsOneWidget);
    // More than one name variant is common and the field cannot be guessed
    // at: showing a comma in the example is not the same as saying you may
    // use one.
    expect(find.text('Several? Use commas.'), findsOneWidget);

    // The name is optional, and the button is where it says so: nothing has
    // been typed, so the way forward is worded as skipping rather than as
    // completing something.
    expect(find.text('Skip for now'), findsOneWidget);
    await tapOn(tester, 'Skip for now');
    expect(find.text('What is your home currency?'), findsOneWidget);
    // Both answers are given already, so going on is enough.
    await tapOn(tester, 'Next');
    expect(find.text('Add as many as you like.'), findsOneWidget);

    // Six cards and then out: nothing further to page to.
    expect(find.text('Next'), findsNothing);
    expect(find.text('Open SpendWise'), findsOneWidget);
  });

  testWidgets('a name typed at setup is kept, and reconciles', (tester) async {
    // It reaches storage only when the card is left. Anything else is a
    // database write per keystroke.
    final model = _NameRecorder();
    await pump(tester, model: model);
    for (final label in ['Set it up', 'Next', 'Next']) {
      await tapOn(tester, label);
    }
    await tester.enterText(find.byType(TextField), 'AMINA R KHAN, A KHAN');
    await tester.pumpAndSettle();

    // Typing changes what the button offers to do.
    expect(find.text('Skip for now'), findsNothing);
    await tapOn(tester, 'Next');

    expect(model.ownNamesSet, ['AMINA R KHAN', 'A KHAN']);
  });

  testWidgets('an empty name is not stored as one', (tester) async {
    // A stray space must not become a name that matches every counterparty
    // it is asked about.
    final model = _NameRecorder();
    await pump(tester, model: model);
    for (final label in ['Set it up', 'Next', 'Next']) {
      await tapOn(tester, label);
    }
    await tester.enterText(find.byType(TextField), '   ,  ');
    await tester.pumpAndSettle();
    expect(find.text('Skip for now'), findsNothing);
    await tapOn(tester, 'Next');

    expect(model.ownNamesSet, isNull, reason: 'nothing worth storing');
  });

  testWidgets('the permission card names the warning before Android does', (
    tester,
  ) async {
    await pump(tester, model: _Recorder(access: false));
    await tapOn(tester, 'Set it up');

    expect(find.text('Android is about to warn you.'), findsOneWidget);
    expect(
      find.textContaining('reads only the apps you pick next'),
      findsOneWidget,
    );
    // The figure carries the claim the two bullet lines used to.
    expect(find.text('Nothing leaves the phone'), findsOneWidget);
    // And the dead end a sideloaded build walks into.
    expect(find.textContaining('Allow restricted settings'), findsOneWidget);
  });

  testWidgets('it ends on a result, not on a list of chores', (tester) async {
    final model = await pump(tester);
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }

    // The old last page enumerated five unfinished things. Nothing here may
    // read as an unticked box.
    expect(find.text('No app lock'), findsNothing);
    expect(find.text('Your name is not set'), findsNothing);

    expect(model.completed, isFalse);
    await tester.tap(find.text('Open SpendWise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(model.completed, isTrue);
  });

  testWidgets('the filled button adds the account it is sitting under', (
    tester,
  ) async {
    // The card is headed "Where should it all land?", the name arrives
    // pre-filled, and the way out is a full-bleed filled button while saving
    // is an outlined one a third of its width. Tapping the obvious one used
    // to leave with the whole form still in it and say nothing -- and the
    // state it left behind, an account-less ledger, is the one Review then
    // complains about.
    // Tall enough that the whole card is on screen at once: the open form
    // pushes the finishing button past the fold on a 640 view.
    final model = await pump(
      tester,
      size: const Size(390, 1400),
      model: _Recorder(accounts: const []),
    );
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    await tester.enterText(
      find.widgetWithText(TextField, 'Last digits'),
      '7314',
    );
    await tester.pump();

    await tester.tap(find.text('Open SpendWise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(model.added, [
      'Everyday',
    ], reason: 'the account in the form was typed in to be kept');
    expect(model.completed, isTrue);
  });

  testWidgets('and leaves without one when nothing was typed', (tester) async {
    // The other half: an empty form is not an account, and clearing the name
    // is how somebody says they will do this later.
    final model = await pump(
      tester,
      size: const Size(390, 1400),
      model: _Recorder(accounts: const []),
    );
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    await tester.enterText(find.widgetWithText(TextField, 'Name'), '');
    await tester.pump();

    await tester.tap(find.text('Open SpendWise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(model.added, isEmpty);
    expect(model.completed, isTrue);
  });

  testWidgets('nothing off the golden path is asked for', (tester) async {
    await pump(tester);
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    // A PIN and your own name matter, but not before the app has done
    // anything for you. Both live in Settings now.
    expect(find.textContaining('PIN'), findsNothing);
    expect(find.textContaining('your bank writes it'), findsNothing);
  });

  testWidgets('an account can be attached to the app that speaks for it', (
    tester,
  ) async {
    // The half of setup that decides whether an alert ever finds its way
    // home. It used to be three screens deep in Settings.
    await pump(tester, model: _Recorder(accounts: const []));
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    expect(find.text('Which app tells you about it?'), findsOneWidget);
    expect(find.text('Meezan Bank'), findsOneWidget);
    // And what the money is worth today, which no alert can tell you.
    expect(find.widgetWithText(TextField, 'Balance now'), findsOneWidget);
  });

  testWidgets('you can keep adding accounts, not just the one', (tester) async {
    await pump(tester);
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    // One already exists, so the form is folded away behind an offer.
    expect(find.text('Add another account'), findsOneWidget);
    expect(find.text('Which app tells you about it?'), findsNothing);

    await tapOn(tester, 'Add another account');
    expect(find.text('Which app tells you about it?'), findsOneWidget);
    expect(find.text('Add it'), findsOneWidget);

    await tapOn(tester, 'Cancel');
    expect(find.text('Add another account'), findsOneWidget);
  });

  testWidgets('an account with nothing watching it says so', (tester) async {
    await pump(tester);
    for (final label in ['Set it up', 'Next', 'Next', 'Skip for now', 'Next']) {
      await tapOn(tester, label);
    }
    // Silently listing an account that can never receive an alert is how
    // somebody finishes setup with an app that does nothing.
    expect(find.text('No app attached yet'), findsOneWidget);
  });

  testWidgets('every card lays out on a small screen', (tester) async {
    await pump(tester, size: const Size(320, 560));
    for (final label in ['Set it up', 'Next', 'Next']) {
      expect(tester.takeException(), isNull);
      await tapOn(tester, label);
    }
    expect(tester.takeException(), isNull);
  });

  group('the home currency', () {
    const walk = ['Set it up', 'Next', 'Next', 'Skip for now'];

    Future<SpendWiseController> open(
      WidgetTester tester, {
      Size size = const Size(360, 1100),
      double text = 1,
      bool still = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final model = SpendWiseController.forTests(
        LocalLedger.openInMemoryForTests(),
      );
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: ListenableBuilder(
            listenable: model,
            builder: (_, _) =>
                OnboardingScreen(viewModel: model, onDone: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return model;
    }

    /// Android has not been asked yet, so the second card is skipped too.
    Future<void> to(WidgetTester tester, int card) async {
      for (var i = 0; i < card; i++) {
        await tester.tap(find.byKey(const ValueKey('onboarding-next')));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('going on keeps rupees and shows every currency', (
      tester,
    ) async {
      final model = await open(tester);
      await to(tester, walk.length + 1);
      expect(model.uiViewPreference('home_currency'), 'PKR');
      expect(model.homeShowsAllCurrencies, isTrue);
    });

    testWidgets('both answers show at once, and survive going back', (
      tester,
    ) async {
      final model = await open(tester);
      await to(tester, walk.length);
      expect(find.text(joined('PKR 134,200')), findsOneWidget);
      await tapOn(tester, 'USD');
      expect(find.text('Only USD'), findsOneWidget);
      double size(String words) =>
          tester.getSize(find.text(joined(words))).height;
      expect(size('USD 2,740'), greaterThan(size('PKR 134,200')));
      await tapOn(tester, 'Only USD');
      expect(find.text(joined('PKR 134,200')), findsNothing);
      expect(model.homeCurrency, 'PKR', reason: 'nothing until it is left');

      await tapOn(tester, 'Next');
      expect(
        (model.homeCurrency, model.homeShowsAllCurrencies),
        ('USD', false),
      );
      await tester.drag(find.byType(PageView), const Offset(320, 0));
      await tester.pumpAndSettle();
      expect(find.text('What is your home currency?'), findsOneWidget);
      expect(find.text(joined('USD 2,740')), findsOneWidget);
      expect(find.text(joined('PKR 134,200')), findsNothing);
    });

    testWidgets('the first account follows it until told otherwise', (
      tester,
    ) async {
      final model = await open(tester);
      await to(tester, walk.length + 1);
      String prefix() => tester
          .widget<TextField>(find.widgetWithText(TextField, 'Balance now'))
          .decoration!
          .prefixText!;
      Future<void> home(String code) async {
        await tester.drag(find.byType(PageView), const Offset(320, 0));
        await tester.pumpAndSettle();
        await tapOn(tester, code);
        await tapOn(tester, 'Next');
      }

      expect(prefix(), 'PKR  ');
      await home('SAR');
      expect(prefix(), 'SAR  ');
      expect(find.textContaining('SAR 2,450.00 debited'), findsOneWidget);
      await tapOn(tester, 'USD');
      expect(prefix(), 'USD  ');
      expect(model.homeCurrency, 'SAR', reason: 'one account is not a home');
      await home('PKR');
      expect(prefix(), 'USD  ');

      await tester.enterText(
        find.widgetWithText(TextField, 'Balance now'),
        '2400',
      );
      await tapOn(tester, 'Add it');
      final account = model.accounts.firstWhere((it) => !it.isCash);
      expect((account.currency, account.balance.currency), ('USD', 'USD'));
      expect(account.balance.minorUnits, 240000);
      expect(model.homeCurrency, 'PKR');
    });

    for (final still in [false, true]) {
      testWidgets('it fits at twice the text, ${still ? 'still' : 'moving'}', (
        tester,
      ) async {
        await tester.runAsync(loadGlaze);
        await open(tester, size: const Size(360, 640), text: 2, still: still);
        await to(tester, walk.length);
        for (final code in ['USD', 'SAR', 'PKR', 'USD']) {
          await tester.ensureVisible(find.text(code).first);
          await tester.tap(find.text(code).first);
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();
        expect(find.text('Only USD'), findsOneWidget);
        await to(tester, 1);
        expect(find.text('Where should it all land?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('attaching an app to an account', () {
    const apps = [
      SourceViewData(
        packageName: 'com.meezan.app',
        label: 'Meezan Bank',
        enabled: true,
      ),
      SourceViewData(
        packageName: 'com.google.android.apps.messaging',
        label: 'Messages',
        enabled: true,
      ),
    ];

    Future<Set<String>> pumpChips(WidgetTester tester) async {
      final picked = <String>{};
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SourceChips(
                sources: apps,
                selected: picked,
                isShared: (package) => package.contains('messaging'),
                onToggle: (package) => setState(() {
                  picked.contains(package)
                      ? picked.remove(package)
                      : picked.add(package);
                }),
              ),
            ),
          ),
        ),
      );
      return picked;
    }

    testWidgets('a bank app can be attached', (tester) async {
      final picked = await pumpChips(tester);
      await tester.tap(find.text('Meezan Bank'));
      await tester.pumpAndSettle();
      expect(picked, {'com.meezan.app'});
    });

    testWidgets('an app that carries every bank cannot be', (tester) async {
      // The router deliberately ignores such a binding, because it is how
      // every bank's SMS once ended up filed under one account. A control
      // that quietly does nothing is worse than one that says why.
      final picked = await pumpChips(tester);
      await tester.tap(find.text('Messages'));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(
        find.textContaining('carry every bank'),
        findsOneWidget,
        reason: 'the rule has to be stated where it applies',
      );
    });
  });

  test('the whole flow stays inside its word budget', () {
    // Elite consumer onboarding is often longer than this in screens and an
    // order of magnitude shorter in words; people read roughly a fifth of
    // what is on a screen. The previous version carried about 660 words,
    // which is close to three minutes of reading before any value at all.
    final words = _onboardingCopy
        .expand((line) => line.split(RegExp(r'\s+')))
        .where((word) => word.isNotEmpty)
        .length;
    expect(
      words,
      lessThanOrEqualTo(140),
      reason: 'onboarding prose has crept back up to $words words',
    );
  });
}

/// Every headline and sentence the six cards can show, kept here so the
/// budget is checkable. Labels on buttons and fields are not prose.
const _onboardingCopy = [
  'What name is on your alerts?',
  'Only to spot money you send yourself.',
  'Several? Use commas.',
  'Your bank already tells you everything.',
  'Android is about to warn you.',
  'It will say SpendWise can read every notification. It reads only the apps '
      'you pick next.',
  'Nothing leaves the phone',
  'Toggle greyed out? App info, then the menu, then Allow restricted '
      'settings.',
  'Done. It can see your alerts.',
  'Which apps talk about money?',
  'Everything else stays invisible.',
  'What is your home currency?',
  'Your main number, everywhere. Other currencies stay separate and are never '
      'converted.',
  'Where should it all land?',
  'Last digits match an alert to its account.',
  'Which app tells you about it?',
  'Greyed apps carry every bank. Their alerts route themselves.',
  'No app attached yet',
  'Add as many as you like.',
  'Nothing waiting yet. The next alert lands on its own.',
];

class _Recorder extends ChangeNotifier implements SpendWiseViewModel {
  _Recorder({this.access = true, List<AccountViewData>? accounts})
    : accounts = accounts ?? _oneAccount;

  static const _oneAccount = [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'Bank',
      balance: MoneyViewData(0),
      suffix: '4821',
    ),
  ];

  final bool access;
  bool completed = false;

  @override
  final List<AccountViewData> accounts;

  @override
  Future<void> completeOnboarding() async {
    completed = true;
    notifyListeners();
  }

  @override
  bool get onboardingComplete => false;
  @override
  bool get notificationAccessGranted => access;
  @override
  List<SourceViewData> get sources => const [
    SourceViewData(
      packageName: 'com.meezan.app',
      label: 'Meezan Bank',
      enabled: true,
    ),
  ];
  @override
  List<TransactionViewData> get transactions => const [];
  @override
  List<ReviewViewData> get reviews => const [];
  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(0),
    incomeThisMonth: MoneyViewData(0),
    spendingThisMonth: MoneyViewData(0),
    monthlyChangePercent: 0,
  );

  /// Accounts the screen asked for, in order. A list rather than a flag so
  /// a test can tell "added once" from "added twice".
  final added = <String>[];

  @override
  Future<void> addAccount(String n, String t, MoneyViewData b) async =>
      added.add(n);
  @override
  Future<void> deleteTransaction(String id) async {}
  @override
  Future<void> restoreTransaction(String id) async {}
  @override
  Future<void> eraseAllData() async {}
  @override
  Future<void> exportData() async {}
  @override
  Future<void> requestNotificationAccess() async {}
  @override
  Future<void> resolveReview(String id, {required bool merge}) async {}
  @override
  Future<void> saveManualTransaction(ManualTransactionDraft d) async {}
  @override
  Future<void> setSourceEnabled(String packageName, bool enabled) async {}
}

/// Own names live on the advanced half of the interface, and only the name
/// card reaches for them. Kept as a separate fake rather than folded into
/// [_Recorder]: making that one "advanced" would route every other advanced
/// call away from the safe defaults the plain interface falls back to, and
/// silently change what a dozen unrelated tests are exercising.
class _NameRecorder extends _Recorder implements SpendWiseAdvancedViewModel {
  /// Null until something is actually written, so a test can tell "stored an
  /// empty list" apart from "never stored anything".
  List<String>? ownNamesSet;

  @override
  List<String> get ownNames => ownNamesSet ?? const [];

  @override
  Future<void> setOwnNames(List<String> names) async => ownNamesSet = names;

  final _choices = <String, String>{};

  @override
  String? viewPreference(String key) => _choices[key];
  @override
  void setViewPreference(String key, String value) => _choices[key] = value;

  /// What the plain interface fell back to, kept identical so this fake
  /// differs from [_Recorder] in exactly one respect.
  @override
  bool isSharedSource(String packageName) => false;

  /// Anything else the advanced interface offers throws rather than quietly
  /// answering, so a card that starts reaching for something new says so.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
