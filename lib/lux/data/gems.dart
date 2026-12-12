import 'package:e1547/post/post.dart';

/// Lux1547 v4: hidden-gem ranking. A gem is a post with a strong
/// score that few people have favourited: score carries the ranking,
/// and a low favourite count relative to that score pulls a post
/// up. The digger fetches score-ordered pages for the user's own
/// tags and re-ranks them locally with this score.
double gemScore(Post post) {
  final int score = post.score;
  if (score <= 0) return score.toDouble();
  // Every ten favourites roughly halve the gem value of a point of
  // score; an unfavourited high-score post keeps nearly all of it.
  return score / (1 + post.favCount / 10);
}

/// Merges [posts] into [found], keyed by post id: a post found
/// by more than one chunked search (or page) is kept once. The
/// digger fetches its tag set in chunks (see chunkFavLiveSources)
/// and merges every chunk's pages through here before ranking.
void mergeGemsById(Map<int, Post> found, Iterable<Post> posts) {
  for (final post in posts) {
    found[post.id] = post;
  }
}

/// Returns [posts] re-ranked as hidden gems, best first. Posts with
/// a non-positive score sink to the bottom in score order.
List<Post> rankGems(Iterable<Post> posts) {
  final list = posts.toList()
    ..sort((a, b) {
      final byGem = gemScore(b).compareTo(gemScore(a));
      if (byGem != 0) return byGem;
      return b.score.compareTo(a.score);
    });
  return list;
}
