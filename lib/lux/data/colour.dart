import 'dart:math';
import 'dart:typed_data';

/// Lux1547 v4: dominant-colour maths for the colour filter.
///
/// Colours are handled as 32-bit ARGB integers so they can live in
/// preferences and tests without a UI dependency.

/// Computes the dominant colour of an image from its decoded RGBA
/// pixels (4 bytes per pixel, as produced by the image codec).
///
/// Near-transparent pixels are skipped, and the remaining pixels are
/// averaged in coarse buckets so a single stray pixel cannot drag
/// the result; the largest bucket's average wins.
int? dominantColour(Uint8List rgba, {int bucketBits = 3}) {
  final buckets = <int, List<int>>{};
  for (int i = 0; i + 3 < rgba.length; i += 4) {
    final int alpha = rgba[i + 3];
    if (alpha < 128) continue;
    final int r = rgba[i];
    final int g = rgba[i + 1];
    final int b = rgba[i + 2];
    final int shift = 8 - bucketBits;
    final int key =
        ((r >> shift) << (bucketBits * 2)) |
        ((g >> shift) << bucketBits) |
        (b >> shift);
    final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
    bucket[0] += r;
    bucket[1] += g;
    bucket[2] += b;
    bucket[3] += 1;
  }
  if (buckets.isEmpty) return null;
  List<int>? best;
  for (final bucket in buckets.values) {
    if (best == null || bucket[3] > best[3]) best = bucket;
  }
  final winner = best!;
  final int count = winner[3];
  return 0xFF000000 |
      ((winner[0] ~/ count) << 16) |
      ((winner[1] ~/ count) << 8) |
      (winner[2] ~/ count);
}

/// A perceptual-ish distance between two ARGB colours: red is
/// weighted by the mean red of the pair, as in the classic
/// low-cost colour distance used for palette matching.
double colourDistance(int a, int b) {
  final int ar = (a >> 16) & 0xFF;
  final int ag = (a >> 8) & 0xFF;
  final int ab = a & 0xFF;
  final int br = (b >> 16) & 0xFF;
  final int bg = (b >> 8) & 0xFF;
  final int bb = b & 0xFF;
  final double meanRed = (ar + br) / 2;
  final int dr = ar - br;
  final int dg = ag - bg;
  final int db = ab - bb;
  return sqrt(
    (2 + meanRed / 256) * dr * dr +
        4 * dg * dg +
        (2 + (255 - meanRed) / 256) * db * db,
  );
}

/// Sorts [items] so the ones whose dominant colour is closest to
/// [target] come first. Items whose colour is unknown keep their
/// relative order, after every item with a known colour. The sort
/// is stable and never drops an item: the colour filter re-sorts,
/// it does not hide.
List<T> sortByColour<T>(
  List<T> items,
  int? Function(T item) colourOf,
  int target,
) {
  final known = <(double, int, T)>[];
  final unknown = <T>[];
  for (int i = 0; i < items.length; i++) {
    final int? colour = colourOf(items[i]);
    if (colour == null) {
      unknown.add(items[i]);
    } else {
      known.add((colourDistance(colour, target), i, items[i]));
    }
  }
  known.sort((a, b) {
    final byDistance = a.$1.compareTo(b.$1);
    return byDistance != 0 ? byDistance : a.$2.compareTo(b.$2);
  });
  return [...known.map((e) => e.$3), ...unknown];
}
