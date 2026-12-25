// Draws screens to build/shots/*.png, in both grounds, with the real fonts and
// the demo ledger. A way to look at the app without a phone:
//
//   flutter test tool/shots.dart
//   flutter test tool/shots.dart --plain-name home
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/help/help_screen.dart';
import 'package:spendwise/features/onboarding/onboarding_screen.dart';
import 'package:spendwise/features/reports/report_screen.dart';
import 'package:spendwise/features/security/lock_screen.dart';
import 'package:spendwise/features/security/pin_setup_screen.dart';
import 'package:spendwise/features/settings/app_lock_screen.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';
import 'package:spendwise/features/settings/brightness_screen.dart';
import 'package:spendwise/features/settings/erase_screen.dart';
import 'package:spendwise/features/settings/export_screen.dart';
import 'package:spendwise/features/settings/home_categories_screen.dart';
import 'package:spendwise/features/settings/home_period_screen.dart';
import 'package:spendwise/features/settings/home_savings_screen.dart';
import 'package:spendwise/features/settings/palette_screen.dart';
import 'package:spendwise/features/settings/parser_health_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/settings/source_selection_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/tour/spotlight.dart';
import 'package:spendwise/security/app_lock.dart';
import 'package:spendwise/security/pin_codec.dart';

import '../test/light_mode_fixture.dart';

typedef Steps = Future<void> Function(WidgetTester tester, Shot shot);

class Shot {
  Shot(this.tester, this.name);
  final WidgetTester tester;
  final String name;

  Future<void> save([String suffix = '']) => tester.runAsync(() async {
    final view = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    final image = await view.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/$name$suffix.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _fonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File(file).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await loader.load();
  }

  await load('MonaSans', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/MonaSans-$w.ttf',
  ]);
  await load('MonaSansWide', [
    for (final w in [500, 600]) 'assets/fonts/MonaSansWide-$w.ttf',
  ]);
  final root = File(Platform.resolvedExecutable).parent.path;
  for (final up in ['', '/..', '/../..', '/../../..', '/../../../..']) {
    final icons = File('$root$up/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
  }
}

void shot(
  String name,
  Steps steps, {
  double textScale = 1,
  double width = 393,
  Widget Function(SpendWiseController)? home,
}) {
  for (final ground in Ground.all) {
    testWidgets('$name ${ground.id}', (tester) async {
      tester.view.physicalSize = Size(width, 852) * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.viewPadding = const FakeViewPadding(top: 70, bottom: 40);
      tester.view.padding = const FakeViewPadding(top: 70, bottom: 40);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      ledger.seedDemoData();
      final model = SpendWiseController.forTests(ledger)
        ..setViewPreference('tour_seen', 'true');
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
            home: home?.call(model) ?? SpendWiseShell(viewModel: model),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await steps(
        tester,
        Shot(tester, '$name-${ground.isLight ? 'light' : 'dark'}'),
      );
    });
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    PackageInfo.setMockInitialValues(
      appName: 'SpendWise',
      packageName: 'com.spendwise.app',
      version: '1.0.0',
      buildNumber: '60',
      buildSignature: '',
    );
    await _fonts();
  });

  shot('home', (tester, shot) async => shot.save());

  shot('home-held', (tester, shot) async {
    final finger = await tester.startGesture(const Offset(150, 360));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-10, 0));
    await tester.pumpAndSettle();
    await shot.save();
    await finger.up();
    await tester.pumpAndSettle();
  });

  shot('home-large', (tester, shot) async => shot.save(), textScale: 1.6);

  shot('ledger', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await shot.save();
  });

  shot('insights', (tester, shot) async {
    await tap(tester, find.text('Insights'));
    await shot.save();
  });

  shot('accounts', (tester, shot) async {
    await tap(tester, find.text('Accounts'));
    await shot.save();
  });

  shot('add', (tester, shot) async {
    await tap(tester, find.byTooltip('Record something by hand'));
    await shot.save();
  });

  shot(
    'settings',
    (tester, shot) async => shot.save(),
    home: (model) => SettingsScreen(viewModel: model),
  );

  shot(
    'appearance',
    (tester, shot) async => shot.save(),
    home: (model) => AppearanceScreen(viewModel: model),
  );

  shot(
    'review',
    (tester, shot) async => shot.save(),
    home: (model) => ReviewPage(viewModel: model),
  );

  supportingShots();
}

/// Everything reached from somewhere else: Review, Settings, first run, the
/// lock, the guide.
void supportingShots() {
  for (final (suffix, scale, width) in const [
    ('', 1.0, 393.0),
    ('-narrow', 1.0, 360.0),
    ('-large', 2.0, 360.0),
  ]) {
    void still(
      String name,
      Widget Function(SpendWiseController) home, [
      Steps? steps,
    ]) => shot(
      '$name$suffix',
      steps ?? (tester, shot) async => shot.save(),
      home: home,
      textScale: scale,
      width: width,
    );

    still('asks', (_) => ReviewPage(viewModel: _Asking()), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.tap(find.text('Later'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      await shot.save('-2');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Later'));
      await shot.save('-3');
      await tester.ensureVisible(find.text('Drop all 2'));
      await tap(tester, find.text('Drop all 2'));
      await shot.save('-4');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, find.byType(FilledButton));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tap(tester, find.byType(FilledButton));
      await shot.save('-5');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await shot.save('-6');
    });
    still('prefs', (model) => SettingsScreen(viewModel: model), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      await shot.save('-2');
    });
    still('looks', (model) => AppearanceScreen(viewModel: model));
    still('ground', (model) => BrightnessScreen(viewModel: model));
    still('palette', (model) => PaletteScreen(viewModel: model));
    still('period', (model) => HomePeriodScreen(viewModel: model));
    still('savings', (model) => HomeSavingsScreen(viewModel: model));
    still('categories', (model) => HomeCategoriesScreen(viewModel: model));
    still('export', (model) => ExportScreen(viewModel: model));
    still('sources', (_) => SourceSelectionScreen(viewModel: _Asking()));
    still('accuracy', (model) => ParserHealthScreen(viewModel: model));
    still('report', (model) => ReportScreen(viewModel: model));
    still('erase', (model) => EraseScreen(viewModel: model), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.enterText(find.byType(TextField), 'ERASE');
      await tester.pump();
      await tap(tester, find.text('Erase everything'));
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      await shot.save('-2');
    });
    still('applock', (_) => AppLockScreen(lock: _lock()));
    still('lock', (_) => LockScreen(lock: _lock()), (tester, shot) async {
      await tester.tap(find.text('4'));
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();
      await shot.save();
    });
    still('pin', (_) => const PinSetupScreen(title: 'Set a PIN'), (
      tester,
      shot,
    ) async {
      for (final digit in ['4', '8', '2', '1']) {
        await tester.tap(find.text(digit));
      }
      await tester.pumpAndSettle();
      await shot.save();
    });
    still('guide', (model) => HelpScreen(viewModel: model));
    for (final chapter in [
      'Reading an alert',
      'Home',
      'Review',
      'Fixing an entry',
      'Accounts',
      'Lent, borrowed and held',
      'Insights',
    ]) {
      still(
        'guide-${chapter.split(RegExp('[ ,]')).first.toLowerCase()}',
        (model) => HelpScreen(viewModel: model),
        (tester, shot) async {
          await tester.scrollUntilVisible(find.text(chapter), 100);
          await tap(tester, find.text(chapter));
          await shot.save('-1');
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -640),
          );
          await tester.pumpAndSettle();
          await shot.save('-2');
        },
      );
    }
    still('tour', (model) => SpendWiseShell(viewModel: model), (
      tester,
      shot,
    ) async {
      walkthroughRequested.value++;
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      await shot.save('-1');
      await tap(tester, find.text('Next'));
      await tester.pump();
      await shot.save('-2');
      await tap(tester, find.text('Skip'));
    });
    for (final fresh in [true, false]) {
      still(
        fresh ? 'first' : 'first-done',
        (_) => OnboardingScreen(viewModel: _Asking(fresh: fresh)),
        (tester, shot) async {
          await shot.save('-1');
          for (var card = 2; card <= 5; card++) {
            final next = find.byKey(const ValueKey('onboarding-next'));
            await tester.tap(next);
            if (card == 3) {
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 90));
              await shot.save('-between');
            }
            await tester.pumpAndSettle();
            await shot.save('-$card');
          }
        },
      );
    }
  }
}

AppLockController _lock() => AppLockController(
  preferences: MapLockPreferences({
    AppLockController.pinKey: PinHash.create('4821', iterations: 200).encode(),
    AppLockController.lengthKey: '4',
  }),
);

/// A ledger with three questions in it. [fresh] is one nobody has set up.
class _Asking extends LightModeFixture {
  _Asking({this.fresh = false});

  final bool fresh;
  final _answered = <String>{};
  bool _dropped = false;

  @override
  bool get notificationAccessGranted => !fresh;

  @override
  List<AccountViewData> get accounts => fresh ? const [] : super.accounts;

  @override
  List<SourceViewData> get sources => [
    for (final (i, name) in const [
      'Daily Current',
      'Messages',
      'Northbank',
      'Pocket Wallet',
      'Calendar',
      'Podcasts',
    ].indexed)
      SourceViewData(
        packageName: 'com.example.$i',
        label: name,
        enabled: i < (fresh ? 0 : 3),
      ),
  ];

  @override
  bool isSharedSource(String packageName) => packageName.endsWith('1');

  @override
  List<TransactionViewData> get transactions => [
    ...super.transactions,
    for (final (id, title, kind) in const [
      ('m1', 'To Sample Owner', TransactionKind.transfer),
      ('u1', 'Riverline Fuel', TransactionKind.expense),
      ('u2', 'Orchard Cafe', TransactionKind.expense),
      ('u3', 'Chenab Grocers', TransactionKind.expense),
      ('u4', 'Hill Pharmacy', TransactionKind.expense),
    ])
      TransactionViewData(
        id: id,
        title: title,
        subtitle: 'Daily Current',
        amount: const MoneyViewData(-245000),
        kind: kind,
        occurredAt: DateTime(2026, 9, 9),
        category: 'Groceries',
        accountId: 'bank',
        accountName: 'Daily Current',
        isReviewed: _answered.contains(id),
      ),
  ];

  @override
  List<ReviewViewData> get reviews => [
    if (!_dropped)
      const ReviewViewData(
        id: 'unparsed:com.example.3',
        reason: ReviewReason.parseFailed,
        title: '2 unread alerts from Pocket Wallet',
        description: 'Nothing here says which way the money went.',
        transactions: [],
      ),
  ];

  @override
  List<AlertViewData> get unroutedAlerts => [
    if (!_dropped)
      AlertViewData(
        id: 'a1',
        observedAt: DateTime(2026, 9, 8, 14, 20),
        title: 'Pocket Wallet',
        body: 'Rs 1,150.00 at HILL PHARMACY was processed. Ref 40921.',
        sourceLabel: 'Pocket Wallet',
        packageName: 'com.example.3',
        status: 'review',
      ),
  ];

  @override
  Map<String, String> unresolvedAlertStatuses(String? packageName) =>
      _dropped ? const {} : const {'a1': 'review', 'a2': 'error'};

  CategoryLesson? takeCategoryLesson() => null;

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) async {
    _answered.addAll(decision.transactionIds);
    if (decision.kind == ReviewDecisionKind.dismissSource) _dropped = true;
    notifyListeners();
  }
}
