import 'dart:convert';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';

/// Lux1547 v2: the sources of the Favourites Live feed — artists and
/// general tags drawn from the user's favourited posts. Individual
/// sources can be muted (the bell toggles in the feed's drawer); muted
/// sources stay in the list but leave the search.
class FavLiveSources {
  const FavLiveSources({
    this.artists = const [],
    this.tags = const [],
    this.muted = const [],
  });

  factory FavLiveSources.decode(String source) {
    if (source.isEmpty) return const FavLiveSources();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const FavLiveSources();
    }
    if (decoded is! Map<String, dynamic>) return const FavLiveSources();
    final json = decoded;
    List<String> list(String key) {
      final value = json[key];
      return value is List ? value.whereType<String>().toList() : const [];
    }

    return FavLiveSources(
      artists: list('artists'),
      tags: list('tags'),
      muted: list('muted'),
    );
  }

  final List<String> artists;
  final List<String> tags;
  final List<String> muted;

  bool get isEmpty => artists.isEmpty && tags.isEmpty;

  /// Every source that is currently watched (not muted).
  List<String> get active => [
    ...artists.where((e) => !muted.contains(e)),
    ...tags.where((e) => !muted.contains(e)),
  ];

  /// The search matching any watched source (OR of all sources).
  String get query => active.map((e) => '~$e').join(' ');

  FavLiveSources copyWith({
    List<String>? artists,
    List<String>? tags,
    List<String>? muted,
  }) => FavLiveSources(
    artists: artists ?? this.artists,
    tags: tags ?? this.tags,
    muted: muted ?? this.muted,
  );

  FavLiveSources toggleMuted(String source) => copyWith(
    muted: muted.contains(source)
        ? muted.where((e) => e != source).toList()
        : [...muted, source],
  );

  String encode() =>
      jsonEncode({'artists': artists, 'tags': tags, 'muted': muted});
}

/// Builds the Favourites Live source list from the user's favourited
/// posts: the most frequent artists, plus general tags that show up at
/// least twice. Reads up to three pages of favourites.
Future<FavLiveSources> deriveFavLiveSources(
  Client client,
  String username,
) async {
  final artistCounts = <String, int>{};
  final tagCounts = <String, int>{};
  final query = PostParams(tags: 'fav:$username').toQuery();

  for (int page = 1; page <= 3; page++) {
    final posts = await client.posts.page(page: page, query: query);
    if (posts.isEmpty) break;
    for (final post in posts) {
      for (final artist in post.tags['artist'] ?? const <String>[]) {
        artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
      }
      for (final tag in post.tags['general'] ?? const <String>[]) {
        tagCounts[tag] = (tagCounts[tag] ?? 0) + 1;
      }
    }
  }

  List<String> top(Map<String, int> counts, {required int min, int cap = 25}) {
    final entries = counts.entries.where((e) => e.value >= min).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(cap).map((e) => e.key).toList();
  }

  return FavLiveSources(
    artists: top(artistCounts, min: 1),
    tags: top(tagCounts, min: 2),
  );
}

/// e621's hard search cap: at most 40 terms in one search, and
/// metatags count as terms. Verified live on 2026-12-11 against
/// posts.json: 39 OR terms plus `order:score` (40 terms total)
/// returns 200, while 40 OR terms plus `order:score` (41 total)
/// fails with HTTP 422 "You cannot search for more than 40 tags
/// at a time". A full Favourites Live set is up to 50 sources,
/// so any single search over [FavLiveSources.query] can be over
/// the cap and fail every time — the v5.2 hidden-gem digger did
/// exactly that.
const int e621MaxSearchTerms = 40;

/// Splits [sources] into consecutive groups small enough that a
/// search over one group, plus [reservedTerms] extra terms the
/// caller adds itself (metatags such as `order:score`), stays
/// within e621's 40-term cap. Order is preserved and no source
/// is dropped or repeated, so merging the per-group results
/// reproduces one big OR search.
List<List<String>> chunkFavLiveSources(
  List<String> sources, {
  int reservedTerms = 0,
}) {
  final size = e621MaxSearchTerms - reservedTerms;
  if (size <= 0) {
    throw ArgumentError.value(
      reservedTerms,
      'reservedTerms',
      'leaves no room for any source term',
    );
  }
  return [
    for (int i = 0; i < sources.length; i += size)
      sources.sublist(
        i,
        i + size > sources.length ? sources.length : i + size,
      ),
  ];
}

/// The parenthesised OR query matching any of [terms]:
/// `( ~a ~b ~c )`.
String favLiveOrQuery(List<String> terms) =>
    '( ${terms.map((e) => '~$e').join(' ')} )';
