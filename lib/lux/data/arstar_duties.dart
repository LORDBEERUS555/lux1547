import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/lux/data/arstar_learn.dart';
import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:e1547/lux/data/doctor.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';

/// Lux1547 v5: Arstar's hands. The duties gather exact data from
/// the app (favourites, follows, history, download records) and
/// turn it into the shortlists and facts that `arstar.dart`'s pure
/// logic — and then the model — work on. The model never touches
/// the database; everything it judges was fetched and counted here.

TastePost tastePostFromPost(Post post) => TastePost(
  id: post.id,
  artists: post.tags['artist'] ?? const [],
  generalTags: post.tags['general'] ?? const [],
  characterTags: post.tags['character'] ?? const [],
  copyrightTags: post.tags['copyright'] ?? const [],
  rating: post.rating.name,
  score: post.score,
  favCount: post.favCount,
  createdAt: post.createdAt,
);

/// Up to [pages] pages of the user's favourites, as facts.
Future<List<TastePost>> fetchFavouriteFacts(
  Client client, {
  int pages = 3,
}) async {
  final facts = <TastePost>[];
  for (int page = 1; page <= pages; page++) {
    final posts = await client.posts.favorites(page: page, limit: 75);
    facts.addAll(posts.map(tastePostFromPost));
    if (posts.isEmpty) break;
  }
  return facts;
}

Future<TasteProfile> fetchTasteProfile(Client client) async =>
    TasteProfile.build(await fetchFavouriteFacts(client));

/// Unseen posts from the user's subscriptions (follows), using the
/// same watermark rule as Today's Shelf: a post counts when it is
/// newer than the newest post the follow had last sync.
Future<List<TastePost>> fetchSubscriptionCandidates(Client client) async {
  final candidates = <int, TastePost>{};
  final follows = await client.follows.all();
  for (final follow in follows) {
    if (follow.type == FollowType.bookmark) continue;
    final posts = await client.posts.page(
      query: PostParams(tags: follow.tags).toQuery(),
      limit: 10,
    );
    for (final post in posts) {
      if (post.id > (follow.latest ?? 0)) {
        candidates[post.id] = tastePostFromPost(post);
      }
    }
  }
  return candidates.values.toList();
}

/// Favourite artists who have gone quiet, per [quietArtists].
/// The newest-post lookup is one small search per top artist.
Future<List<QuietArtist>> fetchQuietArtists(
  Client client,
  TasteProfile profile, {
  DateTime? now,
}) async {
  final moment = now ?? DateTime.now();
  final favouritesByArtist = <String, int>{
    for (final entry in profile.topArtists(cap: 25)) entry.key: entry.value,
  };
  final newest = <String, DateTime>{};
  for (final artist in favouritesByArtist.keys) {
    final posts = await client.posts.page(
      query: PostParams(tags: 'artist:$artist order:id_desc').toQuery(),
      limit: 1,
    );
    if (posts.isNotEmpty) newest[artist] = posts.first.createdAt;
  }
  return quietArtists(
    newestPostByArtist: newest,
    favouritesByArtist: favouritesByArtist,
    now: moment,
  );
}

/// Blacklist candidates from browsing history: tags on recently
/// viewed posts that never appear on a favourited post.
Future<List<String>> fetchBlacklistCandidates(
  Client client,
  TasteProfile profile,
) async {
  final history = await client.histories.page(limit: 120);
  final viewedIds = <int>{};
  for (final entry in history) {
    final match = RegExp(r'/posts/(\d+)').firstMatch(entry.link);
    if (match != null) viewedIds.add(int.parse(match.group(1)!));
  }
  if (viewedIds.isEmpty) return const [];
  final viewedCounts = <String, int>{};
  final posts = await client.posts.byIds(ids: viewedIds.toList());
  for (final post in posts) {
    for (final tag in {
      ...post.tags['general'] ?? [],
      ...post.tags['character'] ?? [],
    }) {
      viewedCounts[tag] = (viewedCounts[tag] ?? 0) + 1;
    }
  }
  return blacklistCandidates(
    viewedTagCounts: viewedCounts,
    favouritedTags: profile.tagCounts.keys.toSet(),
    deniedTags: client.traits.value.denylist.toSet(),
  );
}

/// The result of running the download sort.
class DownloadSortResult {
  const DownloadSortResult({required this.moved, required this.skipped});

  /// Files moved into artist folders.
  final int moved;

  /// Files left where they were (unknown post, unknown artist, or
  /// a file with that name already in the artist folder).
  final int skipped;
}

/// Sorts the download folder into per-artist subfolders. The plan
/// comes from [planDownloadSort] (exact, app-side); this performs
/// it. Files are moved, never deleted, and a name clash leaves the
/// file in place rather than overwriting anything.
Future<DownloadSortResult> sortDownloadsByArtist(
  Client client,
  Settings settings,
) async {
  final directory = settings.downloadPath.value ?? '';
  if (directory.isEmpty) {
    return const DownloadSortResult(moved: 0, skipped: 0);
  }
  final dir = Directory(directory);
  if (!dir.existsSync()) {
    return const DownloadSortResult(moved: 0, skipped: 0);
  }
  final files = <({String name, int? postId})>[];
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is File) {
      final name = entity.uri.pathSegments.last;
      files.add((name: name, postId: DoctorFile(name: name, size: 0).postId));
    }
  }
  final ids = files.map((f) => f.postId).nonNulls.toSet().toList();
  if (ids.isEmpty) return const DownloadSortResult(moved: 0, skipped: 0);
  final posts = await client.posts.byIds(ids: ids);
  final artistsByPost = <int, List<String>>{
    for (final post in posts) post.id: post.tags['artist'] ?? const [],
  };
  final moves = planDownloadSort(files: files, artistsByPost: artistsByPost);
  int moved = 0;
  int skipped = files.length - moves.length;
  for (final move in moves) {
    final source = File('${dir.path}/${move.fileName}');
    final folder = Directory('${dir.path}/${move.artist}');
    final target = File('${folder.path}/${move.fileName}');
    try {
      if (target.existsSync()) {
        skipped++;
        continue;
      }
      await folder.create(recursive: true);
      await source.rename(target.path);
      moved++;
    } on Object {
      skipped++;
    }
  }
  return DownloadSortResult(moved: moved, skipped: skipped);
}

/// Lux1547 v5.1: one behavioural learning pass. Distils the
/// user's favourites and quiet artists into auto-learned memory
/// lines (see arstar_learn.dart) and reconciles the memory
/// store. Runs on-device from data the app already fetches —
/// called when the Arstar page opens and from the hourly
/// background task, never per-scroll. Returns true when the
/// stored memories changed.
Future<bool> runArstarLearning(Client client, Settings settings) async {
  final favourites = await fetchFavouriteFacts(client);
  final profile = TasteProfile.build(favourites);
  final quiet = profile.isEmpty
      ? const <QuietArtist>[]
      : await fetchQuietArtists(client, profile);
  final candidates = learnCandidates(
    favourites: favourites,
    quiet: quiet,
    now: DateTime.now(),
  );
  final current = ArstarMemories.decode(settings.arstarMemories.value);
  final next = applyLearned(
    current: current,
    candidates: candidates,
    suppressedKeys: decodeSuppressedKeys(
      settings.arstarSuppressedLearned.value,
    ),
    now: DateTime.now(),
  );
  final encoded = next.encode();
  if (encoded == settings.arstarMemories.value) return false;
  settings.arstarMemories.value = encoded;
  return true;
}
