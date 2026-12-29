import 'dart:math' as math;
import 'dart:ui';

/// A colour by how light it looks, how strong it is and its hue, on the OKLab
/// scale. Changing one of the three leaves the other two looking as they did,
/// which HSL does not: there, darkening a blue makes it a stronger one.
typedef Oklch = ({double l, double c, double h});

double _linear(double v) =>
    v <= .04045 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
double _coded(double v) =>
    v <= .0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4) - .055;

({double l, double a, double b}) _lab(Color colour) {
  final r = _linear(colour.r), g = _linear(colour.g), b = _linear(colour.b);
  double root(double v) => math.pow(v, 1 / 3).toDouble();
  final l = root(.4122214708 * r + .5363325363 * g + .0514459929 * b);
  final m = root(.2119034982 * r + .6806995451 * g + .1073969566 * b);
  final s = root(.0883024619 * r + .2817188376 * g + .6299787005 * b);
  return (
    l: .2104542553 * l + .7936177850 * m - .0040720468 * s,
    a: 1.9779984951 * l - 2.4285922050 * m + .4505937099 * s,
    b: .0259040371 * l + .7827717662 * m - .8086757660 * s,
  );
}

Oklch oklchOf(Color colour) {
  final (:l, :a, :b) = _lab(colour);
  return (l: l, c: math.sqrt(a * a + b * b), h: math.atan2(b, a));
}

/// The nearest a screen can show: where it cannot be that strong, it is as
/// strong as it can be.
Color fromOklch(Oklch of) {
  for (var c = of.c; ; c = math.max(0, c - .002)) {
    final a = c * math.cos(of.h), b = c * math.sin(of.h);
    final l = math.pow(of.l + .3963377774 * a + .2158037573 * b, 3);
    final m = math.pow(of.l - .1055613458 * a - .0638541728 * b, 3);
    final s = math.pow(of.l - .0894841775 * a - 1.2914855480 * b, 3);
    final rgb = [
      4.0767416621 * l - 3.3077115913 * m + .2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - .3413193965 * s,
      -.0041960863 * l - .7034186147 * m + 1.7076147010 * s,
    ];
    if (c > 0 && rgb.any((v) => v < -1e-4 || v > 1.0001)) continue;
    final [red, green, blue] = [
      for (final v in rgb) (_coded(v.clamp(0.0, 1.0)) * 255).round(),
    ];
    return Color.fromARGB(255, red, green, blue);
  }
}

/// How different two colours look. Side by side, .02 can just be told apart.
double lookApart(Color one, Color other) {
  final x = _lab(one), y = _lab(other);
  final l = x.l - y.l, a = x.a - y.a, b = x.b - y.b;
  return math.sqrt(l * l + a * a + b * b);
}
