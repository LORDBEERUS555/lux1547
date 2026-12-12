import 'dart:convert';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';

/// Lux1547 v4: how many posts Today's Shelf holds on [day].
/// Fridays are the user's biggest favouriting day, so the Friday
/// shelf is a double helping.
int shelfSizeFor(DateTime day) => day.weekday == DateTime.friday ? 40 : 20;

/// Lux1547 v4: artists the user used to favourite but has not
/// favourited anything from in a long while. [favouritesByArtist]
/// maps an artist to the creation dates of the user's favourited
/// posts by them. An artist counts as forgotten when their most
/// recent favourited post is older than [away] and they have at
/// least [minFavourites] favourited posts — a one-off favourite
/// from long ago is not an old love.
List<String> forgottenArtists(
  Map<String, List<DateTime>> favouritesByArtist, {
  required DateTime now,
  Duration away = const Duration(days: 180),
  int minFavourites = 2,
  int cap = 10,
}) {
  final cutoff = now.subtract(away);
  final entries = favouritesByArtist.entries.where((entry) {
    if (entry.value.length < minFavourites) return false;
    final newest = entry.value.reduce((a, b) => a.isAfter(b) ? a : b);
    return newest.isBefore(cutoff);
  }).toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
  return entries.take(cap).map((e) => e.key).toList();
}

/// Lux1547 v4: the cached build of Today's Shelf for one day, so
/// the shelf is stable across visits and only rebuilt tomorrow.
class ShelfCache {
  const ShelfCache({
    this.day = '',
    this.postIds = const [],
    this.forgottenIds = const [],
  });

  factory ShelfCache.decode(String source) {
    if (source.isEmpty) return const ShelfCache();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const ShelfCache();
    }
    if (decoded is! Map<String, dynamic>) return const ShelfCache();
    final json = decoded;
    List<int> ids(String key) {
      final value = json[key];
      return value is List ? value.whereType<int>().toList() : const [];
    }

    return ShelfCache(
      day: json['day'] is String ? json['day'] as String : '',
      postIds: ids('postIds'),
      forgottenIds: ids('forgottenIds'),
    );
  }

  final String day;
  final List<int> postIds;
  final List<int> forgottenIds;

  static String dayKey(DateTime moment) =>
      '${moment.year.toString().padLeft(4, '0')}-'
      '${moment.month.toString().padLeft(2, '0')}-'
      '${moment.day.toString().padLeft(2, '0')}';

  bool isFor(DateTime moment) => day == dayKey(moment);

  String encode() => jsonEncode({
    'day': day,
    'postIds': postIds,
    'forgottenIds': forgottenIds,
  });
}

/// The two lists a shelf build produces: today's posts, and the
/// forgotten-favourites artists section.
class ShelfBuild {
  const ShelfBuild({required this.shelf, required this.forgotten});

  final List<Post> shelf;
  final List<Post> forgotten;
}

/// Builds Today's Shelf and stores it in the shelf cache. Shared
/// by the shelf page and by Arstar's background warm-up, which
/// runs inside the hourly follows task so the shelf is already
/// built before the user's early-morning browsing.
///
/// The shelf itself: unseen posts from the subscriptions, plus
/// Favourites Live posts past its watermark, newest first, cut to
/// the day's size. The forgotten section shows the newest posts
/// from artists the user used to favourite but has not in a long
/// while.
Future<ShelfBuild> buildShelf(
  Client client,
  Settings settings,
  DateTime now,
) async {
  final candidates = <int, Post>{};

  // Unseen Subscriptions posts.
  final follows = await client.follows.all();
  for (final follow in follows) {
    if (follow.type == FollowType.bookmark) continue;
    final posts = await client.posts.page(
      query: PostParams(tags: follow.tags).toQuery(),
      limit: 10,
    );
    for (final post in posts) {
      if (post.id > (follow.latest ?? 0)) {
        candidates[post.id] = post;
      }
    }
  }

  // Favourites Live posts past the in-app watermark.
  final username = client.identity.username;
  if (username != null) {
    final sources = FavLiveSources.decode(settings.favLiveSources.value);
    final active = sources.isEmpty
        ? await deriveFavLiveSources(client, username)
        : sources;
    if (!active.isEmpty) {
      // v5.3: chunked like the gem digger — one search over a
      // full source set can exceed e621's 40-term cap and fail.
      for (final chunk in chunkFavLiveSources(active.active)) {
        final posts = await client.posts.page(
          query: PostParams(tags: favLiveOrQuery(chunk)).toQuery(),
          limit: 50,
        );
        for (final post in posts) {
          if (post.id > settings.favLiveWatermark.value) {
            candidates[post.id] = post;
          }
        }
      }
    }
  }

  final sorted = candidates.values.toList()
    ..sort((a, b) => b.id.compareTo(a.id));
  final shelf = sorted.take(shelfSizeFor(now)).toList();

  // Forgotten favourites: artists whose newest favourite is
  // older than about six months — show their newest work.
  final forgotten = <Post>[];
  if (username != null) {
    final byArtist = <String, List<DateTime>>{};
    for (int page = 1; page <= 3; page++) {
      final posts = await client.posts.favorites(page: page, limit: 75);
      for (final post in posts) {
        for (final artist in post.tags['artist'] ?? const <String>[]) {
          byArtist.putIfAbsent(artist, () => []).add(post.createdAt);
        }
      }
      if (posts.isEmpty) break;
    }
    for (final artist in forgottenArtists(byArtist, now: now)) {
      final posts = await client.posts.page(
        query: PostParams(tags: 'artist:$artist order:id_desc').toQuery(),
        limit: 2,
      );
      forgotten.addAll(posts);
    }
  }

  settings.shelfCache.value = ShelfCache(
    day: ShelfCache.dayKey(now),
    postIds: shelf.map((post) => post.id).toList(),
    forgottenIds: forgotten.map((post) => post.id).toList(),
  ).encode();

  return ShelfBuild(shelf: shelf, forgotten: forgotten);
}
