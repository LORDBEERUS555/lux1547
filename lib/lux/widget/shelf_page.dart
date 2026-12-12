import 'dart:async';

import 'package:e1547/client/client.dart';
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
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          // v5.3: say what actually happened, in words.
          _error = '${luxFetchErrorMessage(error)} Pull to try again.';
        });
      }
    }
  }

  Future<void> _build(Client client, Settings settings, DateTime now) async {
    // The build itself lives in the data layer (buildShelf) so
    // Arstar's background warm-up runs the exact same algorithm.
    final result = await buildShelf(client, settings, now);

    if (!mounted) return;
    setState(() {
      _shelf = result.shelf;
      _forgotten = result.forgotten;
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
