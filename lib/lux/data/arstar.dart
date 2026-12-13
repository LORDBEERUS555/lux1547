import 'dart:convert';
import 'dart:math' as math;

import 'package:e1547/lux/data/arstar_memory.dart';

/// Lux1547 v5: Arstar — the on-device AI helper.
///
/// Design rule (settled with the user): the app is the memory, the
/// model is only the judgment. Everything in this file is exact,
/// deterministic app-side work — taste profiles, shortlists,
/// heuristics, prompt building and answer parsing. The model
/// (Gemma 3n E2B, run by `arstar_service.dart`) only ever sees a
/// shortlist the app built, and its free-text answers are parsed
/// back into ids the app can act on. Nothing here needs the model,
/// so all of it is unit-testable without one.

/// The model Arstar runs: Google's Gemma 3n E2B (instruction tuned,
/// int4). It is NOT bundled into the APK — at ~3.1 GB it would blow
/// past the 2 GB GitHub release asset limit and make every app
/// update a 3 GB download. Instead Arstar downloads it once, on
/// first setup, from Google's own Hugging Face repos, and runs it
/// fully on-device afterwards.
abstract final class ArstarModel {
  static const String displayName = 'Gemma 3n E2B';
  static const String sizeLabel = '3.1 GB';

  /// Mobile build (Android/iOS): MediaPipe `.task`.
  static const String mobileUrl =
      'https://huggingface.co/google/gemma-3n-E2B-it-litert-preview'
      '/resolve/main/gemma-3n-E2B-it-int4.task';
  static const String mobileFilename = 'gemma-3n-E2B-it-int4.task';

  /// Desktop build (Windows/macOS/Linux): LiteRT-LM `.litertlm` —
  /// the same model, in the format the desktop engine loads.
  static const String desktopUrl =
      'https://huggingface.co/google/gemma-3n-E2B-it-litert-lm'
      '/resolve/main/gemma-3n-E2B-it-int4.litertlm';
  static const String desktopFilename = 'gemma-3n-E2B-it-int4.litertlm';

  /// Where the user accepts Google's Gemma licence (one click,
  /// free) before Hugging Face will let their token download.
  static const String licenceUrl =
      'https://huggingface.co/google/gemma-3n-E2B-it-litert-preview';

  /// Where the user creates a free Hugging Face read token.
  static const String tokenUrl = 'https://huggingface.co/settings/tokens';
}

/// One post reduced to the facts Arstar's app-side brain needs.
/// Built from the app's real `Post` objects by the service layer,
/// so this file never depends on the post model.
class TastePost {
  const TastePost({
    required this.id,
    this.artists = const [],
    this.generalTags = const [],
    this.characterTags = const [],
    this.copyrightTags = const [],
    this.rating = 's',
    this.score = 0,
    this.favCount = 0,
    required this.createdAt,
  });

  final int id;
  final List<String> artists;
  final List<String> generalTags;
  final List<String> characterTags;
  final List<String> copyrightTags;

  /// e621 rating letter: `s`, `q` or `e`.
  final String rating;
  final int score;
  final int favCount;
  final DateTime createdAt;

  Iterable<String> get allTags => [
    ...generalTags,
    ...characterTags,
    ...copyrightTags,
  ];
}

/// The user's taste, distilled from their favourites by counting —
/// exact numbers, no model involved.
class TasteProfile {
  const TasteProfile({
    this.favouriteCount = 0,
    this.artistCounts = const {},
    this.tagCounts = const {},
    this.ratingCounts = const {},
  });

  factory TasteProfile.build(List<TastePost> favourites) {
    final artists = <String, int>{};
    final tags = <String, int>{};
    final ratings = <String, int>{};
    for (final post in favourites) {
      for (final artist in post.artists) {
        artists[artist] = (artists[artist] ?? 0) + 1;
      }
      for (final tag in post.allTags) {
        tags[tag] = (tags[tag] ?? 0) + 1;
      }
      ratings[post.rating] = (ratings[post.rating] ?? 0) + 1;
    }
    return TasteProfile(
      favouriteCount: favourites.length,
      artistCounts: artists,
      tagCounts: tags,
      ratingCounts: ratings,
    );
  }

  final int favouriteCount;
  final Map<String, int> artistCounts;
  final Map<String, int> tagCounts;
  final Map<String, int> ratingCounts;

  bool get isEmpty => favouriteCount == 0;

  /// The [cap] most-favourited artists, most first. Ties break
  /// alphabetically so the order is stable.
  List<MapEntry<String, int>> topArtists({int cap = 10}) =>
      _top(artistCounts, cap);

  /// The [cap] most-favourited tags, most first.
  List<MapEntry<String, int>> topTags({int cap = 15}) => _top(tagCounts, cap);

  static List<MapEntry<String, int>> _top(Map<String, int> counts, int cap) {
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return entries.take(cap).toList();
  }

  /// A compact plain-words summary of the taste, for prompts.
  String describe() {
    if (isEmpty) return 'The user has no favourites yet.';
    final artists = topArtists(
      cap: 8,
    ).map((e) => '${e.key} (${e.value})').join(', ');
    final tags = topTags(cap: 12).map((e) => e.key).join(', ');
    final ratings = ratingCounts.entries
        .map((e) => '${e.key}: ${e.value}')
        .join(', ');
    return 'Favourites: $favouriteCount. '
        'Top artists: $artists. '
        'Top tags: $tags. '
        'Ratings: $ratings.';
  }
}

/// Scores a candidate post against the taste profile. Favourite
/// artists dominate, then shared tags, then raw popularity as a
/// whisper of a tiebreak.
int tasteScore(TastePost post, TasteProfile profile) {
  int score = 0;
  for (final artist in post.artists) {
    score += (profile.artistCounts[artist] ?? 0) * 10;
  }
  for (final tag in post.allTags) {
    score += profile.tagCounts[tag] ?? 0;
  }
  return score + math.min(post.favCount, 100) ~/ 25;
}

/// Reduces [candidates] to the [cap] most on-taste posts. This is
/// the shortlist the model is allowed to judge — it never sees the
/// full firehose.
List<TastePost> shortlistByTaste(
  List<TastePost> candidates,
  TasteProfile profile, {
  int cap = 20,
}) {
  final scored =
      candidates
          .map((post) => (post: post, score: tasteScore(post, profile)))
          .toList()
        ..sort((a, b) {
          final byScore = b.score.compareTo(a.score);
          return byScore != 0 ? byScore : b.post.id.compareTo(a.post.id);
        });
  return scored.take(cap).map((e) => e.post).toList();
}

/// One line describing a post for a prompt: id, artists, the tags
/// that matter, and its numbers.
String describePost(TastePost post) {
  final artists = post.artists.isEmpty ? 'unknown' : post.artists.join(', ');
  final tags = post.allTags.take(14).join(' ');
  return 'post ${post.id} by $artists — rating ${post.rating}, '
      'score ${post.score}, ${post.favCount} favourites. Tags: $tags';
}

/// The persona + house rules handed to the model at the start of
/// every Arstar chat. Kept short: a small model spends its context
/// best on the user's data, not on ceremony.
const String arstarPersona =
    'You are Arstar, a small friendly art helper living inside the '
    'Lux1547 app. You help one user browse their art collection. '
    'Answer briefly and warmly, in plain words. When you are given '
    'a numbered list of posts, judge only those posts. Never invent '
    'posts, artists or tags that were not given to you. Never claim '
    'abilities you do not have: you cannot browse the web, search '
    'e621, or fetch anything — if you cannot do something, say so '
    'plainly instead of pretending.';

/// Lux1547 v5.6: Arstar's trial brain — Huihui-Qwen3-VL-4B
/// (abliterated), as GGUF files packed by mradermacher. Unlike
/// Gemma, the repo is ungated: no Hugging Face token and no
/// licence click-through, so the download is a plain fetch of
/// two files, each pinned here by size and SHA-256 (community
/// repos can be re-uploaded; the pins are the trust).
abstract final class ArstarQwenModel {
  static const String displayName = 'Qwen3-VL 4B';
  static const String sizeLabel = '3.0 GB';

  static const String repo =
      'https://huggingface.co/mradermacher/'
      'Huihui-Qwen3-VL-4B-Instruct-abliterated-GGUF/resolve/main';

  static const String modelFile =
      'Huihui-Qwen3-VL-4B-Instruct-abliterated.Q4_K_M.gguf';
  static const String modelUrl = '$repo/$modelFile';
  static const int modelSize = 2497282496;
  static const String modelSha256 =
      '20d58872549c13f5476622d2385027e1b346298558822eca8aa33cb8846d5765';

  static const String mmprojFile =
      'Huihui-Qwen3-VL-4B-Instruct-abliterated.mmproj-Q8_0.gguf';
  static const String mmprojUrl = '$repo/$mmprojFile';
  static const int mmprojSize = 453974624;
  static const String mmprojSha256 =
      'cd4503cef5b48c55da5f04edd06e88f3c10344129f19bd9ebffdab32d0590a02';

  /// Windows only: llama.cpp's official llama-server (Vulkan
  /// build, the same b10182 the phone binding pins), downloaded
  /// once and run as a localhost sidecar. Pinned by SHA-256.
  static const String serverZip = 'llama-b10182-bin-win-vulkan-x64.zip';
  static const String serverUrl =
      'https://github.com/ggml-org/llama.cpp/releases/download/'
      'b10182/$serverZip';
  static const int serverSize = 33636965;
  static const String serverSha256 =
      '79bbba88a4b44c2ba48df98117d5ed8fa525ea8405440fd2e801c702cbefe773';
  static const String serverExe = 'llama-server.exe';
}

/// Lux1547 v5.6: one Arstar speed measurement — the trial's
/// yardstick. Recorded by the service after every reply and
/// shown on the Arstar page so the numbers can be read back.
class ArstarSpeed {
  const ArstarSpeed({
    required this.engine,
    required this.tokensPerSecond,
    required this.timeToFirstTokenMs,
    required this.tokens,
    required this.at,
  });

  static ArstarSpeed? decode(String source) {
    if (source.isEmpty) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final tps = decoded['tps'];
    final ttft = decoded['ttftMs'];
    final tokens = decoded['tokens'];
    final engine = decoded['engine'];
    final at = decoded['at'];
    if (tps is! num || ttft is! int || tokens is! int) return null;
    return ArstarSpeed(
      engine: engine is String ? engine : 'gemma',
      tokensPerSecond: tps.toDouble(),
      timeToFirstTokenMs: ttft,
      tokens: tokens,
      at: at is String
          ? (DateTime.tryParse(at) ?? DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  final String engine;
  final double tokensPerSecond;
  final int timeToFirstTokenMs;
  final int tokens;
  final DateTime at;

  String encode() => jsonEncode({
    'engine': engine,
    'tps': tokensPerSecond,
    'ttftMs': timeToFirstTokenMs,
    'tokens': tokens,
    'at': at.toIso8601String(),
  });

  /// The trial's hard floor: ~5 tok/s and ≤10 s to first token.
  bool get passesFloor => tokensPerSecond >= 5 && timeToFirstTokenMs <= 10000;

  String describe() {
    final name = engine == 'qwen' ? ArstarQwenModel.displayName : 'Gemma 3n';
    final seconds = (timeToFirstTokenMs / 1000).toStringAsFixed(1);
    return 'Last reply · $name · ${tokensPerSecond.toStringAsFixed(1)} '
        'tok/s · first words in ${seconds}s';
  }
}

/// Lux1547 v5.6: how wide an Arstar chat bubble may grow. Phone
/// keeps the long-standing 85%-of-screen rule exactly; wide
/// screens cap out so bubbles hug their words instead of
/// sprawling across a desktop window.
double arstarBubbleMaxWidth(double screenWidth) {
  final rule = screenWidth * 0.85;
  return rule <= 700 ? rule : 700;
}

/// Asks the model to rank a shortlist of unseen subscription posts
/// by the user's taste, best first, one short reason each.
String rankingPrompt(TasteProfile profile, List<TastePost> shortlist) {
  final buffer = StringBuffer()
    ..writeln('Here is my taste: ${profile.describe()}')
    ..writeln()
    ..writeln(
      'These are new posts from artists and tags I follow. Rank '
      'them from most to least likely that I will love them. Answer '
      'with one line per post, exactly like this: <post id> — '
      '<short reason>. Best first. Rank all of them.',
    )
    ..writeln();
  for (final post in shortlist) {
    buffer.writeln(describePost(post));
  }
  return buffer.toString();
}

/// Pulls the ranked post ids back out of the model's answer: every
/// integer that names a candidate, in the order the model first
/// mentions it. Candidates the model forgot keep their shortlist
/// order at the end, so the result is always a full ordering.
List<int> parseRanking(String response, List<int> candidateIds) {
  final candidates = candidateIds.toSet();
  final seen = <int>{};
  final ranked = <int>[];
  for (final match in RegExp(r'\d+').allMatches(response)) {
    final id = int.tryParse(match.group(0)!);
    if (id != null && candidates.contains(id) && seen.add(id)) {
      ranked.add(id);
    }
  }
  for (final id in candidateIds) {
    if (seen.add(id)) ranked.add(id);
  }
  return ranked;
}

/// A favourite artist who has stopped posting.
class QuietArtist {
  const QuietArtist({
    required this.artist,
    required this.favourites,
    required this.lastPostAt,
  });

  final String artist;

  /// How many of the user's favourites are by this artist.
  final int favourites;

  /// The artist's newest post on the site.
  final DateTime lastPostAt;

  int daysQuiet(DateTime now) => now.difference(lastPostAt).inDays;
}

/// Finds favourite artists who have gone quiet: the user has
/// favourited at least [minFavourites] of their posts, but their
/// newest post anywhere is older than [quietDays]. Artists the
/// lookup could not find (no entry in [newestPostByArtist]) are
/// skipped — an unknown is not a quiet artist.
List<QuietArtist> quietArtists({
  required Map<String, DateTime> newestPostByArtist,
  required Map<String, int> favouritesByArtist,
  required DateTime now,
  int quietDays = 60,
  int minFavourites = 2,
  int cap = 8,
}) {
  final cutoff = now.subtract(Duration(days: quietDays));
  final quiet = <QuietArtist>[];
  for (final entry in favouritesByArtist.entries) {
    if (entry.value < minFavourites) continue;
    final newest = newestPostByArtist[entry.key];
    if (newest == null || !newest.isBefore(cutoff)) continue;
    quiet.add(
      QuietArtist(
        artist: entry.key,
        favourites: entry.value,
        lastPostAt: newest,
      ),
    );
  }
  quiet.sort((a, b) {
    final byFavourites = b.favourites.compareTo(a.favourites);
    return byFavourites != 0
        ? byFavourites
        : a.lastPostAt.compareTo(b.lastPostAt);
  });
  return quiet.take(cap).toList();
}

String quietArtistsPrompt(List<QuietArtist> quiet, DateTime now) {
  final buffer = StringBuffer()
    ..writeln(
      'These artists I used to favourite have stopped posting. '
      'Tell me about it warmly and briefly, most-missed first, and '
      'suggest I check in on them. One or two lines each.',
    )
    ..writeln();
  for (final artist in quiet) {
    buffer.writeln(
      '${artist.artist} — ${artist.favourites} of my favourites, '
      'last posted ${artist.daysQuiet(now)} days ago.',
    );
  }
  return buffer.toString();
}

/// Tags the user keeps looking at but never favourites — the raw
/// material for blacklist suggestions. A tag counts as a skip when
/// it appears on at least [minViews] viewed posts and on none of
/// the user's favourited posts. Already-denied tags are excluded.
List<String> blacklistCandidates({
  required Map<String, int> viewedTagCounts,
  required Set<String> favouritedTags,
  required Set<String> deniedTags,
  int minViews = 8,
  int cap = 10,
}) {
  final entries =
      viewedTagCounts.entries
          .where(
            (e) =>
                e.value >= minViews &&
                !favouritedTags.contains(e.key) &&
                !deniedTags.contains(e.key),
          )
          .toList()
        ..sort((a, b) {
          final byCount = b.value.compareTo(a.value);
          return byCount != 0 ? byCount : a.key.compareTo(b.key);
        });
  return entries.take(cap).map((e) => e.key).toList();
}

String blacklistPrompt(List<String> candidates) =>
    'These tags keep showing up in posts I look at, but I never '
    'favourite anything with them: ${candidates.join(', ')}. For '
    'each one, give me one short line on why it might be worth '
    'blacklisting. If one of them sounds like something I might '
    'actually enjoy sometimes, say so.';

/// A proposed tag bundle: one favourite artist plus the tags that
/// most often ride along on their favourited posts.
class BundleSeed {
  const BundleSeed({required this.artist, required this.tags});

  final String artist;
  final List<String> tags;

  /// The e621 search this bundle runs.
  String get query => tags.join(' ');
}

/// Builds bundle seeds from co-occurrence in the favourites: for
/// each of the top [cap] artists, their name plus the general tags
/// that appear most on that artist's favourited posts.
List<BundleSeed> bundleSeeds(List<TastePost> favourites, {int cap = 3}) {
  final profile = TasteProfile.build(favourites);
  final seeds = <BundleSeed>[];
  for (final artist in profile.topArtists(cap: cap)) {
    final coTags = <String, int>{};
    for (final post in favourites) {
      if (!post.artists.contains(artist.key)) continue;
      for (final tag in post.generalTags) {
        coTags[tag] = (coTags[tag] ?? 0) + 1;
      }
    }
    final top = TasteProfile._top(coTags, 3).map((e) => e.key).toList();
    seeds.add(
      BundleSeed(artist: artist.key, tags: ['artist:${artist.key}', ...top]),
    );
  }
  return seeds;
}

String bundlePrompt(List<BundleSeed> seeds) {
  final buffer = StringBuffer()
    ..writeln(
      'I want to save these tag bundles. For each one, give it a '
      'short, fun name (two or three words). Answer with one line '
      'per bundle, exactly like this: <artist> — <name>.',
    )
    ..writeln();
  for (final seed in seeds) {
    buffer.writeln('${seed.artist}: ${seed.query}');
  }
  return buffer.toString();
}

/// Pairs the model's bundle names back up with the seeds. Falls
/// back to the artist's name when the model skipped a bundle.
Map<String, String> parseBundleNames(String response, List<BundleSeed> seeds) {
  final names = <String, String>{};
  for (final seed in seeds) {
    names[seed.artist] = seed.artist;
  }
  for (final line in const LineSplitter().convert(response)) {
    final parts = line.split('—');
    if (parts.length < 2) continue;
    final artist = parts.first.trim().toLowerCase();
    final name = parts.sublist(1).join('—').trim();
    if (name.isEmpty) continue;
    for (final seed in seeds) {
      if (seed.artist.toLowerCase() == artist) {
        names[seed.artist] = name;
      }
    }
  }
  return names;
}

/// One planned file move for the download sort.
class DownloadSortMove {
  const DownloadSortMove({
    required this.fileName,
    required this.artist,
    required this.postId,
  });

  final String fileName;

  /// The (sanitised) artist folder the file moves into.
  final String artist;
  final int postId;
}

/// Makes a tag safe to use as a folder name: e621 tags are already
/// lowercase words with underscores; anything else (parenthesised
/// disambiguations, stray characters) is normalised.
String artistFolderName(String artist) {
  final cleaned = artist
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_.-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'unknown_artist' : cleaned;
}

/// Plans sorting downloaded files into per-artist folders. [files]
/// are the file names in the download folder with the post id the
/// app encoded in each name (null when there is none); [artistsByPost]
/// maps post ids to their artist tags. Files with no known post or
/// no known artist are left alone — the sort never guesses.
List<DownloadSortMove> planDownloadSort({
  required List<({String name, int? postId})> files,
  required Map<int, List<String>> artistsByPost,
}) {
  final moves = <DownloadSortMove>[];
  for (final file in files) {
    final postId = file.postId;
    if (postId == null) continue;
    final artists = artistsByPost[postId];
    if (artists == null || artists.isEmpty) continue;
    moves.add(
      DownloadSortMove(
        fileName: file.name,
        artist: artistFolderName(artists.first),
        postId: postId,
      ),
    );
  }
  moves.sort((a, b) => a.fileName.compareTo(b.fileName));
  return moves;
}

/// Lux1547 v5.1: one ranked post with the model's reason for it.
///
/// The display rule (the fake-id fix): a ranked line is rendered
/// from app data — this post's real id and artists — with the
/// model's words attached only as a cleaned reason. The model's
/// raw text, ids and all, is never what the user reads or taps.
class RankedPost {
  const RankedPost({required this.post, required this.reason});

  final TastePost post;

  /// The model's reason, with any post-id-shaped tokens stripped
  /// (see `sanitiseReason` in arstar_memory.dart).
  final String reason;

  /// The display line, built entirely from app-side facts plus
  /// the cleaned reason.
  String get line {
    final artists = post.artists.isEmpty
        ? 'unknown artist'
        : post.artists.join(', ');
    final base = '#${post.id} by $artists';
    return reason.isEmpty ? base : '$base — $reason';
  }
}

/// Parses the model's ranking answer into [RankedPost]s. A line
/// counts for a post when its first integer names a shortlist
/// candidate; the rest of the line becomes the reason. Posts the
/// model never mentioned keep their shortlist order at the end
/// with no reason, so every candidate is accounted for — and no
/// id outside the shortlist can ever appear, because lines are
/// only ever built from the shortlist itself.
List<RankedPost> parseRankedPosts(String response, List<TastePost> shortlist) {
  final byId = {for (final post in shortlist) post.id: post};
  final ranked = <RankedPost>[];
  final seen = <int>{};
  for (final line in const LineSplitter().convert(response)) {
    for (final match in RegExp(r'\d+').allMatches(line)) {
      final id = int.tryParse(match.group(0)!);
      if (id == null || !byId.containsKey(id) || !seen.add(id)) continue;
      final reason = sanitiseReason(
        line.substring(match.end).replaceFirst(RegExp(r'^\s*[—–:.-]*\s*'), ''),
      );
      ranked.add(RankedPost(post: byId[id]!, reason: reason));
      break;
    }
  }
  for (final post in shortlist) {
    if (seen.add(post.id)) {
      ranked.add(RankedPost(post: post, reason: ''));
    }
  }
  return ranked;
}

/// The prompt for looking at a picture: describe it and suggest
/// the tags an art site would file it under.
const String describePicturePrompt =
    'Look at this picture. Describe what is in it in two or three '
    'sentences, then list the tags an art site would use for it '
    '(characters, species, colours, pose, setting, mood), as one '
    'comma-separated line starting with "Tags:".';
