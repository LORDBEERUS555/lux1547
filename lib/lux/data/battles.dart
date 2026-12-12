import 'dart:convert';
import 'dart:math';

/// Lux1547 v5: whether a post can actually be battled. Battles
/// are a still-image game: a video or Flash post's "sample" is a
/// video file the image loader cannot decode, so those posts used
/// to sit on a loading wall (or a blown-up thumbnail) forever.
/// They are kept out of the duel pool entirely. GIFs count as
/// images — they are stills that happen to move.
bool isBattleEligible({
  required String ext,
  required String? sample,
  required String? preview,
  required String? file,
}) {
  if (sample == null && preview == null && file == null) return false;
  return const {'jpg', 'jpeg', 'png', 'gif'}.contains(ext.toLowerCase());
}

/// Lux1547 v4: one post's record in This-or-That battles.
class BattleRecord {
  const BattleRecord({this.wins = 0, this.losses = 0});

  factory BattleRecord.fromJson(Map<String, dynamic> json) => BattleRecord(
    wins: json['wins'] is int ? json['wins'] as int : 0,
    losses: json['losses'] is int ? json['losses'] as int : 0,
  );

  final int wins;
  final int losses;

  int get games => wins + losses;

  /// Win rate, or null when the post has never battled.
  double? get winRate => games == 0 ? null : wins / games;

  BattleRecord record({required bool won}) =>
      BattleRecord(wins: wins + (won ? 1 : 0), losses: losses + (won ? 0 : 1));

  Map<String, dynamic> toJson() => {'wins': wins, 'losses': losses};
}

/// Lux1547 v4: every battled post's record, keyed by post id.
class BattleBook {
  const BattleBook({this.records = const {}});

  factory BattleBook.decode(String source) {
    if (source.isEmpty) return const BattleBook();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const BattleBook();
    }
    if (decoded is! Map<String, dynamic>) return const BattleBook();
    return BattleBook(
      records: {
        for (final MapEntry(:key, :value) in decoded.entries)
          if (int.tryParse(key) != null && value is Map<String, dynamic>)
            int.parse(key): BattleRecord.fromJson(value),
      },
    );
  }

  final Map<int, BattleRecord> records;

  bool get isEmpty => records.isEmpty;

  BattleRecord operator [](int postId) =>
      records[postId] ?? const BattleRecord();

  /// Records a duel: [winner] beat [loser].
  BattleBook recordDuel({required int winner, required int loser}) {
    if (winner == loser) return this;
    return BattleBook(
      records: {
        ...records,
        winner: this[winner].record(won: true),
        loser: this[loser].record(won: false),
      },
    );
  }

  /// The all-time top posts: most wins first, win rate breaks ties,
  /// then fewest losses.
  List<MapEntry<int, BattleRecord>> top([int count = 10]) {
    final entries = records.entries.where((e) => e.value.games > 0).toList()
      ..sort((a, b) {
        final byWins = b.value.wins.compareTo(a.value.wins);
        if (byWins != 0) return byWins;
        final byRate = (b.value.winRate ?? 0).compareTo(a.value.winRate ?? 0);
        if (byRate != 0) return byRate;
        return a.value.losses.compareTo(b.value.losses);
      });
    return entries.take(count).toList();
  }

  String encode() => jsonEncode({
    for (final MapEntry(:key, :value) in records.entries)
      '$key': value.toJson(),
  });
}

/// Reads one identity's encoded [BattleBook] out of the shared
/// per-identity store (a JSON object keyed by identity id).
String battlesForIdentity(String store, int identityId) {
  final decoded = _decodeStore(store);
  final value = decoded['$identityId'];
  return value is String ? value : '';
}

/// Writes one identity's [BattleBook] into the store.
String storeBattlesForIdentity(String store, int identityId, BattleBook book) {
  final decoded = _decodeStore(store);
  if (book.isEmpty) {
    decoded.remove('$identityId');
  } else {
    decoded['$identityId'] = book.encode();
  }
  return jsonEncode(decoded);
}

/// Reads one identity's encoded [Tournament], if any.
String? tournamentsForIdentity(String store, int identityId) {
  final decoded = _decodeStore(store);
  final value = decoded['$identityId'];
  return value is String ? value : null;
}

/// Writes (or clears, with null) one identity's [Tournament].
String storeTournamentsForIdentity(
  String store,
  int identityId,
  String? encoded,
) {
  final decoded = _decodeStore(store);
  if (encoded == null) {
    decoded.remove('$identityId');
  } else {
    decoded['$identityId'] = encoded;
  }
  return jsonEncode(decoded);
}

Map<String, dynamic> _decodeStore(String store) {
  if (store.isEmpty) return {};
  try {
    final decoded = jsonDecode(store);
    return decoded is Map<String, dynamic> ? decoded : {};
  } on FormatException {
    return {};
  }
}

/// Lux1547 v4: a single-elimination tournament over favourite posts.
/// [rounds] holds the post ids of each round in match order; the
/// winners of a round form the next round. [cursor] is the index of
/// the next unplayed match within the current round.
class Tournament {
  const Tournament({
    required this.rounds,
    required this.winners,
    this.cursor = 0,
    this.champion,
  });

  /// Builds a bracket from [postIds]. The bracket size is the
  /// largest power of two not exceeding the number of posts, at
  /// least two; surplus posts are left out.
  factory Tournament.start(List<int> postIds, {Random? random}) {
    final shuffled = [...postIds]..shuffle(random);
    int size = 2;
    while (size * 2 <= shuffled.length) {
      size *= 2;
    }
    final field = shuffled.take(size).toList();
    return Tournament(rounds: [field], winners: const []);
  }

  factory Tournament.decode(String source) {
    if (source.isEmpty) return const Tournament(rounds: [], winners: []);
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const Tournament(rounds: [], winners: []);
    }
    if (decoded is! Map<String, dynamic>) {
      return const Tournament(rounds: [], winners: []);
    }
    List<List<int>> readRounds(Object? value) => switch (value) {
      List rounds => [
        for (final round in rounds)
          if (round is List)
            [
              for (final id in round)
                if (id is int) id,
            ],
      ],
      _ => const [],
    };
    return Tournament(
      rounds: readRounds(decoded['rounds']),
      winners: [
        for (final id in (decoded['winners'] as List? ?? const []))
          if (id is int) id,
      ],
      cursor: decoded['cursor'] is int ? decoded['cursor'] as int : 0,
      champion: decoded['champion'] is int ? decoded['champion'] as int : null,
    );
  }

  /// All rounds so far; the last one is the round being played.
  final List<List<int>> rounds;

  /// Winners of the matches already played in the current round.
  final List<int> winners;

  /// Index of the next match in the current round (matches are
  /// consecutive pairs).
  final int cursor;

  /// The winning post id once the final has been played.
  final int? champion;

  bool get isEmpty => rounds.isEmpty;
  bool get isComplete => champion != null;

  List<int> get currentRound => rounds.isEmpty ? const [] : rounds.last;

  /// The pair currently facing off, or null when the tournament is
  /// complete or not started.
  ({int a, int b})? get currentMatch {
    if (isComplete || isEmpty) return null;
    final int at = cursor * 2;
    if (at + 1 >= currentRound.length) return null;
    return (a: currentRound[at], b: currentRound[at + 1]);
  }

  int get roundNumber => rounds.length;

  int get matchesInRound => currentRound.length ~/ 2;

  /// Records [winner] as the winner of the current match and
  /// advances the bracket, opening the next round when a round
  /// finishes and crowning the champion after the final.
  Tournament advance(int winner) {
    final match = currentMatch;
    if (match == null) return this;
    if (winner != match.a && winner != match.b) return this;
    final nextWinners = [...winners, winner];
    final bool roundDone = nextWinners.length >= matchesInRound;
    if (!roundDone) {
      return Tournament(
        rounds: rounds,
        winners: nextWinners,
        cursor: cursor + 1,
        champion: champion,
      );
    }
    if (nextWinners.length == 1) {
      return Tournament(
        rounds: rounds,
        winners: nextWinners,
        cursor: cursor + 1,
        champion: nextWinners.single,
      );
    }
    return Tournament(rounds: [...rounds, nextWinners], winners: const []);
  }

  String encode() => jsonEncode({
    'rounds': rounds,
    'winners': winners,
    'cursor': cursor,
    'champion': champion,
  });
}
