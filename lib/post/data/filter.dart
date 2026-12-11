import 'package:e1547/client/client.dart';
import 'package:e1547/lux/data/mood.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'filter.freezed.dart';

class PostFilter extends FilterController<Post>
    implements ValueNotifier<PostFilterValue> {
  PostFilter(
    this.client, {
    PostFilterValue? value,
    this.comicFilter,
    this.moodDial,
  }) : _value = value ?? const PostFilterValue() {
    client.traits.addListener(_updateDenyList);
    comicFilter?.addListener(_updateComicFilter);
    moodDial?.addListener(_updateMoodDial);
  }

  final Client client;

  /// Lux1547 v3: the persisted comic filter, when the owning page
  /// opts into it. Pages that leave this null (pools, profiles,
  /// Subscriptions, Favourites Live) keep stock behaviour.
  final ValueListenable<ComicFilter>? comicFilter;

  ComicFilter get comicFilterMode => comicFilter?.value ?? ComicFilter.all;

  void _updateComicFilter() => notifyListeners();

  /// Lux1547 v4: the persisted mood dial position, when the owning
  /// page opts into it (Home and search feeds). Pages that leave
  /// this null keep stock behaviour.
  final ValueListenable<double>? moodDial;

  void _updateMoodDial() => notifyListeners();

  PostFilterValue _value;

  final Map<int, _PostFilterCache> _filterCache = {};

  static const Duration _staleAfter = Duration(minutes: 5);

  DateTime _evictedAt = DateTime.now();

  void _updateDenyList() {
    _filterCache.clear();
    notifyListeners();
  }

  @override
  Object idOf(Post post) => post.id;

  @override
  bool filter(Post post) {
    if (!allows(post)) return false;
    final mood = moodDial;
    if (mood != null && !MoodDial.allows(mood.value, post.rating)) {
      return false;
    }
    return switch (comicFilterMode) {
      ComicFilter.all => true,
      ComicFilter.noComics => !post.isComic,
      ComicFilter.comicsOnly => post.isComic,
    };
  }

  bool allows(PostSummary post) => !denies(post);

  @override
  PostFilterValue get value => _value;

  @override
  set value(PostFilterValue value) {
    if (_value == value) return;
    _value = value;
    notifyListeners();
  }

  bool get denying => value.denying;
  set denying(bool enabled) => value = value.copyWith(denying: enabled);

  List<String> get allowedEntries => value.allowedEntries;
  set allowedEntries(List<String> entries) {
    final newValue = value.copyWith(allowedEntries: entries);
    if (value == newValue) return;
    _filterCache.clear();
    value = newValue;
  }

  List<int> get allowedPosts => value.allowedPosts;
  set allowedPosts(List<int> posts) =>
      value = value.copyWith(allowedPosts: posts);

  void allow(int postId) {
    if (!allowedPosts.contains(postId)) {
      allowedPosts = [...allowedPosts, postId];
    }
  }

  void disallow(int postId) {
    allowedPosts = allowedPosts.where((id) => id != postId).toList();
  }

  void enable(String entry) {
    if (!allowedEntries.contains(entry)) {
      allowedEntries = [...allowedEntries, entry];
    }
  }

  void disable(String entry) {
    if (allowedEntries.contains(entry)) {
      allowedEntries = allowedEntries.where((e) => e != entry).toList();
    }
  }

  void toggle(String entry) {
    if (allowedEntries.contains(entry)) {
      disable(entry);
    } else {
      enable(entry);
    }
  }

  Map<String, int> get blockedCountsByEntry {
    if (!denying) return const {};
    final counts = <String, int>{};
    for (final post in tracked) {
      if (allowedPosts.contains(post.id)) continue;
      for (final entry in entriesFor(post)) {
        if (allowedEntries.contains(entry)) continue;
        counts[entry] = (counts[entry] ?? 0) + 1;
      }
    }
    return counts;
  }

  List<String> entriesFor(PostSummary post) {
    final now = DateTime.now();
    _evictStaleEntries(now);

    final cached = _filterCache[post.id];

    if (cached == null ||
        (!identical(cached.post, post) && cached.hash != post.hashCode)) {
      final deniers = post.getDeniers(client.traits.value.denylist).toList();
      _filterCache[post.id] = (
        post: post,
        hash: post.hashCode,
        entries: deniers,
        lastAccessed: now,
      );
      return deniers;
    }

    _filterCache[post.id] = (
      post: post,
      hash: cached.hash,
      entries: cached.entries,
      lastAccessed: now,
    );
    return cached.entries;
  }

  void _evictStaleEntries(DateTime now) {
    if (now.difference(_evictedAt) < _staleAfter) return;
    _evictedAt = now;
    final cutoff = now.subtract(_staleAfter);
    _filterCache.removeWhere((_, entry) => entry.lastAccessed.isBefore(cutoff));
  }

  bool blocks(PostSummary post) {
    if (!denying) return false;
    return entriesFor(post).any((entry) => !allowedEntries.contains(entry));
  }

  bool denies(PostSummary post) {
    if (allowedPosts.contains(post.id)) return false;
    return blocks(post);
  }

  @override
  void dispose() {
    client.traits.removeListener(_updateDenyList);
    comicFilter?.removeListener(_updateComicFilter);
    moodDial?.removeListener(_updateMoodDial);
    super.dispose();
  }
}

class FavoritePostFilter extends PostFilter {
  FavoritePostFilter(
    super.client, {
    super.value,
    super.comicFilter,
    super.moodDial,
  });

  @override
  bool allows(PostSummary post) {
    if (post.isFavorited) return true;
    return super.allows(post);
  }
}

typedef _PostFilterCache = ({
  PostSummary post,
  int hash,
  List<String> entries,
  DateTime lastAccessed,
});

@freezed
abstract class PostFilterValue with _$PostFilterValue {
  const factory PostFilterValue({
    @Default(true) bool denying,
    @Default([]) List<String> allowedEntries,
    @Default([]) List<int> allowedPosts,
  }) = _PostFilterValue;
}
