import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v2: Favourites Live — a feed sibling to Subscriptions that
/// watches the artists and tags found in the user's favourited posts.
/// It is a parallel feed: Subscriptions itself is untouched. Sources
/// can be muted individually from the feed's drawer (bell toggles),
/// and posts newer than the last visit carry the NEW badge.
class FavouritesLivePage extends StatefulWidget {
  const FavouritesLivePage({super.key});

  @override
  State<FavouritesLivePage> createState() => _FavouritesLivePageState();
}

class _FavouritesLivePageState extends State<FavouritesLivePage> {
  /// Seen-watermark captured when the page opens, so badges stay
  /// stable while browsing even though the stored watermark advances.
  late int _watermark;
  bool _building = false;

  @override
  void initState() {
    super.initState();
    _watermark = context.read<Settings>().favLiveWatermark.value;
  }

  Settings get _settings => context.read<Settings>();

  Future<void> _rebuild() async {
    final client = context.read<Client>();
    final username = client.identity.username;
    if (username == null || _building) return;
    setState(() => _building = true);
    try {
      final derived = await deriveFavLiveSources(client, username);
      final current = FavLiveSources.decode(_settings.favLiveSources.value);
      final kept = derived.artists.followedBy(derived.tags).toSet();
      _settings.favLiveSources.value = derived
          .copyWith(muted: current.muted.where(kept.contains).toList())
          .encode();
    } on Exception catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to build Favourites Live')),
        );
      }
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  void _toggleSource(String source) {
    final sources = FavLiveSources.decode(_settings.favLiveSources.value);
    _settings.favLiveSources.value = sources.toggleMuted(source).encode();
  }

  void _markAllSeen() {
    setState(() => _watermark = _settings.favLiveWatermark.value);
  }

  Widget _message(BuildContext context, {required Widget child}) {
    return AdaptiveScaffold(
      appBar: const DefaultAppBar(title: Text('Favourites Live')),
      drawer: const RouterDrawer(),
      body: Center(
        child: Padding(padding: const EdgeInsets.all(24), child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final settings = context.watch<Settings>();
    return RouterDrawerEntry<FavouritesLivePage>(
      child: ValueListenableBuilder<String>(
        valueListenable: settings.favLiveSources,
        builder: (context, encoded, child) {
          final sources = FavLiveSources.decode(encoded);

          if (client.identity.username == null) {
            return _message(
              context,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.person_search, size: 48),
                  SizedBox(height: 16),
                  Text(
                    'Favourites Live is unavailable for anonymous users',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          }

          if (sources.isEmpty) {
            return _message(
              context,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.favorite, size: 48),
                  const SizedBox(height: 16),
                  const Text(
                    'Favourites Live watches new posts from the artists '
                    'and tags in your favourites.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _building ? null : _rebuild,
                    child: Text(_building ? 'Building…' : 'Build my feed'),
                  ),
                ],
              ),
            );
          }

          return FilterControllerProvider(
            create: (_) => PostFilter(client),
            keys: (_) => [client],
            child: ChangeNotifierProvider(
              key: ValueKey(sources.query),
              create: (_) => PostParamsController(
                initial: PostParams(tags: sources.query),
              ),
              child: PostPageHistoryConnector(
                child: UnseenPostsScope(
                  watermark: _watermark,
                  child: PostPageQueryBuilder(
                    builder: (context, state, query) {
                      final data = state.data;
                      if (data != null && data.pages.isNotEmpty) {
                        final ids = data.pages
                            .expand((p) => p)
                            .map((p) => p.id);
                        if (ids.isNotEmpty) {
                          final maxId = ids.reduce((a, b) => a > b ? a : b);
                          if (maxId > settings.favLiveWatermark.value) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (maxId > settings.favLiveWatermark.value) {
                                settings.favLiveWatermark.value = maxId;
                              }
                            });
                          }
                        }
                      }
                      return SelectionLayout<Post>(
                        items: state.data?.pages.expand((p) => p).toList(),
                        keyOf: (post) => post.id,
                        child: AdaptiveScaffold(
                          appBar: const PostSelectionAppBar(
                            child: DefaultAppBar(
                              title: Text('Favourites Live'),
                              actions: [ContextDrawerButton()],
                            ),
                          ),
                          floatingActionButton: const PostsPageFab(),
                          drawer: const RouterDrawer(),
                          endDrawer: ContextDrawer(
                            title: const Text('Favourites Live'),
                            children: [
                              ListTile(
                                leading: const Icon(Icons.refresh),
                                title: const Text('Rebuild from favourites'),
                                onTap: _building ? null : _rebuild,
                              ),
                              ListTile(
                                leading: const Icon(Icons.mark_email_read),
                                title: const Text('Mark all as seen'),
                                onTap: _markAllSeen,
                              ),
                              const Divider(),
                              for (final artist in sources.artists)
                                SwitchListTile(
                                  secondary: Icon(
                                    sources.muted.contains(artist)
                                        ? Icons.notifications_off
                                        : Icons.notifications_active,
                                  ),
                                  title: Text(artist),
                                  subtitle: const Text('artist'),
                                  value: !sources.muted.contains(artist),
                                  onChanged: (_) => _toggleSource(artist),
                                ),
                              for (final tag in sources.tags)
                                SwitchListTile(
                                  secondary: Icon(
                                    sources.muted.contains(tag)
                                        ? Icons.notifications_off
                                        : Icons.notifications_active,
                                  ),
                                  title: Text(tag),
                                  subtitle: const Text('tag'),
                                  value: !sources.muted.contains(tag),
                                  onChanged: (_) => _toggleSource(tag),
                                ),
                            ],
                          ),
                          body: LimitedWidthLayout(
                            child: ListenableBuilder(
                              listenable: settings.tileSize,
                              builder: (context, child) => TileLayout(
                                tileSize: settings.tileSize.value,
                                child: const PostList(),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
