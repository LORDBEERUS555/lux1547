import 'dart:async';
import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Lux1547 v4: Offline packs. One tap packs every unseen
/// Subscriptions and Favourites Live post (full-size media) into
/// the app's own storage, for viewing with no signal — camping
/// mode.
class OfflinePacksPage extends StatefulWidget {
  const OfflinePacksPage({super.key});

  @override
  State<OfflinePacksPage> createState() => _OfflinePacksPageState();
}

class _OfflinePacksPageState extends State<OfflinePacksPage> {
  Map<int, Post> _posts = const {};
  bool _loading = true;
  bool _packing = false;
  int _packedCount = 0;
  int _packTotal = 0;

  OfflinePack get _pack => packForIdentity(
    context.read<Settings>().offlinePacks.value,
    context.read<Client>().identity.id,
  );

  void _savePack(OfflinePack pack) {
    final settings = context.read<Settings>();
    settings.offlinePacks.value = storePackForIdentity(
      settings.offlinePacks.value,
      context.read<Client>().identity.id,
      pack,
    );
  }

  Future<Directory> _packDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(path.join(docs.path, 'offline_pack'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final pack = _pack;
    if (pack.isEmpty) {
      setState(() {
        _posts = const {};
        _loading = false;
      });
      return;
    }
    try {
      final posts = await context.read<Client>().posts.byIds(
        ids: pack.posts.map((entry) => entry.postId).toList(),
      );
      if (!mounted) return;
      setState(() {
        _posts = {for (final post in posts) post.id: post};
        _loading = false;
      });
    } on Object {
      // Offline: the tiles fall back to bare entries.
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<Post>> _unseenPosts(Client client, Settings settings) async {
    final candidates = <int, Post>{};
    final follows = await client.follows.all();
    for (final follow in follows) {
      if (follow.type == FollowType.bookmark) continue;
      final posts = await client.posts.page(
        query: PostParams(tags: follow.tags).toQuery(),
        limit: 25,
      );
      for (final post in posts) {
        if (post.id > (follow.latest ?? 0)) {
          candidates[post.id] = post;
        }
      }
    }
    final username = client.identity.username;
    if (username != null) {
      final stored = FavLiveSources.decode(settings.favLiveSources.value);
      final sources = stored.isEmpty
          ? await deriveFavLiveSources(client, username)
          : stored;
      if (!sources.isEmpty) {
        // v5.3: chunked like the gem digger — one search over a
        // full source set can exceed e621's 40-term cap, and the
        // failure here was silent (the pack just never grew).
        for (final chunk in chunkFavLiveSources(sources.active)) {
          final posts = await client.posts.page(
            query: PostParams(tags: favLiveOrQuery(chunk)).toQuery(),
            limit: 50,
          );
          for (final post in posts) {
            if (post.id > settings.favLiveWatermark.value) {
              candidates[post.id] = post;
            }
          }
        }
      }
    }
    return candidates.values.toList();
  }

  Future<void> _packNow() async {
    final client = context.read<Client>();
    final settings = context.read<Settings>();
    setState(() => _packing = true);
    try {
      final dir = await _packDir();
      var pack = _pack;
      final unseen = await _unseenPosts(client, settings);
      final todo = unseen.where((post) => !pack.contains(post.id)).toList();
      setState(() {
        _packTotal = todo.length;
        _packedCount = 0;
      });
      for (final post in todo) {
        final url = post.file;
        if (url != null) {
          try {
            final cached = await DefaultCacheManager().getSingleFile(url);
            final name = '${post.id}.${post.ext}';
            final target = File(path.join(dir.path, name));
            await cached.copy(target.path);
            final stat = target.statSync();
            pack = pack.add(
              PackedPost(
                postId: post.id,
                path: name,
                size: stat.size,
                packedAt: DateTime.now(),
              ),
            );
            _savePack(pack);
          } on Object {
            // One bad download never sinks the pack.
          }
        }
        if (mounted) setState(() => _packedCount++);
      }
    } on Object {
      // Partial packs stay packed; the list shows what landed.
    }
    if (mounted) {
      setState(() => _packing = false);
      await _load();
    }
  }

  Future<void> _remove(PackedPost entry) async {
    final dir = await _packDir();
    final file = File(path.join(dir.path, entry.path));
    if (file.existsSync()) file.deleteSync();
    _savePack(_pack.remove(entry.postId));
    await _load();
  }

  Future<void> _removeAll() async {
    final dir = await _packDir();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    _savePack(const OfflinePack());
    await _load();
  }

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final pack = _pack;
    return Scaffold(
      // Lux1547 v4.1: drawer attached, like every stock page.
      drawer: const RouterDrawer(),
      appBar: AppBar(
        title: const Text('Offline packs'),
        actions: [
          if (!pack.isEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'Delete the whole pack',
              onPressed: () => unawaited(_removeAll()),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.luggage),
                  title: Text(
                    pack.isEmpty
                        ? 'Nothing packed yet'
                        : '${pack.posts.length} posts · '
                              '${_sizeLabel(pack.totalSize)}',
                  ),
                  subtitle: const Text(
                    'Unseen Subscriptions + Favourites Live, full size',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.download_for_offline),
                    label: Text(
                      _packing
                          ? 'Packing $_packedCount of $_packTotal…'
                          : 'Pack for offline',
                    ),
                    onPressed: _packing ? null : () => unawaited(_packNow()),
                  ),
                ),
                const Divider(),
                Expanded(
                  child: pack.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Pack before you head out — the posts wait '
                              'here, no signal needed.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: pack.posts.length,
                          itemBuilder: (context, index) {
                            final entry = pack.posts[index];
                            final post = _posts[entry.postId];
                            return ListTile(
                              leading: post == null
                                  ? const Icon(Icons.image)
                                  : SizedBox(
                                      width: 56,
                                      height: 56,
                                      child: PostImageWidget(
                                        post: post,
                                        size: PostImageSize.preview,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                              title: Text('Post #${entry.postId}'),
                              subtitle: Text(_sizeLabel(entry.size)),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => unawaited(_remove(entry)),
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => OfflinePostPage(
                                    entry: entry,
                                    post: post,
                                    directory: _packDir,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

/// Views one packed post from local storage: images directly,
/// videos through the app's player.
class OfflinePostPage extends StatefulWidget {
  const OfflinePostPage({
    super.key,
    required this.entry,
    required this.post,
    required this.directory,
  });

  final PackedPost entry;
  final Post? post;
  final Future<Directory> Function() directory;

  @override
  State<OfflinePostPage> createState() => _OfflinePostPageState();
}

class _OfflinePostPageState extends State<OfflinePostPage> {
  File? _file;
  Player? _player;
  VideoController? _controller;

  bool get _isVideo {
    final ext = widget.entry.path.split('.').last.toLowerCase();
    return ext == 'mp4' || ext == 'webm' || ext == 'mov';
  }

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final dir = await widget.directory();
    final file = File(path.join(dir.path, widget.entry.path));
    if (!mounted) return;
    setState(() => _file = file);
    if (_isVideo) {
      final player = Player();
      final controller = VideoController(player);
      await player.open(Media(file.path));
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _controller = controller;
      });
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text('Post #${widget.entry.postId}'),
      ),
      body: file == null
          ? const Center(child: CircularProgressIndicator())
          : _isVideo
          ? _controller == null
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Video(controller: _controller!))
          : Center(child: Image.file(file, fit: BoxFit.contain)),
    );
  }
}
