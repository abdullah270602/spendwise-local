import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/security/lock_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/main.dart';
import 'package:spendwise/security/app_lock.dart';

/// A page or a sheet that is open when the app locks is behind the lock with
/// everything else, and going back does not get around it.
void main() {
  testWidgets('a sheet that is open is behind the lock', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    addTearDown(ledger.close);
    final lock = AppLockController(preferences: MapLockPreferences());
    await tester.runAsync(() => lock.enable('2468'));
    final model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true');
    // As the app does, before the first frame.
    WidgetsBinding.instance.addObserver(lock);
    addTearDown(() => WidgetsBinding.instance.removeObserver(lock));
    await tester.pumpWidget(SpendWiseApp(controller: model, lock: lock));
    await tester.pumpAndSettle();
    expect(find.byType(LockScreen), findsNothing);

    showModalBottomSheet<void>(
      context: tester.element(find.byType(SpendWiseShell)),
      builder: (_) => TextButton(onPressed: () {}, child: const Text('inside')),
    );
    await tester.pumpAndSettle();
    expect(find.text('inside').hitTestable(), findsOneWidget);

    lock.lockNow();
    await tester.pumpAndSettle();
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.text('inside').hitTestable(), findsNothing);
    expect(find.semantics.byLabel('inside'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.runAsync(() => lock.submit('2468'));
    await tester.pumpAndSettle();
    expect(find.text('inside').hitTestable(), findsOneWidget);
  });
}
