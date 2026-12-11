import 'dart:convert';

/// Lux1547 v4: the last seen favourite/comment counts of one of the
/// user's own uploads, used by the own-posts notification check.
class OwnPostStats {
  const OwnPostStats({required this.favourites, required this.comments});

  final int favourites;
  final int comments;

  Map<String, dynamic> toJson() => {
    'favourites': favourites,
    'comments': comments,
  };

  static OwnPostStats? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final favourites = value['favourites'];
    final comments = value['comments'];
    if (favourites is! int || comments is! int) return null;
    return OwnPostStats(favourites: favourites, comments: comments);
  }
}

/// A change worth notifying about on one of the user's own posts.
class OwnPostActivity {
  const OwnPostActivity({
    required this.postId,
    required this.newFavourites,
    required this.newComments,
  });

  final int postId;
  final int newFavourites;
  final int newComments;
}

/// The stored baseline: post id to last seen stats.
Map<int, OwnPostStats> decodeOwnPostStats(String source) {
  if (source.isEmpty) return const {};
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map<String, dynamic>) return const {};
  return {
    for (final MapEntry(:key, :value) in decoded.entries)
      if (int.tryParse(key) != null && OwnPostStats.fromJson(value) != null)
        int.parse(key): OwnPostStats.fromJson(value)!,
  };
}

String encodeOwnPostStats(Map<int, OwnPostStats> stats) => jsonEncode({
  for (final MapEntry(:key, :value) in stats.entries) '$key': value.toJson(),
});

/// Diffs [current] against the stored [baseline]. Posts that are
/// not in the baseline yet are first sightings: they join the
/// baseline silently and never produce activity, so turning the
/// feature on does not flood the user with old news.
({Map<int, OwnPostStats> baseline, List<OwnPostActivity> activity})
diffOwnPosts(Map<int, OwnPostStats> baseline, Map<int, OwnPostStats> current) {
  final next = {...baseline};
  final activity = <OwnPostActivity>[];
  for (final MapEntry(:key, :value) in current.entries) {
    final previous = baseline[key];
    next[key] = value;
    if (previous == null) continue;
    final newFavourites = value.favourites - previous.favourites;
    final newComments = value.comments - previous.comments;
    if (newFavourites > 0 || newComments > 0) {
      activity.add(
        OwnPostActivity(
          postId: key,
          newFavourites: newFavourites > 0 ? newFavourites : 0,
          newComments: newComments > 0 ? newComments : 0,
        ),
      );
    }
  }
  return (baseline: next, activity: activity);
}
