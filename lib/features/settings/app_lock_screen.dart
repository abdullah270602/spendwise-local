import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../security/app_lock.dart';
import '../../widgets/spendwise_components.dart';
import '../security/pin_setup_screen.dart';

/// Everything about the lock, in one place.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.lock});

  final AppLockController lock;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  bool busy = false;

  AppLockController get lock => widget.lock;

  @override
  void initState() {
    super.initState();
    // The person may have enrolled a fingerprint since the app started.
    lock.refreshBiometricSupport();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('App lock')),
    body: ListenableBuilder(
      listenable: lock,
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          48 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          // No explanation of what an app lock is. Everybody knows.
          SettingsGroup(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline_rounded, size: 22),
                title: const Text('Require a PIN'),
                subtitle: lock.enabled
                    ? Text('${lock.pinLength} digits')
                    : null,
                value: lock.enabled,
                onChanged: busy ? null : _toggle,
              ),
            ],
          ),
          if (lock.enabled) ...[
            SettingsGroup(
              title: 'Unlocking',
              children: [
                SettingsRow(
                  icon: Icons.pin_outlined,
                  title: 'Change PIN',
                  onTap: busy ? null : _changePin,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint_rounded, size: 22),
                  title: const Text('Fingerprint or face'),
                  subtitle: lock.biometricsAvailable
                      ? null
                      : const Text('None enrolled on this phone'),
                  value: lock.biometricsEnabled,
                  onChanged: lock.biometricsAvailable
                      ? lock.setBiometricsEnabled
                      : null,
                ),
              ],
            ),
            SettingsGroup(
              title: 'When to ask',
              children: [
                for (final option in LockDelay.values)
                  PickRow(
                    title: option.title,
                    selected: option == lock.delay,
                    onTap: () => lock.setDelay(option),
                  ),
              ],
            ),
            SettingsGroup(
              title: 'Privacy',
              children: [
                SwitchListTile(
                  secondary: const Icon(
                    Icons.visibility_off_outlined,
                    size: 22,
                  ),
                  title: const Text('Hide in the app switcher'),
                  subtitle: const Text('Also blocks screenshots'),
                  value: lock.hideInSwitcher,
                  onChanged: lock.setHideInSwitcher,
                ),
              ],
            ),
            // The one fact that is not obvious and cannot be undone.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'A forgotten PIN cannot be recovered.',
                style: SpendWiseType.meta,
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Future<void> _toggle(bool value) async {
    if (!value) return _disable();
    final pin = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const PinSetupScreen(title: 'Set a PIN'),
      ),
    );
    if (pin == null || !mounted) return;
    setState(() => busy = true);
    await lock.enable(pin, useBiometrics: lock.biometricsAvailable);
    if (mounted) setState(() => busy = false);
  }

  Future<void> _disable() async {
    // Proving the current PIN before removing it: otherwise the lock is
    // undone by anyone who gets past it once.
    final proved = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => PinSetupScreen(
          title: 'Turn off the lock',
          prompt: 'Enter your current PIN',
          confirm: false,
          fixedLength: lock.pinLength,
          verify: lock.verify,
        ),
      ),
    );
    if (proved == null || !mounted) return;
    setState(() => busy = true);
    await lock.disable();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _changePin() async {
    final proved = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => PinSetupScreen(
          title: 'Change PIN',
          prompt: 'Enter your current PIN',
          confirm: false,
          fixedLength: lock.pinLength,
          verify: lock.verify,
        ),
      ),
    );
    if (proved == null || !mounted) return;
    final next = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const PinSetupScreen(
          title: 'Change PIN',
          prompt: 'Choose a new PIN',
        ),
      ),
    );
    if (next == null || !mounted) return;
    setState(() => busy = true);
    await lock.enable(next, useBiometrics: lock.biometricsEnabled);
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('PIN changed')));
  }
}
