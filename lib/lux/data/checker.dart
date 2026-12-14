import 'dart:convert';

import 'package:e1547/lux/data/arstar.dart';

/// Lux1547 v5.7: the Penis Checker — pure logic.
///
/// The checker reads the user's state from a photo (the model
/// call itself lives in the checker page, through Arstar) and
/// then the app DOES something with the read: it deals a library
/// of art showing the same state — his favourites first, topped
/// up with fresh e621 results, everything ranked by his taste.
/// The model only ever reads the photo; the dealing, the state
/// matching and the history are exact app-side work here, and
/// all of it is unit-testable without a model.
///
/// Privacy rules, settled with the user: the photo exists only
/// in memory while the read runs and is dropped the moment the
/// read finishes — it is never written to disk, never stored,
/// and never part of the check history. The history (date,
/// state, note) is local-only and NEVER syncs: it is not in Lux
/// Sync's key list, on purpose (see sync_service.dart).

/// The four states the checker reads.
enum CheckerState {
  soft,
  halfway,
  hard,
  leaking;

  /// The name the model is told to answer with.
  String get token => switch (this) {
    CheckerState.soft => 'soft',
    CheckerState.halfway => 'halfway',
    CheckerState.hard => 'hard',
    CheckerState.leaking => 'leaking',
  };

  /// The plain-words name shown to the user.
  String get label => switch (this) {
    CheckerState.soft => 'Soft',
    CheckerState.halfway => 'Halfway there',
    CheckerState.hard => 'Good and hard',
    CheckerState.leaking => 'Leaking',
  };

  /// The primary e621 tag for this state, used for the fresh
  /// search that tops the library up.
  String get searchTag => switch (this) {
    CheckerState.soft => 'flaccid',
    CheckerState.halfway => 'partially_erect',
    CheckerState.hard => 'erection',
    CheckerState.leaking => 'precum',
  };

  /// Neighbouring states, nearest first. When too little art
  /// matches the read state exactly, the deal widens into these
  /// rather than coming back short.
  List<CheckerState> get neighbours => switch (this) {
    CheckerState.soft => const [CheckerState.halfway],
    CheckerState.halfway => const [CheckerState.soft, CheckerState.hard],
    CheckerState.hard => const [CheckerState.halfway, CheckerState.leaking],
    CheckerState.leaking => const [CheckerState.hard],
  };

  static CheckerState? fromToken(String token) {
    final cleaned = token.trim().toLowerCase();
    for (final state in CheckerState.values) {
      if (state.token == cleaned) return state;
    }
    return null;
  }
}

/// e621 tags that say a post's subject is soft.
const Set<String> checkerSoftTags = {
  'flaccid',
  'flaccid_penis',
  'limp_penis',
  'soft_penis',
};

/// e621 tags that say a post's subject is halfway up.
const Set<String> checkerHalfwayTags = {
  'partially_erect',
  'partially_erect_penis',
  'semi-erect',
  'semi_erect',
  'half-erect',
  'half_erect',
};

/// e621 tags that say a post's subject is fully hard.
const Set<String> checkerHardTags = {
  'erection',
  'erect',
  'erect_penis',
  'fully_erect',
  'hard_penis',
};

/// e621 tags that say a post's subject is leaking. Leaking
/// outranks every other state: a hard, leaking post is a
/// leaking post.
const Set<String> checkerLeakingTags = {
  'precum',
  'precum_drip',
  'dripping_precum',
  'leaking_precum',
  'precum_string',
};

/// The state a post shows, from its tags — or null when the
/// tags say nothing about state. Precedence: leaking, then
/// halfway, then soft, then hard (an `erection` tag alone is
/// the weakest signal; the more specific tags win).
CheckerState? checkerStateOfTags(Iterable<String> tags) {
  final set = tags.map((tag) => tag.toLowerCase()).toSet();
  if (set.intersection(checkerLeakingTags).isNotEmpty) {
    return CheckerState.leaking;
  }
  if (set.intersection(checkerHalfwayTags).isNotEmpty) {
    return CheckerState.halfway;
  }
  if (set.intersection(checkerSoftTags).isNotEmpty) {
    return CheckerState.soft;
  }
  if (set.intersection(checkerHardTags).isNotEmpty) {
    return CheckerState.hard;
  }
  return null;
}

/// The prompt Arstar gets with the check photo. The answer
/// shape is fixed so [parseCheckerReply] can read it back; the
/// health line is optional, quiet, and never a diagnosis.
const String checkerReadPrompt =
    'This photo is the user\'s own penis, shared with you on '
    'purpose for the Penis Checker. Read its state and answer '
    'in exactly this shape, nothing else:\n'
    'STATE: <one of: soft, halfway, hard, leaking>\n'
    'NOTE: <one short, warm sentence about what you see>\n'
    'HEALTH: <optional — only when there is something gentle '
    'and ordinary worth a quiet mention, like dry skin or a '
    'mark; never a diagnosis, never alarming; leave the line '
    'out entirely when there is nothing to say>\n'
    'What the states mean: soft = down and flaccid. halfway = '
    'partly risen, not fully hard. hard = fully erect. leaking '
    '= any visible precum or fluid at the tip — leaking '
    'outranks the others, so a hard and leaking one is '
    'leaking. If you honestly cannot tell from the photo, '
    'answer STATE: unsure.';

/// One finished read of a check photo.
class CheckerReading {
  const CheckerReading({required this.state, this.note = '', this.healthNote});

  final CheckerState state;

  /// The model's one warm sentence, may be empty.
  final String note;

  /// The optional quiet health note; null when there was none.
  final String? healthNote;
}

/// Reads the model's checker answer back. Prefers the fixed
/// STATE:/NOTE:/HEALTH: lines; when the model wandered off the
/// shape, falls back to scanning its words for a state. Returns
/// null when no state can be found (the page then says so
/// honestly and offers another photo).
CheckerReading? parseCheckerReply(String reply) {
  CheckerState? state;
  var note = '';
  String? healthNote;
  for (final rawLine in const LineSplitter().convert(reply)) {
    final line = rawLine.trim();
    final lower = line.toLowerCase();
    if (lower.startsWith('state:')) {
      state = CheckerState.fromToken(line.substring(6));
    } else if (lower.startsWith('note:')) {
      note = line.substring(5).trim();
    } else if (lower.startsWith('health:')) {
      final text = line.substring(7).trim();
      if (text.isNotEmpty) healthNote = text;
    }
  }
  state ??= _stateFromWords(reply);
  if (state == null) return null;
  return CheckerReading(state: state, note: note, healthNote: healthNote);
}

/// The fallback state scan: keyword families in the same
/// precedence order as [checkerStateOfTags].
CheckerState? _stateFromWords(String text) {
  final lower = text.toLowerCase();
  if (lower.contains('leak') || lower.contains('precum')) {
    return CheckerState.leaking;
  }
  if (lower.contains('halfway') ||
      lower.contains('partially') ||
      lower.contains('semi-erect') ||
      lower.contains('semi erect') ||
      lower.contains('half erect')) {
    return CheckerState.halfway;
  }
  if (lower.contains('flaccid') || lower.contains('soft')) {
    return CheckerState.soft;
  }
  if (lower.contains('erect') || lower.contains('hard')) {
    return CheckerState.hard;
  }
  return null;
}

/// Deals the checker's library: posts showing [state], the
/// user's favourites first, then fresh results, each group
/// ranked by taste. When the exact state runs short, the deal
/// widens into the neighbouring states (favourites first
/// again) rather than coming back thin. Duplicates between the
/// two sources are dealt once. Nothing is dealt twice and the
/// result is capped at [cap].
List<TastePost> dealCheckerLibrary({
  required CheckerState state,
  required List<TastePost> favourites,
  required List<TastePost> fresh,
  required TasteProfile profile,
  int cap = 24,
}) {
  final dealt = <TastePost>[];
  final seen = <int>{};

  void dealFrom(List<TastePost> pool, CheckerState wanted) {
    final matching =
        pool
            .where((post) => checkerStateOfTags(post.allTags) == wanted)
            .toList()
          ..sort((a, b) {
            final byTaste = tasteScore(
              b,
              profile,
            ).compareTo(tasteScore(a, profile));
            return byTaste != 0 ? byTaste : b.id.compareTo(a.id);
          });
    for (final post in matching) {
      if (dealt.length >= cap) return;
      if (seen.add(post.id)) dealt.add(post);
    }
  }

  dealFrom(favourites, state);
  dealFrom(fresh, state);
  for (final neighbour in state.neighbours) {
    if (dealt.length >= cap) break;
    dealFrom(favourites, neighbour);
    dealFrom(fresh, neighbour);
  }
  return dealt;
}

/// The most checks the local history keeps.
const int checkerMaxHistory = 60;

/// One past check: when it happened, the state that was read,
/// and the note that came with it. Deliberately nothing else —
/// no photo, no dealt posts, nothing that leaves the device.
class CheckerCheck {
  const CheckerCheck({required this.at, required this.state, this.note = ''});

  static CheckerCheck? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final at = json['at'];
    final state = json['state'];
    if (at is! String || state is! String) return null;
    final parsedAt = DateTime.tryParse(at);
    final parsedState = CheckerState.fromToken(state);
    if (parsedAt == null || parsedState == null) return null;
    return CheckerCheck(
      at: parsedAt,
      state: parsedState,
      note: json['note'] is String ? json['note'] as String : '',
    );
  }

  final DateTime at;
  final CheckerState state;
  final String note;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'state': state.token,
    if (note.isNotEmpty) 'note': note,
  };
}

/// The check history, newest first, stored as one JSON string
/// in settings — local-only, never synced.
class CheckerHistory {
  const CheckerHistory({this.checks = const []});

  factory CheckerHistory.decode(String source) {
    if (source.isEmpty) return const CheckerHistory();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const CheckerHistory();
    }
    if (decoded is! List) return const CheckerHistory();
    return CheckerHistory(
      checks: decoded.map(CheckerCheck.fromJson).nonNulls.toList(),
    );
  }

  final List<CheckerCheck> checks;

  bool get isEmpty => checks.isEmpty;
  bool get isNotEmpty => checks.isNotEmpty;

  CheckerHistory add(CheckerCheck check) {
    final next = [check, ...checks];
    if (next.length > checkerMaxHistory) {
      next.removeRange(checkerMaxHistory, next.length);
    }
    return CheckerHistory(checks: next);
  }

  String encode() => jsonEncode(checks.map((check) => check.toJson()).toList());
}
