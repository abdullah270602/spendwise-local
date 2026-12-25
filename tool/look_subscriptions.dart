// Subscriptions in every state, with invented ones:
//
//   flutter test --no-pub tool/look_subscriptions.dart
//
// A picture needs its icons decoded first, so each is loaded before it is
// drawn.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/domain/subscriptions/subscription.dart';
import 'package:spendwise/features/insights/insights_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/subscriptions/renewal_tray.dart';
import 'package:spendwise/features/subscriptions/renewals.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';

import '../test/subscriptions_fixture.dart';
import 'shots.dart' as shots;
import 'shots.dart' show Steps, shot;

Future<void> decode(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(shots.loadFonts);
  setUp(() {
    debugToday = trayToday;
    debugAnswer = (_, _, {undo = false}) {};
  });
  tearDown(() {
    debugSubscriptions = null;
    debugToday = null;
    debugAnswer = null;
  });

  void look(
    String name,
    List<Subscription> items, {
    Steps? then,
    double width = 393,
    double textScale = 1,
    String? marks,
  }) => shot(
    'subs-$name',
    (tester, shot) async {
      await decode(tester);
      await (then ?? (tester, shot) => shot.save())(tester, shot);
    },
    width: width,
    textScale: textScale,
    home: (model) {
      debugSubscriptions = () => items;
      if (marks != null) {
        model.setViewPreference('subscription_cancelled', marks);
      }
      return SubscriptionsScreen(viewModel: model);
    },
  );

  Offset at(WidgetTester tester, int day) =>
      tester.state<RenewalTrayState>(find.byType(RenewalTray)).centreOf(day);

  look(
    'twelve',
    twelve(),
    then: (tester, shot) async {
      await shot.save();
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      await shot.save('-foot');
    },
  );
  look(
    'held',
    twelve(),
    then: (tester, shot) async {
      await tester.tapAt(at(tester, 15));
      await tester.pumpAndSettle();
      await shot.save('-1');
      final finger = await tester.startGesture(at(tester, 14));
      await finger.moveTo(at(tester, 15));
      await finger.moveTo(at(tester, 10) + const Offset(9, 4));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await shot.save('-2');
      await finger.moveTo(at(tester, 19));
      await tester.pumpAndSettle();
      await shot.save('-3');
      await finger.up();
      await tester.pumpAndSettle();
    },
  );
  look(
    'again',
    twelve(),
    marks: '{"netflix":["2025-12-01"],"tapmad":["2025-09-20"]}',
    then: (tester, shot) async {
      await shot.save('-1');
      await tester.drag(find.byType(ListView), const Offset(0, -1400));
      await tester.pumpAndSettle();
      await shot.save('-2');
    },
  );
  look('few', few());
  look('far', far());
  for (final (name, items) in [
    ('asks', [...asks().take(1), ...few()]),
    ('asks-only', asks()),
  ]) {
    look(
      name,
      items,
      then: (tester, shot) async {
        await shot.save('-1');
        await tester.tap(find.text('Yes').first);
        await tester.pump();
        for (var ms = 16; ms <= 400; ms += 16) {
          await tester.pump(const Duration(milliseconds: 16));
          if (ms % 128 == 0) await shot.save('-2-$ms');
        }
        await tester.pumpAndSettle();
        await shot.save('-3');
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
      },
    );
  }
  look('money', currencies());
  look('empty', const []);
  look('narrow', twelve(), width: 360);
  look('large', [...asks(), ...twelve()], width: 360, textScale: 2);
  for (final (name, scale) in [('one', 1.0), ('one-large', 2.0)]) {
    look(
      name,
      twelve(),
      width: scale == 1 ? 393 : 360,
      textScale: scale,
      then: (tester, shot) async {
        await tester.ensureVisible(find.text('Netflix'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Netflix'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        await shot.save('-growing');
        await tester.pumpAndSettle();
        await decode(tester);
        await shot.save();
      },
    );
  }

  shot(
    'subs-home',
    (tester, shot) async {
      final line = find.textContaining('tomorrow');
      await tester.ensureVisible(line);
      await tester.pumpAndSettle();
      await shot.save();
      await tester.tap(line);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      for (var ms = 0; ms <= 960; ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        if (ms % 192 == 0) await shot.save('-enter${'$ms'.padLeft(3, '0')}');
      }
      await tester.pumpAndSettle();
    },
    home: (model) {
      debugSubscriptions = twelve;
      return SpendWiseShell(viewModel: model);
    },
  );
  shot(
    'subs-insights',
    (tester, shot) async {
      await tester.scrollUntilVisible(
        find.text('Subscriptions'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await shot.save();
    },
    home: (model) {
      debugSubscriptions = twelve;
      return Scaffold(body: InsightsScreen(viewModel: model));
    },
  );
}
