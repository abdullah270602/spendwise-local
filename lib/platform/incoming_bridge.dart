import 'package:flutter/services.dart';

/// What another app, or this app's own reminder, asked to have opened.
///
/// [text] is a message somebody sent here. It comes from any app at all, so
/// it is only ever read, never obeyed, and nothing is saved from it.
/// [subscription] is the key of the one a reminder was about.
typedef Incoming = ({String? text, String? subscription});

/// The one way in from outside, besides the notification listener.
///
/// The Android side keeps what arrived in memory until it is taken, and
/// taking it is what lets go of it: turning the phone or coming back to the
/// app cannot open the same message twice.
final class IncomingBridge {
  const IncomingBridge();

  static const channel = MethodChannel('com.spendwise.app/incoming');

  /// The longest message read. A bank's is a tenth of this.
  static const longest = 2000;

  Future<Incoming?> take() async {
    try {
      final got = await channel.invokeMapMethod<String, Object?>('take');
      final text = got?['text'];
      final key = got?['subscription'];
      if (text is! String && key is! String) return null;
      return (
        text: text is String ? plain(text) : null,
        subscription: key is String ? key : null,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      // Tests and non-Android hosts.
      return null;
    }
  }

  /// Calls [arrived] when something comes while the app is already open.
  void listen(void Function()? arrived) => channel.setMethodCallHandler(
    arrived == null
        ? null
        : (call) async {
            if (call.method == 'arrived') arrived();
          },
  );

  /// Cut to [longest], without the characters that are not text: control
  /// codes, and the ones that turn the direction of a line around.
  static String plain(String text) =>
      (text.length > longest ? text.substring(0, longest) : text).replaceAll(
        RegExp(
          '[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200b-\u200f'
          '\u202a-\u202e\u2060-\u206f\ufeff\ufffc]',
        ),
        ' ',
      );
}
