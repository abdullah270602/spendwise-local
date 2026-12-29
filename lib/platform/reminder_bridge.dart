import 'package:flutter/services.dart';

/// The one notification this app can send, and the leave to send it.
///
/// The Android side keeps the list it is handed, encrypted, because the
/// ledger is closed when a morning comes. It is handed the whole list every
/// time, so what is no longer on it is no longer reminded of.
final class ReminderBridge {
  const ReminderBridge();

  static const channel = MethodChannel('com.spendwise.app/reminders');

  /// Whether the list was taken.
  Future<bool> publish(String list) => _ask('publish', list);

  /// Whether Android would show one now.
  Future<bool> allowed() => _ask('allowed');

  /// Asks the owner, through Android, and says what they answered.
  Future<bool> ask() => _ask('ask');

  Future<void> openSettings() => _ask('openSettings');

  Future<bool> _ask(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      // Tests and non-Android hosts.
      return false;
    }
  }
}
