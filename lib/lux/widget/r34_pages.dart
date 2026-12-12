import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:e1547/app/app.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:share_plus/share_plus.dart';

/// Lux1547 v4: the engine switcher. One app, two engines — the
/// e621 side (everything stock, Subscriptions untouched) and a
/// parallel rule34.xxx side over the Gelbooru API.
class EngineSwitchPage extends StatelessWidget {
  const EngineSwitchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final engine = settings.engine.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Engine')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _EngineCard(
            title: 'e621',
            subtitle:
                'The full Lux1547: Subscriptions, favourites, '
                'downloads, everything.',
            icon: Icons.pets,
            selected: engine != 'r34',
            onTap: () {
              settings.engine.value = 'e621';
              Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
            },
          ),
          const SizedBox(height: 12),
          _EngineCard(
            title: 'rule34.xxx',
            subtitle:
                'A parallel client on the Gelbooru API, with '
                'its own account and favourites.',
            icon: Icons.explicit,
            selected: engine == 'r34',
            onTap: () {
              settings.engine.value = 'r34';
              Navigator.of(
                context,
              ).pushNamedAndRemoveUntil('/r34', (_) => false);
            },
          ),
          const SizedBox(height: 24),
          const ListTile(
            subtitle: Text(
              'rule34.xxx needs your own API key for its API: '
              'rule34.xxx → My Account → Options → API Access. '
              'Enter your user id and key under Settings → rule34.',
            ),
          ),
        ],
      ),
    );
  }
}

class _EngineCard extends StatelessWidget {
  const _EngineCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: selected ? const Icon(Icons.check_circle) : null,
        onTap: onTap,
      ),
    );
  }
}

/// The user's rule34.xxx favourites, kept locally as post ids
/// (the Gelbooru API has no favourites endpoint for this use).
List<int> r34FavouriteIds(String raw) {
  if (raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? decoded.whereType<int>().toList() : const [];
  } on FormatException {
    return const [];
  }
}

R34Client _clientFor(Settings settings) => R34Client(
  userId: settings.r34UserId.value.trim(),
  apiKey: settings.r34ApiKey.value.trim(),
);

/// Lux1547 v4: the rule34.xxx home — browse and search over the
/// Gelbooru API, with the mood dial, colour filter, tag bundles
/// and double-tap favourites working the same way as on e621
/// wherever the API's data allows.
class R34HomePage extends StatefulWidget {
  const R34HomePage({super.key, this.initialTags = ''});

  final String initialTags;

  @override
  State<R34HomePage> createState() => _R34HomePageState();
}

class _R34HomePageState extends State<R34HomePage> {
  late final TextEditingController _search = TextEditingController(
    text: widget.initialTags,
  );
  late final PostColourService _colours = PostColourService(
    readCache: () => _colourCache,
    writeCache: (value) => _colourCache = value,
  );
  String _colourCache = '';
  List<R34Post> _posts = const [];
  int _page = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _search.dispose();
    _colours.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    final settings = context.read<Settings>();
    final client = _clientFor(settings);
    setState(() {
      if (reset) {
        _loading = true;
        _page = 0;
      } else {
        _loadingMore = true;
      }
      _error = null;
    });
    try {
      final posts = await client.page(
        tags: _search.text.trim(),
        page: reset ? 0 : _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _posts = reset ? posts : [..._posts, ...posts];
        if (!reset) _page++;
        _loading = false;
        _loadingMore = false;
      });
    } on Object {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _error =
              'rule34.xxx could not be reached. Check the API '
              'key under Settings → rule34.';
        });
      }
    }
  }

  void _toggleFavourite(R34Post post) {
    final settings = context.read<Settings>();
    final ids = r34FavouriteIds(settings.r34Favourites.value).toList();
    if (ids.contains(post.id)) {
      ids.remove(post.id);
    } else {
      ids.add(post.id);
    }
    settings.r34Favourites.value = jsonEncode(ids);
    setState(() {});
  }

  List<R34Post> _visible(Settings settings) {
    var posts = _posts;
    final mood = settings.moodDial.value;
    if (mood != MoodDial.neutral) {
      posts = posts
          .where((post) => MoodDial.allows(mood, post.toPost().rating))
          .toList();
    }
    if (settings.colourFilterEnabled.value) {
      _colours.ensure(posts.map((post) => post.toPost()));
    }
    return posts;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final favourites = r34FavouriteIds(settings.r34Favourites.value).toSet();
    return Scaffold(
      appBar: AppBar(
        title: const Text('rule34'),
        actions: [
          IconButton(
            icon: const Icon(Icons.favorite),
            tooltip: 'Favourites',
            onPressed: () => Navigator.of(context).pushNamed('/r34/favourites'),
          ),
        ],
      ),
      drawer: const RouterDrawer(),
      endDrawer: ContextDrawer(
        title: const Text('rule34'),
        children: [
          const DrawerMoodDial(),
          const DrawerColourFilter(),
          _R34Bundles(
            onRun: (tags) {
              _search.text = tags;
              Navigator.of(context).pop();
              unawaited(_load(reset: true));
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        decoration: const InputDecoration(
                          hintText: 'Search rule34…',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onSubmitted: (_) => unawaited(_load(reset: true)),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: () => unawaited(_load(reset: true)),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body(settings, favourites)),
            ],
          ),
          _R34CumButton(posts: _posts),
          const ArstarButton(),
        ],
      ),
    );
  }

  Widget _body(Settings settings, Set<int> favourites) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    final visible = _visible(settings);
    if (settings.colourFilterEnabled.value) {
      return ListenableBuilder(
        listenable: _colours,
        builder: (context, child) {
          final sorted = sortByColour(
            visible,
            (post) => _colours.colourOf(post.id),
            settings.colourFilterValue.value,
          );
          return _grid(sorted, favourites, settings);
        },
      );
    }
    return _grid(visible, favourites, settings);
  }

  Widget _grid(List<R34Post> posts, Set<int> favourites, Settings settings) {
    return Column(
      children: [
        Expanded(
          child: LuxTileGrid(
            itemCount: posts.length,
            itemBuilder: (context, index) {
              final post = posts[index];
              final adapted = post.toPost(
                isFavorited: favourites.contains(post.id),
              );
              void open() => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => R34PostPage(post: post),
                ),
              );
              return LuxTileContextMenu(
                actions: [
                  LuxMenuAction(
                    icon: Icons.open_in_full,
                    label: 'Open post',
                    onPressed: open,
                  ),
                  LuxMenuAction(
                    icon: favourites.contains(post.id)
                        ? Icons.favorite
                        : Icons.favorite_border,
                    label: favourites.contains(post.id)
                        ? 'Unfavourite'
                        : 'Favourite',
                    onPressed: () => _toggleFavourite(post),
                  ),
                  LuxMenuAction(
                    icon: Icons.open_in_browser,
                    label: 'Open in browser',
                    onPressed: () =>
                        launch(_clientFor(settings).postUrl(post.id)),
                  ),
                ],
                child: PostImageTile(
                  post: adapted,
                  onTap: open,
                  onDoubleTap: settings.doubleTapFavourite.value
                      ? () => _toggleFavourite(post)
                      : null,
                ),
              );
            },
          ),
        ),
        if (_posts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton(
              onPressed: _loadingMore
                  ? null
                  : () => unawaited(_load(reset: false)),
              child: Text(_loadingMore ? 'Loading…' : 'Load more'),
            ),
          ),
      ],
    );
  }
}

/// Tag bundles for the rule34 side, kept in the same store under
/// their own key.
class _R34Bundles extends StatelessWidget {
  const _R34Bundles({required this.onRun});

  final ValueChanged<String> onRun;

  static const int _key = -34;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.tagBundles,
      builder: (context, store, child) {
        final bundles = bundlesForIdentity(store, _key);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ListTile(
              leading: Icon(Icons.bookmarks),
              title: Text('Tag bundles'),
            ),
            if (bundles.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('No rule34 bundles yet.'),
              ),
            for (final bundle in bundles.bundles)
              ListTile(
                dense: true,
                title: Text(bundle.name),
                subtitle: Text(
                  bundle.tags,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () =>
                      settings.tagBundles.value = storeBundlesForIdentity(
                        settings.tagBundles.value,
                        _key,
                        bundles.remove(bundle.name),
                      ),
                ),
                onTap: () => onRun(bundle.query),
              ),
          ],
        );
      },
    );
  }
}

/// The About to Cum button, rule34 side: deals from the local
/// favourites and whatever is on screen.
class _R34CumButton extends StatelessWidget {
  const _R34CumButton({required this.posts});

  final List<R34Post> posts;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final handedness = Handedness.of(context);
    return Positioned(
      bottom: 92,
      left: handedness == Handedness.left ? 16 : null,
      right: handedness == Handedness.right ? 16 : null,
      child: Tooltip(
        message: 'About to Cum',
        child: Material(
          shape: const CircleBorder(),
          elevation: 6,
          child: Ink(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: Theme.of(context).accentGradient,
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                final ids = <int>{
                  ...r34FavouriteIds(settings.r34Favourites.value),
                  ...posts.map((post) => post.id),
                }.toList();
                if (ids.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nothing to deal from yet.')),
                  );
                  return;
                }
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (context) => R34CumPage(ids: ids)),
                );
              },
              child: const SizedBox(
                width: 56,
                height: 56,
                child: Icon(Icons.favorite, color: Colors.white, size: 28),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen random rule34 post; tap deals another.
class R34CumPage extends StatefulWidget {
  const R34CumPage({super.key, required this.ids});

  final List<int> ids;

  @override
  State<R34CumPage> createState() => _R34CumPageState();
}

class _R34CumPageState extends State<R34CumPage> {
  final _random = Random();
  R34Post? _post;
  int? _last;

  @override
  void initState() {
    super.initState();
    unawaited(_deal());
  }

  Future<void> _deal() async {
    final client = _clientFor(context.read<Settings>());
    setState(() {});
    try {
      int id = widget.ids[_random.nextInt(widget.ids.length)];
      if (widget.ids.length > 1) {
        while (id == _last) {
          id = widget.ids[_random.nextInt(widget.ids.length)];
        }
      }
      _last = id;
      final post = await client.byId(id);
      if (!mounted) return;
      setState(() => _post = post);
    } on Object {
      // The previous post stays on screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_deal()),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (post != null)
              Center(
                child: PostImageWidget(
                  post: post.toPost(),
                  size: PostImageSize.file,
                ),
              )
            else
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One rule34 post: image, tags, favourite, share.
class R34PostPage extends StatelessWidget {
  const R34PostPage({super.key, required this.post});

  final R34Post post;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final favourites = r34FavouriteIds(settings.r34Favourites.value);
    final isFavourite = favourites.contains(post.id);
    return Scaffold(
      appBar: AppBar(title: Text('Post #${post.id}')),
      body: ListView(
        children: [
          PostImageWidget(
            post: post.toPost(isFavorited: isFavourite),
            size: PostImageSize.file,
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: Icon(
                    isFavourite ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                  ),
                  label: Text(isFavourite ? 'Favourited' : 'Favourite'),
                  onPressed: () {
                    final ids = favourites.toList();
                    if (isFavourite) {
                      ids.remove(post.id);
                    } else {
                      ids.add(post.id);
                    }
                    settings.r34Favourites.value = jsonEncode(ids);
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.send, size: 18),
                  label: const Text('Send to Remi'),
                  onPressed: () => unawaited(_send(context)),
                ),
              ],
            ),
          ),
          ListTile(title: const Text('Score'), trailing: Text('${post.score}')),
          if (post.owner.isNotEmpty)
            ListTile(title: const Text('Uploader'), trailing: Text(post.owner)),
          const ListTile(title: Text('Tags')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in post.tags)
                  ActionChip(
                    label: Text(tag),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => R34HomePage(initialTags: tag),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _send(BuildContext context) async {
    final client = _clientFor(context.read<Settings>());
    final url = client.postUrl(post.id);
    try {
      final file = await DefaultCacheManager().getSingleFile(post.fileUrl);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: url),
      );
    } on Object {
      await SharePlus.instance.share(ShareParams(text: url));
    }
  }
}

/// The rule34 favourites page: the locally kept favourites.
class R34FavouritesPage extends StatefulWidget {
  const R34FavouritesPage({super.key});

  @override
  State<R34FavouritesPage> createState() => _R34FavouritesPageState();
}

class _R34FavouritesPageState extends State<R34FavouritesPage> {
  List<R34Post> _posts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final settings = context.read<Settings>();
    final client = _clientFor(settings);
    final ids = r34FavouriteIds(settings.r34Favourites.value);
    final posts = <R34Post>[];
    for (final id in ids) {
      try {
        final post = await client.byId(id);
        if (post != null) posts.add(post);
      } on Object {
        // Skip posts that fail to load.
      }
    }
    if (!mounted) return;
    setState(() {
      _posts = posts;
      _loading = false;
    });
  }

  /// Lux1547 v5.4: the right-click menu's way out of the
  /// favourites list — same store the home page's toggle writes.
  void _removeFavourite(R34Post post) {
    final settings = context.read<Settings>();
    final ids = r34FavouriteIds(settings.r34Favourites.value).toList()
      ..remove(post.id);
    settings.r34Favourites.value = jsonEncode(ids);
    setState(() => _posts = _posts.where((e) => e.id != post.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('rule34 favourites')),
      drawer: const RouterDrawer(),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _posts.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No rule34 favourites yet. Double-tap a post to '
                  'favourite it.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : LuxTileGrid(
              itemCount: _posts.length,
              itemBuilder: (context, index) {
                final post = _posts[index];
                void open() => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => R34PostPage(post: post),
                  ),
                );
                return LuxTileContextMenu(
                  actions: [
                    LuxMenuAction(
                      icon: Icons.open_in_full,
                      label: 'Open post',
                      onPressed: open,
                    ),
                    LuxMenuAction(
                      icon: Icons.favorite_border,
                      label: 'Remove from favourites',
                      onPressed: () => _removeFavourite(post),
                    ),
                    LuxMenuAction(
                      icon: Icons.open_in_browser,
                      label: 'Open in browser',
                      onPressed: () => launch(
                        _clientFor(context.read<Settings>()).postUrl(post.id),
                      ),
                    ),
                  ],
                  child: PostImageTile(
                    post: post.toPost(isFavorited: true),
                    onTap: open,
                  ),
                );
              },
            ),
    );
  }
}
