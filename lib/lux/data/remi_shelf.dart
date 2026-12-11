/// Lux1547 v4: parsing for the From Remi shelf. The shelf is a
/// plain list of post references — one per line, or separated by
/// commas and spaces — imported from pasted text or a text file.
/// Each entry may be a bare post id, a full e621 post URL, or a
/// site-relative post path.
List<int> parseRemiShelf(String source) {
  final ids = <int>[];
  final seen = <int>{};
  for (final token in source.split(RegExp(r'[\s,;]+'))) {
    if (token.isEmpty) continue;
    final int? id = _idOf(token);
    if (id != null && seen.add(id)) ids.add(id);
  }
  return ids;
}

int? _idOf(String token) {
  final bare = int.tryParse(token);
  if (bare != null && bare > 0) return bare;
  final match =
      RegExp(r'/posts/(\d+)').firstMatch(token) ??
      RegExp(r'[?&]id=(\d+)').firstMatch(token) ??
      RegExp(r'^#?(\d+)$').firstMatch(token);
  if (match == null) return null;
  final id = int.tryParse(match.group(1)!);
  return id != null && id > 0 ? id : null;
}

/// Encodes the shelf for storage: one id per line.
String encodeRemiShelf(List<int> ids) => ids.join('\n');
