import 'dart:math';

/// Lux1547 v4: the About to Cum button's pick logic. The pool holds
/// post ids warmed up ahead of time from the user's favourites and
/// favourite artists, so a tap never waits on the network. Picks
/// are random and never repeat the immediately previous pick when
/// the pool has more than one post in it.
class CumPool {
  CumPool({Random? random}) : _random = random ?? Random();

  final Random _random;
  final List<int> _pool = [];
  int? _last;

  bool get isEmpty => _pool.isEmpty;
  int get size => _pool.length;
  List<int> get posts => List.unmodifiable(_pool);

  /// Replaces the pool with [postIds] (deduplicated). The last pick
  /// is kept when it survives the refresh, so the no-repeat rule
  /// holds across warm-ups.
  void warm(Iterable<int> postIds) {
    final seen = <int>{};
    _pool
      ..clear()
      ..addAll(postIds.where(seen.add));
    if (_last != null && !_pool.contains(_last)) _last = null;
  }

  /// Deals the next random post id, or null when the pool is empty.
  int? deal() {
    if (_pool.isEmpty) return null;
    if (_pool.length == 1) return _last = _pool.single;
    int next;
    do {
      next = _pool[_random.nextInt(_pool.length)];
    } while (next == _last);
    _last = next;
    return next;
  }
}
