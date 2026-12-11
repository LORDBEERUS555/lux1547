import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:e1547/lux/data/colour.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Lux1547 v4: computes and caches the dominant colour of post
/// thumbnails for the colour filter. Colours are computed from the
/// small preview image, cached in memory and in a preferences JSON
/// map (post id to ARGB), capped so the cache cannot grow without
/// bound. Listeners are notified as colours land, so a sorted feed
/// settles into place.
class PostColourService extends ChangeNotifier {
  PostColourService({required this.readCache, required this.writeCache});

  /// Reads/writes the persisted colour cache (the settings string).
  final String Function() readCache;
  final void Function(String value) writeCache;

  static const int _cap = 2000;

  final Map<int, int> _colours = {};
  final Set<int> _pending = {};
  bool _loaded = false;

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    final source = readCache();
    if (source.isEmpty) return;
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) {
        for (final MapEntry(:key, :value) in decoded.entries) {
          final id = int.tryParse(key);
          if (id != null && value is int) _colours[id] = value;
        }
      }
    } on FormatException {
      // A corrupt cache is rebuilt from scratch.
    }
  }

  int? colourOf(int postId) {
    _ensureLoaded();
    return _colours[postId];
  }

  /// Computes colours for any of [posts] that are not cached yet.
  /// Safe to call on every build: pending and cached posts are
  /// skipped, and fetches are plain cache-manager downloads of the
  /// preview image.
  void ensure(Iterable<Post> posts) {
    _ensureLoaded();
    for (final post in posts) {
      if (_colours.containsKey(post.id) || _pending.contains(post.id)) {
        continue;
      }
      final url = post.preview ?? post.sample ?? post.file;
      if (url == null) continue;
      _pending.add(post.id);
      unawaited(_compute(post.id, url));
    }
  }

  Future<void> _compute(int postId, String url) async {
    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      frame.image.dispose();
      codec.dispose();
      if (data == null) return;
      final colour = dominantColour(data.buffer.asUint8List());
      if (colour == null) return;
      _colours[postId] = colour;
      _persist();
      notifyListeners();
    } on Object {
      // A failed thumbnail simply stays uncoloured; the post keeps
      // its place at the back of the sorted feed.
    } finally {
      _pending.remove(postId);
    }
  }

  void _persist() {
    if (_colours.length > _cap) {
      final excess = _colours.length - _cap;
      for (final key in _colours.keys.take(excess).toList()) {
        _colours.remove(key);
      }
    }
    writeCache(
      jsonEncode({
        for (final MapEntry(:key, :value) in _colours.entries) '$key': value,
      }),
    );
  }
}
