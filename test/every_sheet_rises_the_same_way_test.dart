import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Two sheets one after the other have to feel like one app, so there is one
/// way to raise one. Flutter's own has another movement.
void main() {
  test('every sheet is raised by showEntrySheet', () {
    final others = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('widgets${Platform.pathSeparator}sheet.dart') &&
            RegExp(r'showModalBottomSheet[<(]')
                .hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(others, isEmpty);
    expect(
      File('lib/widgets/sheet.dart').readAsStringSync(),
      contains('sheetAnimationStyle'),
    );
  });
}
