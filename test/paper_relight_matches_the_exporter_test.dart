import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/features/reports/spending_report.dart';

/// There are now two copies of the relight that takes a dark-ground tone to
/// paper: `paperTone` in the PDF exporter, which has printed every report
/// SpendWise has ever made, and `paperCap` in `palette.dart`, which lights the
/// screen.
///
/// It is two because the screen needs a `Color` where the exporter needs a
/// `PdfColor`. The grounds beneath them differ now, on purpose: the PDF prints
/// on warm paper and the app's light ground is cooler. The tones do not: a
/// category that is one colour in the app and another in the report it exports
/// is the drift this catches.
void main() {
  test(
    'every palette tone relights to the same colour on screen as on paper',
    () {
      for (final palette in SpendWisePalette.all) {
        final tones = <String, Color>{
          'keep': palette.keep,
          'spend': palette.spend,
          'mine': palette.mine,
          for (var i = 0; i < palette.ramp.length; i++)
            'ramp ${i + 1}': palette.ramp[i],
        };
        for (final entry in tones.entries) {
          expect(
            paperCap(entry.value).toARGB32(),
            paperTone(entry.value).toInt(),
            reason:
                '${palette.name} ${entry.key}: the screen and the exporter '
                'relight the same tone differently',
          );
        }
      }
    },
  );
}
