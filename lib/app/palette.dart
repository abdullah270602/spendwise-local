import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ground.dart';

/// The lowest contrast a tone a person reads as text may have against the
/// paper ground: WCAG AA for body copy.
///
/// It is a floor on the *light* palettes only. The graphite ones shipped
/// years ago with two tones under it (Slate's `mine` at 3.90:1, Brass's
/// `spend` at 4.35:1) and relighting is not the moment to restyle them
/// without being asked.
const paperBodyFloor = 4.5;

/// A dark-ground tone, capped for paper.
///
/// This is `paperTone` from `lib/features/reports/spending_report.dart`, line
/// for line, minus the conversion to a `PdfColor`. It is repeated rather than
/// shared because the exporter is correct as it stands and is not a file this
/// change is allowed to edit; `paper_relight_matches_the_exporter_test.dart`
/// reads both and fails if they ever stop agreeing.
Color paperCap(Color source) {
  final hsl = HSLColor.fromColor(source);
  final lightness = math.min(hsl.lightness, 0.35);
  final saturation = (hsl.saturation * 1.25).clamp(0.0, 1.0);
  return hsl.withLightness(lightness).withSaturation(saturation).toColor();
}

/// A dark-ground tone, re-lit for paper and then made legible on it.
///
/// The cap alone leaves five of the fifty-five tones short of AA against
/// `Ground.paper.bg`: Brass's `keep` at 4.11:1, its ramp's fifth and seventh
/// at 3.88 and 4.08, and Tide's `keep` and second ramp slot at 3.74 and 4.47.
/// Each of those could be hand-picked, and the design note that chose this
/// ground proposes exactly that. Walking the lightness down until the tone
/// clears the floor lands on the same five tones and no others, costs six
/// lines, and means the sixth palette somebody adds cannot arrive under AA
/// without anyone noticing -- which is the whole failure this is guarding.
Color relitForPaper(Color source) {
  var hsl = HSLColor.fromColor(paperCap(source));
  while (hsl.lightness > 0 &&
      contrastRatio(hsl.toColor(), Ground.paper.bg) < paperBodyFloor) {
    hsl = hsl.withLightness(math.max(0, hsl.lightness - 0.005));
  }
  return hsl.toColor();
}

/// The one thing a user can restyle.
///
/// The graphite ground and the typography are the app's identity and never
/// change. What varies is the semantic trio — did the money stay, did it
/// leave, did it only move between your own accounts — plus the category ramp
/// derived from it. Every palette here is low-chroma on a dark ground and
/// tested against the same background, so none of them can make the app ugly:
/// this is a choice of temperament, not a theme engine.
///
/// "The same background" is what a light mode takes away, so each palette now
/// has a twin: [onPaper], relit through [relitForPaper]. The twin is derived
/// rather than declared, except for Slate, which the derivation destroys --
/// see [slateOnPaper].
@immutable
final class SpendWisePalette {
  const SpendWisePalette({
    required this.id,
    required this.name,
    required this.blurb,
    required this.keep,
    required this.spend,
    required this.mine,
    required this.ramp,
  });

  final String id;
  final String name;

  /// One line in the picker, so the choice reads as a mood rather than a swatch.
  final String blurb;

  final Color keep;
  final Color spend;
  final Color mine;
  final List<Color> ramp;

  /// The default. The id predates the glaze and is what is stored on phones,
  /// so it stays.
  static const sage = SpendWisePalette(
    id: 'sage',
    name: 'Celeste & persimmon',
    blurb: 'The house glaze. Clear blue kept, warm orange gone.',
    keep: Color(0xFF8CD3E0),
    spend: Color(0xFFFF8A62),
    mine: Color(0xFFE3C878),
    ramp: [
      Color(0xFFFF8A62),
      Color(0xFFE3C878),
      Color(0xFF8CD3E0),
      Color(0xFFA99CE6),
      Color(0xFF7CCB9E),
      Color(0xFFE794B2),
      Color(0xFF7C9FD0),
      Color(0xFF93A3A5),
    ],
  );

  /// Cool and clinical: porcelain kept, one hot red.
  static const ink = SpendWisePalette(
    id: 'ink',
    name: 'Porcelain & vermilion',
    blurb: 'Near white, with one red that only means money leaving.',
    keep: Color(0xFFDCE5E6),
    spend: Color(0xFFFF6350),
    mine: Color(0xFF8C9CA8),
    ramp: [
      Color(0xFFFF6350),
      Color(0xFFC9A79E),
      Color(0xFF8C9CA8),
      Color(0xFFA79DB8),
      Color(0xFFDCE5E6),
      Color(0xFFD98479),
      Color(0xFF92A596),
      Color(0xFF6E7C80),
    ],
  );

  /// Warm: honey kept, madder spent.
  static const brass = SpendWisePalette(
    id: 'brass',
    name: 'Honey & madder',
    blurb: 'Warm throughout. Amber kept, deep red gone.',
    keep: Color(0xFFE8C27A),
    spend: Color(0xFFEC6F55),
    mine: Color(0xFFA3AB8E),
    ramp: [
      Color(0xFFEC6F55),
      Color(0xFFE8C27A),
      Color(0xFFA3AB8E),
      Color(0xFFC79A6C),
      Color(0xFFF2DCAA),
      Color(0xFFC9614E),
      Color(0xFFB0A45E),
      Color(0xFF8C8375),
    ],
  );

  /// Jade kept, coral spent.
  static const tide = SpendWisePalette(
    id: 'tide',
    name: 'Jade & coral',
    blurb: 'Green kept, soft coral gone.',
    keep: Color(0xFF62CFB3),
    spend: Color(0xFFFF917C),
    mine: Color(0xFF83AEE0),
    ramp: [
      Color(0xFFFF917C),
      Color(0xFFE6BC7F),
      Color(0xFF83AEE0),
      Color(0xFFA89EDC),
      Color(0xFF62CFB3),
      Color(0xFFE39BA0),
      Color(0xFF8FC48E),
      Color(0xFF7F959B),
    ],
  );

  /// Eight hues a person can actually tell apart.
  ///
  /// The other four palettes are moods, and each picks its ramp out of a
  /// narrow slice of the wheel -- which is right for a shape with two
  /// branches in it and wrong the moment a category breakdown asks the eye
  /// to hold eight tones at once and match each to a row. Here the ramp is
  /// the point: warm red, amber, blue, violet, green, rose, teal, graphite,
  /// spaced around the wheel rather than along one edge of it, so no two
  /// neighbours collapse into each other at the width of a bar.
  ///
  /// `keep` and `spend` still carry the meaning they carry everywhere else,
  /// and they still have to be the two most separable tones in the set,
  /// because they are the only two that mean a direction rather than a name.
  static const orchard = SpendWisePalette(
    id: 'orchard',
    name: 'Orchard',
    blurb: 'The widest spread of colour. Built for telling categories apart.',
    keep: Color(0xFF8ED39C),
    spend: Color(0xFFFF7A70),
    mine: Color(0xFF68B0E2),
    ramp: [
      Color(0xFFFF7A70),
      Color(0xFFF4B653),
      Color(0xFF68B0E2),
      Color(0xFFA587EC),
      Color(0xFF8ED39C),
      Color(0xFFF08CC2),
      Color(0xFF45BFC6),
      Color(0xFF8B989D),
    ],
  );

  /// One hue, two ends: nothing but slate and the absence of it.
  static const slate = SpendWisePalette(
    id: 'slate',
    name: 'Slate',
    blurb: 'Almost no colour at all. Direction reads from weight, not hue.',
    keep: Color(0xFFB9C2C6),
    spend: Color(0xFF8C949A),
    mine: Color(0xFF69737A),
    ramp: [
      Color(0xFFB9C2C6),
      Color(0xFF9AA4AA),
      Color(0xFF8C949A),
      Color(0xFF7B848A),
      Color(0xFF69737A),
      Color(0xFFA6B0B5),
      Color(0xFF5C666C),
      Color(0xFF454D52),
    ],
  );

  /// Slate, hand-built for paper rather than derived.
  ///
  /// Slate's entire identity is lightness spread: its blurb says direction
  /// reads from weight, not hue, and its three tones sit 0.306 apart in
  /// lightness on graphite. [paperCap] holds lightness to 0.35, and all three
  /// of Slate's tones are above that, so all three land on 0.35 -- a spread
  /// of 0.000 and three greys nobody can tell apart. The one palette whose
  /// argument is weight is the one palette the relight has nothing to say
  /// about.
  ///
  /// So it is built by hand, and built inverted: on graphite `keep` is the
  /// lightest of the three because light is what separates a tone from a
  /// near-black ground, and on paper it is the darkest for the same reason.
  /// The ladder runs from lightness 0.23 to 0.44 -- narrower than graphite's
  /// 0.306 because paper allows less room before a tone stops clearing AA,
  /// but a real ladder, and in the same order. The ramp mirrors the dark
  /// ramp's own rungs onto that range, so the sixth slot still jumps back
  /// toward the heavy end exactly as it does on graphite.
  static const slateOnPaper = SpendWisePalette(
    id: 'slate',
    name: 'Slate',
    blurb: 'Almost no colour at all. Direction reads from weight, not hue.',
    keep: Color(0xFF333D42),
    spend: Color(0xFF4E595F),
    mine: Color(0xFF626E74),
    ramp: [
      Color(0xFF333D42),
      Color(0xFF404B51),
      Color(0xFF475259),
      Color(0xFF4E5A61),
      Color(0xFF566269),
      Color(0xFF3B464B),
      Color(0xFF5D696F),
      Color(0xFF636F76),
    ],
  );

  static const all = <SpendWisePalette>[sage, ink, brass, tide, orchard, slate];

  static SpendWisePalette byId(String? id) =>
      all.firstWhere((item) => item.id == id, orElse: () => sage);

  /// This palette as it is drawn on [Ground.paper].
  ///
  /// Cached, because it is asked for on every repaint and the relight walks
  /// a lightness loop per tone.
  SpendWisePalette get onPaper => _paperTwins[id] ??= SpendWisePalette(
    id: id,
    name: name,
    blurb: blurb,
    keep: relitForPaper(keep),
    spend: relitForPaper(spend),
    mine: relitForPaper(mine),
    ramp: [for (final tone in ramp) relitForPaper(tone)],
  );

  static final Map<String, SpendWisePalette> _paperTwins = {
    slate.id: slateOnPaper,
  };
}
