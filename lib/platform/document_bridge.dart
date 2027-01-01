import 'package:flutter/services.dart';

/// What the owner puts somewhere of their own choosing.
final class DocumentBridge {
  const DocumentBridge();

  static const _channel = MethodChannel('com.spendwise.app/documents');

  /// Copies [file] to a place the owner picks, then reads it back from there.
  ///
  /// False when they picked nowhere. Throws when what is there is not what was
  /// written.
  Future<bool> save(String file, {required String as}) async =>
      await _channel.invokeMethod<bool>('save', {'path': file, 'name': as}) ??
      false;

  /// Offers [text] to the other apps on the phone. Which one gets it, if any,
  /// is picked there.
  Future<void> send(String text) =>
      _channel.invokeMethod<void>('send', {'text': text});
}
