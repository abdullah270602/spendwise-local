import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/brightness_choice.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/motion.dart';
import 'package:spendwise/app/one_movement.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/security/lock_screen.dart';
import 'package:spendwise/main.dart';
import 'package:spendwise/security/app_lock.dart';
import 'package:spendwise/security/ledger_lock_preferences.dart';

/// The colours change in one movement: a picture of the old screen fades over
/// a new one that is already finished.
void main() {
  late AppLockController lock;

  tearDown(() {
    brightnessChoice.value = BrightnessChoice.system;
    SpendWiseColors.apply(SpendWisePalette.sage, on: Ground.graphite);
  });

  Future<void> open(
    WidgetTester tester, {
    Brightness phone = Brightness.dark,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final platform = tester.platformDispatcher;
    platform.platformBrightnessTestValue = phone;
    if (still) {
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
    }
    addTearDown(platform.clearAllTestValues);
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    ledger.seedDemoData();
    final controller = SpendWiseController.forTests(ledger);
    lock = AppLockController(preferences: LedgerLockPreferences(controller));
    await tester.pumpWidget(
      SpendWiseApp(key: UniqueKey(), controller: controller, lock: lock),
    );
    await tester.pumpAndSettle();
  }

  final picture = find.byType(RawImage).hitTestable(at: Alignment.center);
  // It is touched by nothing, so it is found by what it is.
  final fading = find.byWidgetPredicate(
    (widget) =>
        widget is FadeTransition &&
        widget.child is RawImage &&
        (widget.child! as RawImage).fit == BoxFit.fill,
  );

  Future<List<int>> pixels(WidgetTester tester) async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = await tester.runAsync(() async {
      final image = await layer.toImage(const Rect.fromLTWH(0, 0, 360, 740));
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    });
    return bytes!;
  }

  double difference(List<int> a, List<int> b) {
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      sum += (a[i] - b[i]).abs();
    }
    return sum / a.length;
  }

  /// The page and what lies over it, at rest on [phone].
  Future<List<int>> fresh(
    WidgetTester tester,
    Brightness phone,
    Future<void> Function()? then,
  ) async {
    await open(tester, phone: phone);
    await then?.call();
    await tester.pumpAndSettle();
    return pixels(tester);
  }

  void sunset(WidgetTester tester, Brightness to) =>
      tester.platformDispatcher.platformBrightnessTestValue = to;

  testWidgets('at sunset the old screen fades over the finished new one', (
    tester,
  ) async {
    final light = await fresh(tester, Brightness.light, null);
    final dark = await fresh(tester, Brightness.dark, null);
    await open(tester, phone: Brightness.light);
    sunset(tester, Brightness.dark);
    await tester.pump();
    expect(fading, findsOneWidget);
    expect(picture, findsNothing, reason: 'a finger goes through it');
    expect(
      difference(await pixels(tester), light),
      lessThan(.5),
      reason: 'the first frame is the screen that was there',
    );
    await tester.pump(const Duration(milliseconds: 1));
    var last = 0.0;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      final now = difference(await pixels(tester), light);
      expect(now, greaterThan(last), reason: 'it only ever moves one way');
      last = now;
    }
    await tester.pump(Motion.base);
    await tester.pump();
    expect(fading, findsNothing);
    expect(difference(await pixels(tester), dark), lessThan(.05));
  });

  for (final (name, tab) in [
    ('Home', null),
    ('Ledger', 'Ledger'),
    ('Accounts', 'Accounts'),
    ('Insights', 'Insights'),
  ]) {
    testWidgets('$name ends exactly as if it had always been so', (
      tester,
    ) async {
      Future<void> go() async {
        if (tab == null) return;
        await tester.tap(find.byTooltip(tab));
        await tester.pumpAndSettle();
      }

      // Once for the company logos, which take a moment to be read.
      await fresh(tester, Brightness.dark, go);
      final dark = await fresh(tester, Brightness.dark, go);
      await open(tester, phone: Brightness.light);
      await go();
      sunset(tester, Brightness.dark);
      await tester.pumpAndSettle();
      expect(difference(await pixels(tester), dark), lessThan(.05));
    });
  }

  testWidgets('a page and a sheet that are open change with the rest', (
    tester,
  ) async {
    // Reads the colours directly, and is told of nothing when they move.
    Widget page(String words) => Builder(
      builder: (_) => ColoredBox(
        color: SpendWiseColors.bg,
        child: Text(words, style: TextStyle(color: SpendWiseColors.keep)),
      ),
    );
    await open(tester, phone: Brightness.light);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => page('a page')));
    await tester.pumpAndSettle();
    showModalBottomSheet<void>(
      context: navigator.context,
      builder: (_) => page('a sheet'),
    );
    await tester.pumpAndSettle();
    showDialog<void>(
      context: navigator.context,
      builder: (_) => page('a dialog'),
    );
    await tester.pumpAndSettle();
    sunset(tester, Brightness.dark);
    await tester.pump();
    expect(fading, findsOneWidget);
    for (final words in ['a page', 'a sheet', 'a dialog']) {
      expect(
        tester.widget<Text>(find.text(words)).style!.color,
        SpendWisePalette.sage.keep,
        reason: words,
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('a dialog'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another colour, and a second change while the first fades', (
    tester,
  ) async {
    await open(tester);
    final start = await pixels(tester);
    SpendWiseColors.apply(SpendWisePalette.tide);
    paletteRevision.value++;
    await tester.pump();
    expect(difference(await pixels(tester), start), lessThan(.5));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 120));
    final seen = await pixels(tester);
    brightnessChoice.value = BrightnessChoice.light;
    await tester.pump();
    expect(fading, findsOneWidget);
    expect(
      difference(await pixels(tester), seen),
      lessThan(.5),
      reason: 'it goes on from what was on the screen, with no jump',
    );
    await tester.pumpAndSettle();
    expect(fading, findsNothing);
    final end = await pixels(tester);
    await open(tester);
    expect(difference(await pixels(tester), end), lessThan(.05));
    expect(tester.takeException(), isNull);
  });

  testWidgets('with less motion it simply changes', (tester) async {
    await open(tester, phone: Brightness.light, still: true);
    sunset(tester, Brightness.dark);
    await tester.pump();
    expect(fading, findsNothing);
    expect(SpendWiseColors.ground, Ground.graphite);
  });

  testWidgets('a screen no picture can be taken of still changes', (
    tester,
  ) async {
    // No engine makes a picture with nothing in it.
    Widget app(Color colour) => Center(
      child: SizedBox.shrink(
        child: OneMovement(
          stamp: colour,
          hidden: ValueNotifier(0),
          locked: () => false,
          child: ColoredBox(color: colour),
        ),
      ),
    );
    await tester.pumpWidget(app(const Color(0xFF112233)));
    await tester.pumpWidget(app(const Color(0xFF445566)));
    expect(tester.takeException(), isNull);
    expect(fading, findsNothing);
    expect(
      tester.widget<ColoredBox>(find.byType(ColoredBox).last).color,
      const Color(0xFF445566),
    );
  });

  testWidgets('nothing of the ledger is left over the lock', (tester) async {
    await open(tester, phone: Brightness.light);
    await tester.runAsync(() => lock.enable('2580'));
    await tester.pumpAndSettle();
    sunset(tester, Brightness.dark);
    await tester.pump();
    expect(fading, findsOneWidget);
    lock.lockNow();
    await tester.pump();
    expect(find.byType(LockScreen), findsOneWidget);
    expect(fading, findsNothing);
    sunset(tester, Brightness.light);
    await tester.pump();
    expect(fading, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
