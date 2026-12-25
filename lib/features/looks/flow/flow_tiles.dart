import 'dart:math' as math;
import 'dart:ui';

const tileGap = 5.0;

/// The least a tile can be and still be read and touched, at [text] times the
/// default size: wide enough for its mark beside its name, or tall enough for
/// the mark to stand over it.
double tileShort(double text) => 25 + 37 * text;
double tileTall(double text) => 56 + 60 * text;
double _broad(double text, double width) => math.min(146 * text, width);
double _slim(double text) => 108 * text;

/// Lays balances out as one block of tiles, each as large as its amount at
/// [scale] square pixels to the unit, and gives back the block's height.
///
/// An amount too small to be read at that scale is given the smallest tile
/// there is. [amounts] run from the largest to the smallest.
({double height, List<Rect> tiles}) layTiles(
  List<int> amounts, {
  required double width,
  required double scale,
  required double text,
}) {
  final least = _broad(text, width) * tileShort(text);
  final sizes = [
    for (final amount in amounts) math.max(least, amount.abs() * scale),
  ];

  // The best way to lay the last few, then the last few and one more.
  final best = List<({double cost, List<Rect> course, int next})?>.filled(
    sizes.length + 1,
    null,
  );
  best[sizes.length] = (cost: 0, course: const [], next: sizes.length);
  for (var from = sizes.length - 1; from >= 0; from--) {
    for (var n = 1; n <= math.min(4, sizes.length - from); n++) {
      final part = sizes.sublist(from, from + n);
      for (final course in _courses(part, width, text)) {
        final rest = best[from + n]!;
        // A tile larger than one that stands for more would be a lie.
        final row = [...course, ...rest.course.take(1)];
        var lies = 0;
        for (var i = 1; i < row.length; i++) {
          final more = amounts[from + i - 1].abs() > amounts[from + i].abs();
          if (more && _area(row[i]) > _area(row[i - 1]) * 1.02) lies++;
        }
        final cost = _cost(course, part) + rest.cost + 20 * lies;
        if (best[from]?.cost case final least? when least <= cost) continue;
        best[from] = (cost: cost, course: course, next: from + n);
      }
    }
  }

  final tiles = <Rect>[];
  var y = 0.0;
  for (var i = 0; i < sizes.length; i = best[i]!.next) {
    final course = best[i]!.course;
    tiles.addAll(course.map((tile) => tile.translate(0, y)));
    y += course.map((tile) => tile.bottom).reduce(math.max) + tileGap;
  }
  return (height: math.max(0, y - tileGap), tiles: tiles);
}

/// The ways one course can be built: side by side, or the first of them with
/// the others stacked at its side.
Iterable<List<Rect>> _courses(
  List<double> sizes,
  double width,
  double text,
) sync* {
  final whole = sizes.reduce((a, b) => a + b);
  final short = tileShort(text);
  final n = sizes.length;

  if (n <= 3) {
    final clear = width - tileGap * (n - 1);
    final tall = math.max(short, whole / clear);
    final narrow = tall < tileTall(text) ? _broad(text, width) : _slim(text);
    final wide = _shares(sizes, clear, narrow);
    if (wide != null) {
      var x = 0.0;
      yield [
        for (final w in wide)
          Rect.fromLTWH((x += w + tileGap) - w - tileGap, 0, w, tall),
      ];
    }
  }
  if (n >= 3) {
    final stack = sizes.sublist(1);
    final gaps = tileGap * (n - 2);
    final tall = math.max((n - 1) * short + gaps, whole / (width - tileGap));
    final side = (stack.reduce((a, b) => a + b) / (tall - gaps)).clamp(
      _broad(text, width),
      double.infinity,
    );
    final first = width - tileGap - side;
    final high = _shares(stack, tall - gaps, short);
    if (first >= _slim(text) && tall >= tileTall(text) && high != null) {
      var y = 0.0;
      yield [
        Rect.fromLTWH(0, 0, first, tall),
        for (final h in high)
          Rect.fromLTWH(
            first + tileGap,
            (y += h + tileGap) - h - tileGap,
            side,
            h,
          ),
      ];
    }
  }
}

/// Splits [space] by [sizes], none of them under [least]; null if it cannot.
List<double>? _shares(List<double> sizes, double space, double least) {
  if (least * sizes.length > space + .01) return null;
  final shares = List.filled(sizes.length, least);
  var left = space, weight = sizes.fold(0.0, (a, b) => a + b);
  // The smallest are settled first; the rest divide what remains.
  for (var i = sizes.length - 1; i >= 0; i--) {
    shares[i] = math.max(least, left * sizes[i] / weight);
    left -= shares[i];
    weight -= sizes[i];
  }
  return shares;
}

double _area(Rect tile) => tile.width * tile.height;

/// How far a course is from the truth, and from being pleasant to look at.
double _cost(List<Rect> course, List<double> sizes) {
  var cost = 0.0;
  for (var i = 0; i < course.length; i++) {
    final tile = course[i];
    cost += 2 * math.log(_area(tile) / sizes[i]).abs();
    cost += .35 * math.log(tile.width / tile.height / 1.5).abs();
  }
  return cost;
}
