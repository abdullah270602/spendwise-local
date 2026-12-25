import 'dart:math' as math;

import 'package:flutter/material.dart';

/// WCAG 2.1 relative luminance.
double relativeLuminance(Color colour) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(colour.r) +
      0.7152 * channel(colour.g) +
      0.0722 * channel(colour.b);
}

/// WCAG 2.1 contrast ratio, 1.0 (identical) to 21.0 (black on white).
double contrastRatio(Color a, Color b) {
  final first = relativeLuminance(a);
  final second = relativeLuminance(b);
  final lighter = math.max(first, second);
  final darker = math.min(first, second);
  return (lighter + 0.05) / (darker + 0.05);
}

/// The surface the whole app is drawn on, and every value the surface decides.
///
/// SpendWise had one ground for its entire life, so the ground's colours were
/// five constants and the numbers derived from them were literals scattered
/// across the widgets that used them. Two grounds turns each of those into a
/// question with two answers, and the ones that matter are not the obvious
/// ones: a translucent fill and an alpha floor both *reverse direction* when
/// the ground goes light, because partial alpha walks a tone toward whatever
/// is behind it. On graphite that is away from the text; on paper it is
/// straight at it.
///
/// Gathering them here is what keeps that honest. Everything on this class is
/// a property of the surface, so adding a third ground is a matter of
/// answering the same questions again rather than of hunting for literals.
@immutable
final class Ground {
  const Ground({
    required this.id,
    required this.brightness,
    required this.bg,
    required this.fg,
    required this.dim,
    required this.line,
    required this.edge,
    required this.raised,
    required this.accentMuted,
    required this.warning,
    required this.keptBranchAlpha,
    required this.spentBranchAlpha,
    required this.savedBranchAlpha,
    required this.seamAlpha,
  });

  final String id;
  final Brightness brightness;

  /// Everything sits on this.
  final Color bg;

  /// Primary text and the only "solid block" fill.
  final Color fg;

  /// Secondary text, axis labels, metadata.
  final Color dim;

  /// Hairline between rows -- barely there on purpose.
  final Color line;

  /// Visible edge: borders that must read as a boundary.
  final Color edge;

  /// What rises off the ground: the bar, a sheet, a panel of rows.
  final Color raised;

  /// A pale wash of the accent. Legacy; kept so the alias still resolves.
  final Color accentMuted;

  /// Amber. Not a palette tone: it means "this needs attention" and must not
  /// move when the user restyles what money did.
  final Color warning;

  /// How solid the Home ribbon's four fills are drawn.
  ///
  /// These invert. On graphite a partial alpha walks the tone toward
  /// near-black -- away from the pale text -- and the branch gains presence;
  /// the kept branch measures 1.81:1 against the ground at 0.30. On paper the
  /// same 0.30 walks the same branch toward the ground and it measures
  /// 1.48:1, a fifth of its separation gone. 0.44 and 0.51 are the alphas
  /// that put the kept and spent branches back at graphite's exact numbers,
  /// 1.82:1 and 2.20:1. The two `mine` branches barely move -- computed at
  /// 0.33 and 0.29 against graphite's 0.34 and 0.30 -- but they live here
  /// too, because "it happened not to matter for this tone" is not a reason
  /// to leave a literal somewhere a third ground would not find it.
  final double keptBranchAlpha;
  final double spentBranchAlpha;
  final double savedBranchAlpha;
  final double seamAlpha;

  bool get isLight => brightness == Brightness.light;

  /// Kiln-dark: a black with petrol in it, so the glazes sit in something
  /// rather than on nothing.
  static const graphite = Ground(
    id: 'graphite',
    brightness: Brightness.dark,
    bg: Color(0xFF0B1113),
    fg: Color(0xFFEDF3F2),
    dim: Color(0xFF8A9A9C),
    line: Color(0xFF172023),
    edge: Color(0xFF2A373A),
    raised: Color(0xFF131B1E),
    accentMuted: Color(0xFF16282C),
    warning: Color(0xFFE3B95F),
    keptBranchAlpha: .30,
    spentBranchAlpha: .48,
    savedBranchAlpha: .34,
    seamAlpha: .30,
  );

  /// Bisque under daylight: a cool off-white, with pure white kept for the
  /// surfaces that rise off it.
  static const paper = Ground(
    id: 'paper',
    brightness: Brightness.light,
    bg: Color(0xFFF1F4F3),
    fg: Color(0xFF0D1719),
    dim: Color(0xFF55656A),
    line: Color(0xFFDFE6E5),
    edge: Color(0xFFC2CDCC),
    raised: Color(0xFFFFFFFF),
    accentMuted: Color(0xFFDCEBEC),
    // Relit like every other tone, then darkened until it clears 4.5:1: the
    // amber that reads as a warning on graphite is 2.2:1 on paper, which is
    // decoration rather than a warning.
    warning: Color(0xFF82600F),
    keptBranchAlpha: .44,
    spentBranchAlpha: .51,
    savedBranchAlpha: .33,
    seamAlpha: .29,
  );

  static const all = <Ground>[graphite, paper];

  static Ground of(Brightness brightness) =>
      brightness == Brightness.light ? paper : graphite;
}
