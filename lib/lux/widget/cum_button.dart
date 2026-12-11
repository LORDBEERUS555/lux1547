import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/follow/data/favlive.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the shared pool behind the About to Cum button,
/// warmed from the user's favourites and favourite artists so a
/// tap never waits on the network.
final CumPool cumPool = CumPool();

bool _warming = false;

/// Fills [cumPool] from the user's favourites (two pages) and from
/// the artists and tags of Favourites Live (one page). Safe to call
/// repeatedly; concurrent calls collapse into one.
Future<void> warmCumPool(Client client) async {
  if (_warming) return;
  _warming = true;
  try {
    final ids = <int>[];
    final username = client.identity.username;
    if (username != null) {
      for (int page = 1; page <= 2; page++) {
        final posts = await client.posts.favorites(page: page, limit: 75);
        ids.addAll(posts.map((post) => post.id));
        if (posts.isEmpty) break;
      }
      // Plus posts by the artists of those favourites, so the pool
      // is favourites OR favourite-artist posts, as specified.
      final sources = await deriveFavLiveSources(client, username);
      if (sources.artists.isNotEmpty) {
        final query =
            '( ${sources.artists.map((artist) => 'artist:$artist').join(' ~')} )';
        final posts = await client.posts.page(
          query: PostParams(tags: query).toQuery(),
          limit: 75,
        );
        ids.addAll(posts.map((post) => post.id));
      }
    }
    cumPool.warm(ids);
  } on Object {
    // A failed warm-up leaves the previous pool in place; the
    // button fetches live when the pool is empty.
  } finally {
    _warming = false;
  }
}

/// Lux1547 v4: the About to Cum button. Fixed spot on the feed
/// screens — the same side as the user's preferred hand, floating
/// above the search button — and one tap deals a random favourite
/// full-screen. No menus, no searching, no stopping.
class CumButton extends StatefulWidget {
  const CumButton({super.key});

  @override
  State<CumButton> createState() => _CumButtonState();
}

class _CumButtonState extends State<CumButton> {
  @override
  void initState() {
    super.initState();
    unawaited(warmCumPool(context.read<Client>()));
  }

  @override
  Widget build(BuildContext context) {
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
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const CumPostPage()),
              ),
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

/// The full-screen random post. Tap anywhere to deal another.
class CumPostPage extends StatefulWidget {
  const CumPostPage({super.key});

  @override
  State<CumPostPage> createState() => _CumPostPageState();
}

class _CumPostPageState extends State<CumPostPage> {
  Post? _post;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_deal());
  }

  Future<void> _deal() async {
    final client = context.read<Client>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (cumPool.isEmpty) {
        await warmCumPool(client);
      }
      int? id = cumPool.deal();
      if (id == null && client.identity.username != null) {
        // The pool could not be warmed (offline, no favourites):
        // fall back to a live random pick from the favourites.
        final posts = await client.posts.page(
          query: PostParams(
            tags: 'fav:${client.identity.username} order:random',
          ).toQuery(),
          limit: 1,
        );
        id = posts.isEmpty ? null : posts.first.id;
        if (id != null) {
          if (mounted) {
            setState(() {
              _post = posts.first;
              _loading = false;
            });
          }
          return;
        }
      }
      if (id == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'No favourites to draw from yet.';
          });
        }
        return;
      }
      final post = await client.posts.get(id: id);
      if (mounted) {
        setState(() {
          _post = post;
          _loading = false;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load a post. Tap to try again.';
        });
      }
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
                child: PostImageWidget(post: post, size: PostImageSize.file),
              )
            else if (_loading)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            else
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _error ?? 'Nothing here. Tap to try again.',
                    style: const TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            if (post != null)
              Positioned(
                bottom: MediaQuery.of(context).padding.bottom + 12,
                left: 0,
                right: 0,
                child: const Center(
                  child: Text(
                    'tap for another',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
