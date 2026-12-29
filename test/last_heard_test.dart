import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/features/capture/last_heard.dart';
import 'package:spendwise/features/settings/source_selection_screen.dart';

import 'support/foreign.dart';

/// The foot of Home says when a bank was last heard from, and warns only when
/// none can be.
void main() {
  setUpAll(loadLetters);

  final noon = DateTime(2026, 11, 18, 12);

  test('it is said as somebody would say it', () {
    for (final (at, words) in [
      (null, 'No alert yet'),
      (noon.add(const Duration(minutes: 3)), 'Last alert just now'),
      (noon.subtract(const Duration(seconds: 59)), 'Last alert just now'),
      (noon.subtract(const Duration(minutes: 1)), 'Last alert 1 min ago'),
      (noon.subtract(const Duration(minutes: 59)), 'Last alert 59 min ago'),
      (noon.subtract(const Duration(minutes: 60)), 'Last alert 1 hour ago'),
      (DateTime(2026, 11, 17, 13), 'Last alert 23 hours ago'),
      (DateTime(2026, 11, 17, 12), 'Last alert yesterday'),
      (DateTime(2026, 11, 16, 23), 'Last alert 2 days ago'),
      (DateTime(2026, 11, 12, 1), 'Last alert 6 days ago'),
      (DateTime(2026, 11, 11, 23), 'Last alert on 11 Nov'),
      (DateTime(2025, 12, 31), 'Last alert on 31 Dec 2025'),
      (noon.toUtc(), 'Last alert just now'),
    ]) {
      expect(lastHeard(at, noon), words);
    }
  });

  late bool access, connected, enabled;
  DateTime? last;
  late List<String> asked;
  late VoidCallback onScan;

  setUp(() {
    access = connected = enabled = true;
    last = noon.subtract(const Duration(minutes: 12));
    asked = [];
    onScan = () {};
  });

  Future<SpendWiseController> open(
    WidgetTester tester, {
    DateTime Function()? now,
    bool gone = false,
    double text = 1,
  }) async {
    const channel = MethodChannel('com.spendwise.app/notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      if (call.method == 'scanCurrentNotificationTray') onScan();
      return switch (call.method) {
        'isNotificationAccessGranted' => access,
        'listNotificationSources' => [
          {
            'packageName': 'com.example.bank',
            'label': 'Example Bank',
            'configured': enabled,
            'installed': true,
          },
        ],
        'getNotificationIngestionHealth' => {
          'notificationAccessGranted': access,
          'listenerConnected': connected,
          'lastCaptureAt': last?.millisecondsSinceEpoch,
        },
        'scanCurrentNotificationTray' => {
          'status': connected ? 'completed' : 'listenerUnavailable',
          'activeCount': 0,
          'eligibleCount': 0,
          'queuedCount': 0,
          'duplicateCount': 0,
          'failedCount': 0,
        },
        'peekQueuedEvents' => const <Object?>[],
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final model = await pumpScreen(
      tester,
      purse().ledger,
      (model) => ListenableBuilder(
        listenable: model,
        builder: (_, _) => Center(
          child: LastHeard(viewModel: model, now: now ?? () => noon),
        ),
      ),
      text: text,
    );
    expect(find.textContaining('alert'), findsNothing);
    expect(find.textContaining('Not hearing'), findsNothing);
    model.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    return model;
  }

  const warning = 'Not hearing from your banks.';

  testWidgets('it goes on counting, and a tap looks for what was missed', (
    tester,
  ) async {
    var now = noon;
    await open(tester, now: () => now);
    expect(find.text('Last alert 12 min ago'), findsOneWidget);
    now = noon.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Last alert 13 min ago'), findsOneWidget);
    await tester.tap(find.text('Last alert 13 min ago'));
    await tester.pumpAndSettle();
    expect(asked, contains('scanCurrentNotificationTray'));
    expect(find.textContaining('Nothing new.'), findsOneWidget);
    expect(find.textContaining('tray'), findsNothing);
  });

  testWidgets('a long silence is not a warning', (tester) async {
    last = DateTime(2026, 6, 2);
    await open(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(find.text('Last alert on 2 Jun'), findsOneWidget);
    last = null;
  });

  testWidgets('a listener that is late to start is given its time', (
    tester,
  ) async {
    connected = false;
    await open(tester);
    expect(find.text('Last alert 12 min ago'), findsOneWidget);
    connected = true;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining(warning), findsNothing);
    }
  });

  testWidgets('one that is really cut says so, until it is back', (
    tester,
  ) async {
    connected = false;
    await open(tester);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    expect(find.text('$warning Reconnect'), findsOneWidget);
    connected = true;
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Last alert 12 min ago'), findsOneWidget);
  });

  testWidgets('Reconnect asks for it back, and only then for the settings', (
    tester,
  ) async {
    connected = false;
    await open(tester);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    onScan = () => Timer(const Duration(seconds: 1), () => connected = true);
    asked.clear();
    await tester.tap(find.text('$warning Reconnect'));
    await tester.pump();
    expect(find.text('Reconnecting…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Last alert 12 min ago'), findsOneWidget);
    expect(asked, isNot(contains('openNotificationAccessSettings')));

    connected = false;
    onScan = () {};
    final model = tester.widget<LastHeard>(find.byType(LastHeard)).viewModel;
    await (model as SpendWiseController).checkCapture();
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    await tester.tap(find.text('$warning Reconnect'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(asked, contains('openNotificationAccessSettings'));
  });

  testWidgets('without access, or an app to read, it opens the right place', (
    tester,
  ) async {
    access = false;
    final model = await open(tester);
    await tester.tap(find.text('$warning Turn on access'));
    await tester.pump();
    expect(asked, contains('openNotificationAccessSettings'));

    access = true;
    enabled = false;
    model.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.tap(find.text('$warning Choose apps'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSelectionScreen), findsOneWidget);
  });

  testWidgets('it fits at twice the size', (tester) async {
    access = false;
    await open(tester, text: 2);
    expect(find.text('$warning Turn on access'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
