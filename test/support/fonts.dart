import 'package:flutter/services.dart';

/// The app's own type, for a test of whether something fits. The one a test is
/// given otherwise draws every letter as wide as it is tall.
Future<void> loadGlaze() async {
  for (final (family, weights) in [
    ('GlazeSans', [400, 500, 600, 700]),
    ('GlazeSansWide', [500, 600]),
  ]) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
}
