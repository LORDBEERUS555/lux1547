import 'dart:async';
import 'dart:typed_data';

import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5.7: the Penis Checker.
///
/// The user shows Arstar a photo; Arstar (on-device, through
/// [ArstarService]) reads the state — soft, halfway, good and
/// hard, or leaking — and the app deals a library of art showing
/// the same state: his favourites first, topped up with fresh
/// e621 results, ranked by his taste. A mirror, in art.
///
/// Privacy, settled with the user: the photo lives only in this
/// page's memory while the read runs and is dropped the moment
/// the read finishes — never written to disk, never stored,
/// never synced. The check history (date, state, note) is
/// local-only and never syncs (see checker.dart).
class CheckerPage extends StatefulWidget {
  const CheckerPage({super.key, required this.service});

  /// The Arstar page's service, shared so there is only ever
  /// one model loaded (and one Windows sidecar).
  final ArstarService service;

  @override
  State<CheckerPage> createState() => _CheckerPageState();
}

enum _CheckerPhase { checking, setup, idle, reading, dealt, failed }

class _CheckerPageState extends State<CheckerPage> {
  _CheckerPhase _phase = _CheckerPhase.checking;
  String? _error;

  /// The check photo. Held ONLY while a read is running; set
  /// back to null the moment the read finishes, whatever the
  /// outcome. Never persisted anywhere.
  Uint8List? _photo;

  CheckerReading? _reading;
  List<Post> _dealt = const [];
  int _dealtFromFavourites = 0;
  late CheckerHistory _history;

  Settings get _settings => context.read<Settings>();

  @override
  void initState() {
    super.initState();
    _history = CheckerHistory.decode(_settings.arstarCheckerHistory.value);
    unawaited(_checkInstalled());
  }

  Future<void> _checkInstalled() async {
    final installed = await widget.service.isInstalled();
    if (!mounted) return;
    setState(
      () => _phase = installed ? _CheckerPhase.idle : _CheckerPhase.setup,
    );
  }

  Future<void> _pickAndCheck() async {
    // v5.7.1: an explicit extension list, not the picker's
    // generic image type — that type only surfaced PNGs on
    // Windows, hiding the JPEGs phone cameras produce.
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: arstarPhotoExtensions,
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes == null || !mounted) return;
    await _runCheck(bytes);
  }

  /// One full check: read the photo, drop the photo, deal the
  /// library, record the history line.
  Future<void> _runCheck(Uint8List bytes) async {
    setState(() {
      _phase = _CheckerPhase.reading;
      _photo = bytes;
      _error = null;
      _reading = null;
      _dealt = const [];
    });
    CheckerReading? reading;
    try {
      final reply = await widget.service.askOnce(
        checkerReadPrompt,
        imageBytes: bytes,
      );
      reading = parseCheckerReply(reply);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        // The photo is dropped on failure too — the read is
        // over either way.
        _photo = null;
        _phase = _CheckerPhase.failed;
        _error = 'Arstar could not read that photo: $e';
      });
      return;
    }
    // The read is finished: the photo goes away NOW, before
    // anything else happens with the result.
    if (mounted) setState(() => _photo = null);
    if (reading == null) {
      if (!mounted) return;
      setState(() {
        _phase = _CheckerPhase.failed;
        _error =
            'Arstar could not tell the state from that photo. '
            'Try another one — a clearer, closer shot reads best.';
      });
      return;
    }
    await _deal(reading);
  }

  /// Deals the state-matched library: favourites first, fresh
  /// e621 results on top, all ranked by taste (checker.dart).
  Future<void> _deal(CheckerReading reading) async {
    final client = context.read<Client>();
    try {
      final favouritePosts = <Post>[];
      for (var page = 1; page <= 2; page++) {
        final posts = await client.posts.favorites(page: page, limit: 75);
        favouritePosts.addAll(posts);
        if (posts.isEmpty) break;
      }
      final profile = TasteProfile.build(
        favouritePosts.map(tastePostFromPost).toList(),
      );
      final freshPosts = await client.posts.page(
        query: PostParams(
          tags: '${reading.state.searchTag} order:favcount',
        ).toQuery(),
        limit: 40,
      );
      final dealt = dealCheckerLibrary(
        state: reading.state,
        favourites: favouritePosts.map(tastePostFromPost).toList(),
        fresh: freshPosts.map(tastePostFromPost).toList(),
        profile: profile,
      );
      final byId = <int, Post>{
        for (final post in favouritePosts) post.id: post,
        for (final post in freshPosts) post.id: post,
      };
      final favouriteIds = favouritePosts.map((post) => post.id).toSet();
      if (!mounted) return;
      setState(() {
        _reading = reading;
        _dealt = dealt.map((post) => byId[post.id]).nonNulls.toList();
        _dealtFromFavourites = dealt
            .where((post) => favouriteIds.contains(post.id))
            .length;
        _phase = _CheckerPhase.dealt;
      });
      _history = _history.add(
        CheckerCheck(
          at: DateTime.now(),
          state: reading.state,
          note: reading.note,
        ),
      );
      _settings.arstarCheckerHistory.value = _history.encode();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _CheckerPhase.failed;
        _error = 'The read worked, but dealing the art failed: $e';
      });
    }
  }

  /// The toy-link extra: one buzz at the user's saved intensity,
  /// when the link is enabled and actually connected. Never the
  /// headline — a small button under the dealt library.
  Future<void> _buzzToy() async {
    final settings = _settings;
    try {
      final toy = context.read<ToyService>();
      if (!toy.isConnected) {
        _showSnack('The toy link is not connected right now.');
        return;
      }
      toy.setIntensity(settings.toyIntensity.value);
      await Future<void>.delayed(const Duration(seconds: 3));
      toy.stop();
    } on Object {
      _showSnack('The toy link is not available here.');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openSlideshow(int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            _CheckerSlideshow(posts: _dealt, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Top-level Lux pages carry the drawer.
      drawer: const RouterDrawer(),
      appBar: AppBar(title: const Text('Penis Checker')),
      body: switch (_phase) {
        _CheckerPhase.checking => const Center(
          child: CircularProgressIndicator(),
        ),
        _CheckerPhase.setup => _setupView(),
        _ => _mainView(),
      },
    );
  }

  Widget _setupView() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'The Checker runs on Arstar, and Arstar\'s brain is not '
          'downloaded on this device yet. Open Arstar from the '
          'drawer and download it first — it is a one-time 3.0 GB '
          'download, then everything runs on-device.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _mainView() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Show Arstar a photo. She reads your state — soft, '
          'halfway, good and hard, or leaking — and deals you a '
          'library of art in the same state: your favourites '
          'first, topped up with fresh finds, all picked for your '
          'taste.',
        ),
        const SizedBox(height: 8),
        const Text(
          'The photo is read on this device and deleted the '
          'moment the read finishes. It is never saved, never '
          'sent anywhere, and never part of the history below.',
        ),
        const SizedBox(height: 16),
        if (_phase == _CheckerPhase.reading) ...[
          if (_photo != null)
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  _photo!,
                  width: 160,
                  height: 160,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 12),
          const Center(child: Text('Arstar is looking…')),
        ] else ...[
          FilledButton.icon(
            icon: const Icon(Icons.photo_camera),
            label: Text(
              _phase == _CheckerPhase.dealt ? 'Check again' : 'Start a check',
            ),
            onPressed: _pickAndCheck,
          ),
        ],
        if (_phase == _CheckerPhase.failed && _error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_phase == _CheckerPhase.dealt && _reading != null) ...[
          const SizedBox(height: 24),
          _resultCard(),
          const SizedBox(height: 16),
          if (_dealt.isEmpty)
            const Text(
              'No art matched that state this time. Your '
              'favourites and the fresh shelf both came up empty '
              'for it — a later check may deal better.',
            )
          else ...[
            Text(
              'Your mirror — $_dealtFromFavourites from your '
              'favourites, ${_dealt.length - _dealtFromFavourites} '
              'fresh. Tap one to open it, or start the slideshow.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.slideshow),
                label: const Text('Slideshow'),
                onPressed: () => _openSlideshow(0),
              ),
            ),
            const SizedBox(height: 8),
            _grid(),
          ],
          if (_settings.toyEnabled.value) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.vibration),
                label: const Text('Give the toy a buzz'),
                onPressed: _buzzToy,
              ),
            ),
          ],
        ],
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 32),
          Text('Past checks', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Kept on this device only. This history never syncs.'),
          const SizedBox(height: 8),
          for (final check in _history.checks)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(check.state.label),
              subtitle: check.note.isEmpty ? null : Text(check.note),
              trailing: Text(_formatWhen(check.at)),
            ),
        ],
      ],
    );
  }

  Widget _resultCard() {
    final reading = _reading!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reading.state.label,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (reading.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(reading.note),
            ],
            if (reading.healthNote != null) ...[
              const SizedBox(height: 8),
              Text(
                reading.healthNote!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.check_circle_outline, size: 16),
                const SizedBox(width: 6),
                Text(
                  'Photo deleted',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid() {
    final tileSize = _settings.tileSize.value.toDouble();
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: tileSize <= 0 ? 200 : tileSize,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemCount: _dealt.length,
      itemBuilder: (context, index) {
        // No onTap: PostTile's own tap opens the post properly.
        return PostTile(post: _dealt[index]);
      },
    );
  }

  static String _formatWhen(DateTime at) {
    final minute = at.minute.toString().padLeft(2, '0');
    return '${at.month}/${at.day} · ${at.hour}:$minute';
  }
}

/// The dealt library, full-screen, one post at a time. Swipe to
/// move; tap the picture to open the post properly.
class _CheckerSlideshow extends StatefulWidget {
  const _CheckerSlideshow({required this.posts, required this.initialIndex});

  final List<Post> posts;
  final int initialIndex;

  @override
  State<_CheckerSlideshow> createState() => _CheckerSlideshowState();
}

class _CheckerSlideshowState extends State<_CheckerSlideshow> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openPost(int id) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PostsPage(params: PostParams(tags: 'id:$id')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${_index + 1} / ${widget.posts.length}')),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.posts.length,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) {
          final post = widget.posts[index];
          return GestureDetector(
            onTap: () => _openPost(post.id),
            child: PostImageWidget(post: post, size: PostImageSize.sample),
          );
        },
      ),
    );
  }
}
