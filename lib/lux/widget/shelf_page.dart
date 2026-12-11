import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: Today's Shelf — a once-a-day shelf of unseen
/// Subscriptions and Favourites Live posts (about 20; about 40 on
/// Fridays, the biggest faving day), plus a Forgotten Favourites
/// shelf of artists not favourited in about six months.
class TodaysShelfPage extends StatefulWidget {
  const TodaysShelfPage({super.key});

  @override
  State<TodaysShelfPage> createState() => _TodaysShelfPageState();
}

class _TodaysShelfPageState extends State<TodaysShelfPage> {
  List<Post> _shelf = const [];
  List<Post> _forgotten = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final client = context.read<Client>();
    final settings = context.read<Settings>();
    final now = DateTime.now();
    final cache = ShelfCache.decode(settings.shelfCache.value);
    try {
      if (cache.day == ShelfCache.dayKey(now) && cache.postIds.isNotEmpty) {
        final shelf = await client.posts.byIds(ids: cache.postIds);
        final forgotten = cache.forgottenIds.isEmpty
            ? <Post>[]
            : await client.posts.byIds(ids: cache.forgottenIds);
        if (!mounted) return;
        setState(() {
          _shelf = shelf;
          _forgotten = forgotten;
          _loading = false;
        });
        return;
      }
      await _build(client, settings, now);
    } on Object {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'The shelf could not be built. Pull to try again.';
        });
      }
    }
  }

  Future<void> _build(Client client, Settings settings, DateTime now) async {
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
        final posts = await client.posts.page(
          query: PostParams(tags: '( ${active.query} )').toQuery(),
          limit: 50,
        );
        for (final post in posts) {
          if (post.id > settings.favLiveWatermark.value) {
            candidates[post.id] = post;
          }
        }
      }
    }

    final sorted = candidates.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    final shelf = sorted.take(shelfSizeFor(now)).toList();

    // Forgotten favourites: artists whose newest favourite is
    // older than about six months.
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

    if (!mounted) return;
    setState(() {
      _shelf = shelf;
      _forgotten = forgotten;
      _loading = false;
    });
  }

  Widget _grid(List<Post> posts) {
    if (posts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Nothing here yet.'),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: posts.length,
      itemBuilder: (context, index) => PostTile(post: posts[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1: top-level pages carry the drawer, like every
      // stock page — without it this page had no way out at all.
      drawer: const RouterDrawer(),
      appBar: AppBar(title: const Text("Today's shelf")),
      body: RefreshIndicator(
        onRefresh: () async {
          context.read<Settings>().shelfCache.value = '';
          setState(() => _loading = true);
          await _load();
        },
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!),
                    )
                  else ...[
                    _grid(_shelf),
                    const ListTile(
                      leading: Icon(Icons.history),
                      title: Text('Forgotten favourites'),
                      subtitle: Text(
                        'Artists you used to favourite, quiet for months',
                      ),
                    ),
                    _grid(_forgotten),
                  ],
                ],
              ),
      ),
    );
  }
}
