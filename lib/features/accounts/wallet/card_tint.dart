import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';

/// Tints already worked out, by app and the size of its icon: an app that
/// changes its icon changes that too.
final _known = <(String, int), Color?>{};

(String, int) _key(SourceViewData app) =>
    (app.packageName, app.iconPng?.length ?? 0);

/// The colour an app's icon is mostly made of, if it has been read already.
Color? knownTint(SourceViewData app) => _known[_key(app)];

/// Reads it, once per icon for as long as the app runs.
Future<Color?> readTint(SourceViewData app) async {
  final key = _key(app);
  if (_known.containsKey(key)) return _known[key];
  try {
    final codec = await ui.instantiateImageCodec(
      app.iconPng!,
      targetWidth: 24,
      targetHeight: 24,
    );
    final image = (await codec.getNextFrame()).image;
    final pixels = await image.toByteData();
    image.dispose();
    codec.dispose();
    return _known[key] = dominant(pixels!.buffer.asUint8List());
  } on Object {
    // An icon that cannot be read tints nothing; the account's tone stands in.
    return _known[key] = null;
  }
}

/// The strongest hue in [rgba], as its own average. Paper white and black
/// lettering say nothing about whose icon it is, so they carry no weight
/// unless there is nothing else.
@visibleForTesting
Color? dominant(Uint8List rgba) {
  const bins = 12;
  final weight = List.filled(bins, 0.0);
  final sum = List.generate(bins, (_) => [0.0, 0.0, 0.0]);
  var seen = 0, grey = 0.0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    seen++;
    final hsv = HSVColor.fromColor(
      Color.fromARGB(255, rgba[i], rgba[i + 1], rgba[i + 2]),
    );
    grey += hsv.value;
    final w = hsv.saturation * hsv.value;
    if (w < .12) continue;
    final bin = (hsv.hue / 360 * bins).floor() % bins;
    weight[bin] += w;
    for (var c = 0; c < 3; c++) {
      sum[bin][c] += rgba[i + c] / 255 * w;
    }
  }
  if (seen == 0) return null;
  // Yellow cannot be muted and stay yellow, so an icon with a second colour
  // is known by that one.
  double claim(int bin) => bin == 1 ? weight[bin] * .12 : weight[bin];
  var best = 0;
  for (var bin = 1; bin < bins; bin++) {
    if (claim(bin) > claim(best)) best = bin;
  }
  final most = weight[best];
  if (most < seen * .015) {
    final v = grey / seen;
    return Color.from(alpha: 1, red: v, green: v, blue: v);
  }
  final [r, g, b] = sum[best];
  return Color.from(alpha: 1, red: r / most, green: g / most, blue: b / most);
}

/// What stands in for a bank's colour when the phone has no icon to read one
/// from: one of the category tones, always the same for the same name.
Color accountTint(AccountViewData account) {
  final ramp = SpendWiseColors.palette.ramp;
  final sum = account.name.trim().codeUnits.fold(7, (a, b) => a * 31 + b);
  return ramp[(sum & 0xFFFF) % ramp.length];
}

/// [tint] as a card is made of it: the hue kept, the strength taken down, and
/// every card brought to about one depth so that no bank shouts over another
/// and the same light ink reads on all of them. [step] deepens it a little;
/// [depth] is the luminance to use instead.
Color cardColor(Color tint, {double step = 0, double? depth}) {
  var hsl = HSLColor.fromColor(tint);
  // A dark yellow is olive, which no bank is. Burnish it instead.
  if (hsl.saturation > .06 && hsl.hue > 34 && hsl.hue < 80) {
    hsl = hsl.withHue(27);
  }
  final muted = hsl.withSaturation(math.min(hsl.saturation, .44));
  final target =
      depth ?? (SpendWiseColors.ground.isLight ? .102 : .088) * (1 - .3 * step);
  var low = 0.0, high = 1.0;
  for (var i = 0; i < 12; i++) {
    final mid = (low + high) / 2;
    relativeLuminance(muted.withLightness(mid).toColor()) < target
        ? low = mid
        : high = mid;
  }
  return muted.withLightness(low).toColor();
}
