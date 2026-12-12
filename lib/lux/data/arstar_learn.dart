import 'dart:convert';

import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/lux/data/arstar_memory.dart';

/// Lux1547 v5.1: Arstar learns by itself.
///
/// Not by retraining — the model's weights never change. The
/// learning lives here, in the app's memory layer: this file
/// watches the user's own behaviour in the app (what he
/// favourites, which artists go quiet, which tags fade from his
/// recent picks) and distils it into memory lines in the same
/// store Arstar reads on every turn. All exact counting, all
/// on-device, all unit-tested.
///
/// Every learned line carries a stable [LearnedCandidate.key].
/// The learning pass reconciles: a learned fact that stops being
/// true is updated or removed, a fact the user deleted stays
/// deleted (the suppression store), and a learned line the user
/// edited himself is pinned and never reconciled away.

/// One fact the learning pass currently believes.
class LearnedCandidate {
  const LearnedCandidate({required this.key, required this.text});

  final String key;
  final String text;
}

/// The key of the always-regenerated taste summary line.
const String tasteSummaryKey = 'taste_summary';

String _ratingLabel(String rating) => switch (rating) {
  's' => 'safe',
  'q' => 'questionable',
  'e' => 'explicit',
  _ => rating,
};

List<MapEntry<String, int>> _topCounts(Map<String, int> counts, int cap) {
  final entries = counts.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return entries.take(cap).toList();
}

/// The taste summary line: top artists, tags and characters by
/// favourites, plus the rating mix. Null when there are no
/// favourites to summarise.
String? tasteSummaryText(List<TastePost> favourites) {
  if (favourites.isEmpty) return null;
  final profile = TasteProfile.build(favourites);
  final characters = <String, int>{};
  for (final post in favourites) {
    for (final tag in post.characterTags) {
      characters[tag] = (characters[tag] ?? 0) + 1;
    }
  }
  final artists = profile
      .topArtists(cap: 3)
      .map((e) => '${e.key} (${e.value})')
      .join(', ');
  final generalTags = <String, int>{};
  for (final post in favourites) {
    for (final tag in post.generalTags) {
      generalTags[tag] = (generalTags[tag] ?? 0) + 1;
    }
  }
  final tags = _topCounts(generalTags, 5).map((e) => e.key).join(', ');
  final chars = _topCounts(characters, 3).map((e) => e.key).join(', ');
  var dominant = '';
  if (profile.ratingCounts.isNotEmpty) {
    final top = _topCounts(profile.ratingCounts, 1).single;
    final share = (top.value * 100 / profile.favouriteCount).round();
    dominant = ' Mostly ${_ratingLabel(top.key)} posts ($share%).';
  }
  final buffer = StringBuffer(
    'Taste from ${profile.favouriteCount} favourites: '
    'top artists $artists; top tags $tags',
  );
  if (chars.isNotEmpty) buffer.write('; top characters $chars');
  buffer.write('.$dominant');
  return buffer.toString();
}

/// Distils the current behavioural candidates from the user's
/// favourites. [favourites] is the full fetched list in the
/// API's order — most recently favourited first — so the first
/// [recentCount] entries count as "recent" and the rest as
/// "older". [quiet] comes from the same quiet-artist detection
/// Arstar's duty uses.
List<LearnedCandidate> learnCandidates({
  required List<TastePost> favourites,
  required List<QuietArtist> quiet,
  required DateTime now,
  int recentCount = 75,
}) {
  final candidates = <LearnedCandidate>[];
  final summary = tasteSummaryText(favourites);
  if (summary != null) {
    candidates.add(LearnedCandidate(key: tasteSummaryKey, text: summary));
  }
  if (favourites.isEmpty) return candidates;

  final recent = favourites.take(recentCount).toList();
  final older = favourites.skip(recentCount).toList();

  Map<String, int> artistCounts(List<TastePost> posts) {
    final counts = <String, int>{};
    for (final post in posts) {
      for (final artist in post.artists) {
        counts[artist] = (counts[artist] ?? 0) + 1;
      }
    }
    return counts;
  }

  Map<String, int> tagCounts(List<TastePost> posts) {
    final counts = <String, int>{};
    for (final post in posts) {
      for (final tag in post.generalTags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    return counts;
  }

  // New favourite artists: several favourites recently, none in
  // the older history.
  final recentArtists = artistCounts(recent);
  final olderArtists = artistCounts(older);
  final newArtists =
      recentArtists.entries
          .where((e) => e.value >= 3 && (olderArtists[e.key] ?? 0) == 0)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  for (final entry in newArtists.take(2)) {
    candidates.add(
      LearnedCandidate(
        key: 'new_artist:${entry.key}',
        text:
            'New favourite artist lately: ${entry.key} '
            '(${entry.value} favourites in the recent batch).',
      ),
    );
  }

  // Fading tags: favourited often in the older history, not at
  // all recently.
  final recentTags = tagCounts(recent);
  final olderTags = tagCounts(older);
  final fading =
      olderTags.entries
          .where((e) => e.value >= 4 && (recentTags[e.key] ?? 0) == 0)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  for (final entry in fading.take(2)) {
    candidates.add(
      LearnedCandidate(
        key: 'fading_tag:${entry.key}',
        text:
            'The tag ${entry.key} used to be a favourite '
            '(${entry.value} favourites) but nothing tagged with '
            'it has been favourited lately.',
      ),
    );
  }

  // Quiet favourite artists.
  for (final artist in quiet.take(2)) {
    candidates.add(
      LearnedCandidate(
        key: 'quiet_artist:${artist.artist}',
        text:
            '${artist.artist} has gone quiet — no new posts in '
            '${artist.daysQuiet(now)} days. The user has '
            '${artist.favourites} favourites by them.',
      ),
    );
  }

  return candidates;
}

/// Reconciles the memory store with the learning pass's current
/// candidates:
///
/// - a learned line whose key is still a candidate keeps its
///   place; its text is refreshed when the fact changed;
/// - a learned line whose key is no longer a candidate is
///   removed — the fact stopped being true;
/// - a candidate with no line yet is added, unless its key is
///   in [suppressedKeys] (the user deleted it once — it stays
///   deleted) or the store is full;
/// - learned lines the user edited ([ArstarMemoryLine.edited])
///   are pinned and left exactly as he wrote them;
/// - the user's own lines and Arstar's suggestions are never
///   touched.
ArstarMemories applyLearned({
  required ArstarMemories current,
  required List<LearnedCandidate> candidates,
  required Set<String> suppressedKeys,
  required DateTime now,
}) {
  final byKey = {for (final c in candidates) c.key: c};
  final kept = <ArstarMemoryLine>[];
  final covered = <String>{};
  for (final line in current.lines) {
    if (!line.isLearned) {
      kept.add(line);
      continue;
    }
    final key = line.key;
    if (key == null) {
      kept.add(line);
      continue;
    }
    covered.add(key);
    if (line.edited) {
      kept.add(line);
      continue;
    }
    final candidate = byKey[key];
    if (candidate == null) continue; // fact stopped being true
    kept.add(
      candidate.text == line.text
          ? line
          : ArstarMemoryLine(
              id: line.id,
              text: candidate.text,
              at: now,
              source: ArstarMemorySource.learned,
              key: key,
            ),
    );
  }
  var result = ArstarMemories(lines: kept);
  for (final candidate in candidates) {
    if (covered.contains(candidate.key)) continue;
    if (suppressedKeys.contains(candidate.key)) continue;
    final (next, added) = result.add(
      candidate.text,
      now,
      source: ArstarMemorySource.learned,
      key: candidate.key,
    );
    if (added != null) result = next;
  }
  return result;
}

/// The suppression store: keys of learned lines the user
/// deleted. A suppressed key is never re-learned. (Adding the
/// same fact back by hand still works — that creates a user
/// line, which the learning pass never touches.)
Set<String> decodeSuppressedKeys(String source) {
  if (source.isEmpty) return {};
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return {};
  }
  if (decoded is! List) return {};
  return decoded.whereType<String>().toSet();
}

String encodeSuppressedKeys(Set<String> keys) =>
    jsonEncode(keys.toList()..sort());
