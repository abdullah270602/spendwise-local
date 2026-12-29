import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../settings/source_selection_screen.dart';
import '../shell/spendwise_view_model.dart';
import 'capture_state.dart';

/// How long ago a bank was last heard from, in the words somebody would use.
String lastHeard(DateTime? at, DateTime now) {
  if (at == null) return 'No alert yet';
  final local = at.toLocal();
  final ago = now.difference(local);
  if (ago.inMinutes < 1) return 'Last alert just now';
  if (ago.inHours < 1) return 'Last alert ${ago.inMinutes} min ago';
  if (ago.inHours < 24) {
    return 'Last alert ${ago.inHours} ${ago.inHours == 1 ? 'hour' : 'hours'} ago';
  }
  // By the calendar, where a clock change is no part of a day.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days == 1) return 'Last alert yesterday';
  if (days < 7) return 'Last alert $days days ago';
  final day = DateFormat(local.year == now.year ? 'd MMM' : 'd MMM yyyy');
  return 'Last alert on ${day.format(local)}';
}

/// Deliberately the quietest line on Home: when a bank was last heard from. It
/// warns only when nothing can be heard, never because it has been quiet; a
/// week without a payment is a good week. A tap looks for alerts Android
/// dropped before the listener woke.
class LastHeard extends StatefulWidget {
  const LastHeard({
    super.key,
    required this.viewModel,
    this.asked = false,
    this.now = DateTime.now,
  });

  final SpendWiseViewModel viewModel;

  /// Whether something above already offers to turn on what is off.
  final bool asked;
  final DateTime Function() now;

  @override
  State<LastHeard> createState() => _LastHeardState();
}

class _LastHeardState extends State<LastHeard> {
  /// Android takes a moment to bind the listener when the app starts, so one
  /// that is not connected is asked again before anything is said of it.
  static const _grace = Duration(seconds: 6);

  String? _busy;
  bool _cut = false;
  Timer? _check;
  late final Timer _minute;
  late final AppLifecycleListener _app;

  SpendWiseViewModel get _model => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
    _app = AppLifecycleListener(
      onHide: () {
        _check?.cancel();
        _check = null;
      },
      onResume: _watch,
    );
    _watch();
  }

  @override
  void didUpdateWidget(LastHeard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watch();
  }

  @override
  void dispose() {
    _minute.cancel();
    _check?.cancel();
    _app.dispose();
    super.dispose();
  }

  bool get _connected => _model.uiCaptureHealth?.connected ?? true;

  /// Asks again for as long as the listener is not connected.
  void _watch() {
    if (_connected || !_model.notificationAccessGranted) {
      _check?.cancel();
      _check = null;
      _cut = false;
      return;
    }
    _check ??= Timer(_grace, () async {
      await _model.uiCheckCapture();
      if (!mounted) return;
      _check = null;
      setState(() => _cut = !_connected);
      _watch();
    });
  }

  ({String action, VoidCallback go})? get _fault {
    // A preview hears from no phone, and has nothing to warn of.
    if (_model is! CaptureHealthSource) return null;
    if (!_model.notificationAccessGranted) {
      return (action: 'Turn on access', go: _model.requestNotificationAccess);
    }
    if (captureIsOff(_model)) {
      return (
        action: 'Choose apps',
        go: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => SourceSelectionScreen(viewModel: _model),
          ),
        ),
      );
    }
    return _cut ? (action: 'Reconnect', go: _reconnect) : null;
  }

  @override
  Widget build(BuildContext context) {
    final fault = _fault;
    // Nothing is known until Android has answered, and a warning that is gone
    // again at once is worse than none.
    final known =
        _model.uiCaptureHealth != null &&
        !(widget.asked && fault != null && !_cut);
    final words = !known
        ? ''
        : _busy ??
              (fault == null
                  ? lastHeard(_model.uiCaptureHealth?.lastAlert, widget.now())
                  : 'Not hearing from your banks.');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        28,
        SpendWiseTheme.gutter,
        0,
      ),
      child: AnimatedOpacity(
        opacity: known ? 1 : 0,
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        child: ExcludeSemantics(
          excluding: !known,
          child: Semantics(
            hint: known && fault == null && _busy == null
                ? 'Looks for alerts that were missed'
                : null,
            child: TextButton(
              onPressed: !known || _busy != null ? null : fault?.go ?? _scan,
              style: TextButton.styleFrom(
                foregroundColor: SpendWiseColors.dim,
                disabledForegroundColor: SpendWiseColors.dim,
                minimumSize: const Size(48, 48),
                textStyle: SpendWiseType.eyebrow,
              ),
              child: Text.rich(
                TextSpan(
                  text: words,
                  children: [
                    if (known && fault != null && _busy == null)
                      TextSpan(
                        text: ' ${fault.action}',
                        style: TextStyle(color: SpendWiseColors.keep),
                      ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Looking asks Android for the listener back. When it does not come, only
  /// the switch in Android's own settings brings it.
  Future<void> _reconnect() async {
    setState(() => _busy = 'Reconnecting…');
    try {
      final result = await _model.uiScanNotificationTray();
      if (result.status != NotificationTrayScanViewStatus.completed) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      await _model.uiCheckCapture();
      if (mounted && !_connected) await _model.requestNotificationAccess();
    } catch (_) {
      if (mounted) await _model.requestNotificationAccess();
    } finally {
      if (mounted) {
        setState(() => _busy = null);
        _watch();
      }
    }
  }

  Future<void> _scan() async {
    setState(() => _busy = 'Scanning…');
    try {
      final result = await _model.uiScanNotificationTray();
      if (!mounted) return;
      final message = switch (result.status) {
        NotificationTrayScanViewStatus.accessRequired =>
          'Notification access is off, so there is nothing to scan.',
        NotificationTrayScanViewStatus.listenerUnavailable =>
          'The capture service is not running yet. Try again in a moment.',
        NotificationTrayScanViewStatus.completed when result.queuedCount == 0 =>
          'Nothing new. Everything there is already recorded.',
        NotificationTrayScanViewStatus.completed =>
          'Picked up ${result.queuedCount} '
              '${result.queuedCount == 1 ? 'alert' : 'alerts'} you were missing.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not scan: $error')));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }
}
