import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the Hidden-Gem Digger. Queries the tags of the
/// user's favourites ordered by score, then re-ranks locally to
/// prefer posts with a low favourite count for their score — the
/// good stuff almost nobody has found yet.
class HiddenGemsPage extends StatefulWidget {
  const HiddenGemsPage({super.key});

  @override
  State<HiddenGemsPage> createState() => _HiddenGemsPageState();
}

class _HiddenGemsPageState extends State<HiddenGemsPage> {
  List<Post> _gems = const [];
  bool _loading = true;
  String? _error;

  /// Set when a load succeeded but dug up nothing — a result,
  /// not a failure, so it is shown differently from [_error].
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final client = context.read<Client>();
    final settings = context.read<Settings>();
    final username = client.identity.username;
    if (username == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in so your favourites can seed the digger.';
      });
      return;
    }
    try {
      final stored = FavLiveSources.decode(settings.favLiveSources.value);
      final sources = stored.isEmpty
          ? await deriveFavLiveSources(client, username)
          : stored;
      if (sources.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'Favourite some posts first — the digger digs there.';
          });
        }
        return;
      }
      // v5.3: the tag set can hold up to 50 sources, but e621
      // refuses any search with more than 40 terms in total —
      // and order:score counts as one. The old single search
      // over the whole set therefore failed every time with a
      // 422. Fetch the set in cap-sized chunks instead and
      // merge; the ranking afterwards is unchanged.
      final found = <int, Post>{};
      final chunks = chunkFavLiveSources(sources.active, reservedTerms: 1);
      for (final chunk in chunks) {
        for (int page = 1; page <= 2; page++) {
          final posts = await client.posts.page(
            query: PostParams(
              tags: '${favLiveOrQuery(chunk)} order:score',
            ).toQuery(),
            page: page,
            limit: 75,
          );
          mergeGemsById(found, posts);
          if (posts.isEmpty) break;
        }
      }
      if (!mounted) return;
      setState(() {
        _gems = rankGems(found.values);
        _error = null;
        _notice = found.isEmpty
            ? 'The digger found nothing this time.'
            : null;
        _loading = false;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '${luxFetchErrorMessage(error)} Pull to try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1: drawer attached, like every stock page.
      drawer: const RouterDrawer(),
      appBar: AppBar(title: const Text('Hidden gems')),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() {
            _loading = true;
            _error = null;
            _notice = null;
          });
          await _load();
        },
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!),
                  ),
                ],
              )
            : _notice != null
            ? ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Row(
                      children: [
                        const Icon(Icons.diamond_outlined),
                        const SizedBox(width: 12),
                        Expanded(child: Text(_notice!)),
                      ],
                    ),
                  ),
                ],
              )
            : GridView.builder(
                padding: const EdgeInsets.all(4),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: _gems.length,
                itemBuilder: (context, index) => PostTile(post: _gems[index]),
              ),
      ),
    );
  }
}
