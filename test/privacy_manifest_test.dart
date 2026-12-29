import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android manifests preserve the local-only privacy boundary', () {
    final manifests = [
      'android/app/src/main/AndroidManifest.xml',
      'android/app/src/debug/AndroidManifest.xml',
      'android/app/src/profile/AndroidManifest.xml',
    ].map((path) => File(path).readAsStringSync()).join('\n');

    expect(manifests, isNot(contains('android.permission.INTERNET')));
    expect(manifests, contains('android:allowBackup="false"'));
    expect(manifests, contains('android:usesCleartextTraffic="false"'));
    expect(
      manifests,
      contains('android.permission.BIND_NOTIFICATION_LISTENER_SERVICE'),
    );
  });

  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync()
      .replaceAll(RegExp('<!--.*?-->', dotAll: true), '');

  test('asks for three permissions, and names them here', () {
    expect(
      RegExp(r'<uses-permission android:name="android\.permission\.(\w+)"')
          .allMatches(manifest)
          .map((it) => it[1]),
      ['USE_BIOMETRIC', 'POST_NOTIFICATIONS', 'RECEIVE_BOOT_COMPLETED'],
    );
  });

  test('other apps reach only the doors meant for them', () {
    final open = [
      for (final part in RegExp(
        r'<(activity|service|receiver|provider)\b.*?>',
        dotAll: true,
      ).allMatches(manifest))
        if (part[0]!.contains('android:exported="true"'))
          RegExp(r'android:name="([^"]+)"')
              .firstMatch(part[0]!)![1]!
              .split('.')
              .last,
    ];
    expect(open, contains('IncomingActivity'));
    expect(open, isNot(contains('ReminderReceiver')));
    expect(open, isNot(contains('ReminderTapActivity')));
  });

  test('another app can hand over plain text and nothing else', () {
    expect(
      RegExp('android:mimeType="([^"]+)"')
          .allMatches(manifest)
          .map((it) => it[1]),
      everyElement('text/plain'),
    );
    expect(manifest, isNot(contains('SEND_MULTIPLE')));
  });

  test('only the reminder ever sends a notification', () {
    final senders = [
      for (final file in Directory(
        'android/app/src/main/kotlin',
      ).listSync(recursive: true).whereType<File>())
        if (RegExp(r'\.notify\(|Notification\.Builder')
            .hasMatch(file.readAsStringSync()))
          file.uri.pathSegments.last,
    ];
    expect(senders, ['Reminders.kt']);
  });
}
