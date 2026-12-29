import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/oklch.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/theme.dart';

/// Light mode has the colours dark mode has: the same hue, the same strength,
/// and all of one weight. Dark mode has the ones it always had.
void main() {
  tearDown(
    () => SpendWiseColors.apply(SpendWisePalette.sage, on: Ground.graphite),
  );

  /// Every colour a ground and a palette decide, as one number.
  int printOf(SpendWisePalette palette) {
    SpendWiseColors.apply(palette);
    final theme = SpendWiseTheme.dark;
    var hash = 0x811c9dc5;
    for (final colour in [
      SpendWiseColors.keep,
      SpendWiseColors.spend,
      SpendWiseColors.mine,
      for (var i = 0; i < 64; i++) SpendWiseColors.category(i),
      SpendWiseColors.bg,
      SpendWiseColors.fg,
      SpendWiseColors.dim,
      SpendWiseColors.line,
      SpendWiseColors.edge,
      SpendWiseColors.surfaceRaised,
      SpendWiseColors.accentMuted,
      SpendWiseColors.warning,
      theme.colorScheme.primary,
      theme.colorScheme.error,
      theme.bottomSheetTheme.backgroundColor!,
    ]) {
      hash = ((hash ^ colour.toARGB32()) * 0x01000193) & 0xFFFFFFFF;
    }
    expect(theme.bottomSheetTheme.modalBarrierColor, isNull);
    expect(theme.dialogTheme.barrierColor, isNull);
    return hash;
  }

  test('dark is exactly what it was before light was relit', () {
    // Taken from the build before the relight. A number that moves here is a
    // dark mode that moved.
    expect(
      {
        for (final palette in SpendWisePalette.all)
          palette.id: printOf(palette),
      },
      {
        'sage': 1644795338,
        'ink': 4173724545,
        'brass': 1327058838,
        'tide': 2227065174,
        'orchard': 983360931,
        'slate': 4100977058,
      },
    );
  });

  test('a colour is as strong on paper as on graphite, and no stronger', () {
    for (final palette in SpendWisePalette.all) {
      if (palette.id == 'slate') continue; // Built by hand: it has no colour.
      for (final (i, dark) in palette.ramp.indexed) {
        final from = oklchOf(dark), to = oklchOf(palette.onPaper.ramp[i]);
        final turned = (from.h - to.h).abs() % (2 * math.pi);
        final which = '${palette.name} ${i + 1}';
        expect(to.c, lessThan(from.c + .004), reason: which);
        expect(to.c, greaterThan(from.c * .6), reason: which);
        if (from.c > .03) {
          expect(
            math.min(turned, 2 * math.pi - turned),
            lessThan(.08),
            reason: which,
          );
        }
      }
    }
  });

  test('no two tones of a palette, and no two neighbours, look alike', () {
    for (final palette in SpendWisePalette.all) {
      SpendWiseColors.apply(palette, on: Ground.paper);
      final all = [for (var i = 0; i < 64; i++) SpendWiseColors.category(i)];
      expect(all.toSet(), hasLength(64), reason: palette.name);
      if (palette.id != 'slate') {
        final ramp = palette.onPaper.ramp;
        for (var i = 0; i < ramp.length; i++) {
          for (var j = 0; j < i; j++) {
            expect(
              lookApart(ramp[i], ramp[j]),
              greaterThanOrEqualTo(.05),
              reason: '${palette.name} ${j + 1} and ${i + 1}',
            );
          }
        }
      }
      for (var i = 1; i < 24; i++) {
        expect(
          lookApart(all[i], all[i - 1]),
          greaterThanOrEqualTo(palette.id == 'slate' ? .02 : .045),
          reason: '${palette.name} $i and ${i + 1}',
        );
      }
    }
  });

  test('words keep 4.5 to 1 on paper, on white and on the review chip', () {
    for (final palette in SpendWisePalette.all) {
      SpendWiseColors.apply(palette, on: Ground.paper);
      final chip = Color.alphaBlend(
        SpendWiseColors.spend.withValues(alpha: .08),
        SpendWiseColors.surfaceRaised,
      );
      for (final (words, under) in [
        for (var i = 0; i < 64; i++)
          (SpendWiseColors.category(i), Ground.paper.bg),
        (SpendWiseColors.keep, Ground.paper.bg),
        (SpendWiseColors.mine, Ground.paper.bg),
        (SpendWiseColors.spend, chip),
      ]) {
        expect(
          contrastRatio(words, under),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.name}: $words on $under',
        );
      }
    }
  });
}
