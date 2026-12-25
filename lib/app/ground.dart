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
/// Everything here is a property of the surface, so a third ground would be a
/// matter of answering the same questions again rather than hunting literals.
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
  );

  static const all = <Ground>[graphite, paper];

  static Ground of(Brightness brightness) =>
      brightness == Brightness.light ? paper : graphite;
}
