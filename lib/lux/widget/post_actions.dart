import 'dart:async';
import 'dart:typed_data';

import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:share_plus/share_plus.dart';

/// Lux1547 v4: extra actions on the post page — "Send to Remi"
/// and "More like this".
class LuxPostActions extends StatelessWidget {
  const LuxPostActions({super.key, required this.post});

  final Post post;

  String get _postUrl => 'https://e621.net/posts/${post.id}';

  Future<void> _sendToRemi(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final source = post.file ?? post.sample;
      if (source == null) {
        await SharePlus.instance.share(ShareParams(text: _postUrl));
        return;
      }
      final file = await DefaultCacheManager().getSingleFile(source);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: _postUrl),
      );
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not prepare the post to send')),
      );
    }
  }

  /// Lux1547 v5: hand this post's picture to Arstar and let it
  /// look at it — describe it and suggest tags.
  Future<void> _askArstar(BuildContext context) async {
    final navigator = Navigator.of(context);
    final source = post.sample ?? post.file;
    Uint8List? bytes;
    if (source != null) {
      try {
        final file = await DefaultCacheManager().getSingleFile(source);
        bytes = await file.readAsBytes();
      } on Object {
        bytes = null;
      }
    }
    await navigator.push(
      MaterialPageRoute(
        builder: (context) => ArstarPage(
          initialImage: bytes,
          initialPrompt: describePicturePrompt,
        ),
      ),
    );
  }

  void _moreLikeThis(BuildContext context) {
    final tags = <String>[];
    void take(String key, int count) {
      final values = post.tags[key] ?? const [];
      tags.addAll(values.take(count));
    }

    take('artist', 1);
    take('character', 2);
    take('general', 3);
    if (tags.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            PostsPage(params: PostParams(tags: tags.join(' '))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        spacing: 8,
        children: [
          ActionChip(
            avatar: const Icon(Icons.send, size: 18),
            label: const Text('Send to Remi'),
            onPressed: () => unawaited(_sendToRemi(context)),
          ),
          ActionChip(
            avatar: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('More like this'),
            onPressed: () => _moreLikeThis(context),
          ),
          ActionChip(
            avatar: const Icon(Icons.edit, size: 18),
            label: const Text('Ask Arstar'),
            onPressed: () => unawaited(_askArstar(context)),
          ),
        ],
      ),
    );
  }
}
