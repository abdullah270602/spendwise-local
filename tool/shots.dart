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
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/ledger_summary.dart';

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
  Size size = const Size(393, 852),
  Widget Function(SpendWiseController)? home,
}) {
  for (final ground in Ground.all) {
    testWidgets('$name ${ground.id}', (tester) async {
      tester.view.physicalSize = size * 2;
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
  setUpAll(_fonts);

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

  shot('ledger-search', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Search the ledger'));
    await tester.enterText(find.byType(TextField), 'meezan');
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot('ledger-filter', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Filter the ledger'));
    await tap(tester, find.text('Money out'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Groceries'));
    await shot.save('-sheet');
    await tap(tester, find.byType(FilledButton));
    await shot.save();
  });

  shot('ledger-months', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Previous month'));
    await shot.save('-before');
    await tap(tester, find.bySemanticsLabel(RegExp('^Showing ')));
    await shot.save();
  });

  shot('ledger-scrolled', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'ledger-review',
    (tester, shot) async => shot.save(),
    size: const Size(360, 800),
    home: (model) => Scaffold(
      body: LedgerScreen(viewModel: model, decisions: 3, onOpenReview: () {}),
    ),
  );

  shot('ledger-held', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tester.tapAt(
      tester.getTopLeft(find.byType(LedgerTrace)) + const Offset(60, 20),
    );
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'ledger-large',
    (tester, shot) async {
      await tap(tester, find.text('Ledger'));
      await shot.save();
      await tap(tester, find.byTooltip('Record something by hand'));
      await shot.save('-add');
    },
    textScale: 2,
    size: const Size(360, 800),
  );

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
    await tester.enterText(find.byType(TextField).first, '125000');
    await tap(tester, find.text('Transfer'));
    await tap(tester, find.text('Add transfer'));
    await shot.save('-refused');
    await tap(tester, find.text('Category'));
    await shot.save('-category');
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
}
