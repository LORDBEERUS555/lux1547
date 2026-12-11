import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the Upload Helper. On the post edit page, suggests
/// tags drawn from the user's own previous uploads (most frequent
/// first); tapping a chip adds it to the tag field. Suggestions
/// only — nothing is ever added or submitted on its own.
class UploadTagSuggestions extends StatefulWidget {
  const UploadTagSuggestions({super.key, required this.controller});

  final TextEditingController controller;

  @override
  State<UploadTagSuggestions> createState() => _UploadTagSuggestionsState();
}

class _UploadTagSuggestionsState extends State<UploadTagSuggestions> {
  List<List<String>> _uploads = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final client = context.read<Client>();
    final username = client.identity.username;
    if (username == null) {
      setState(() => _loaded = true);
      return;
    }
    try {
      final tagSets = <List<String>>[];
      for (int page = 1; page <= 2; page++) {
        final posts = await client.posts.page(
          query: PostParams(tags: 'user:$username').toQuery(),
          page: page,
          limit: 75,
        );
        for (final post in posts) {
          tagSets.add([for (final tags in post.tags.values) ...tags]);
        }
        if (posts.isEmpty) break;
      }
      if (!mounted) return;
      setState(() {
        _uploads = tagSets;
        _loaded = true;
      });
    } on Object {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _uploads.isEmpty) return const SizedBox.shrink();
    final current = widget.controller.text
        .split(' ')
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toList();
    final suggestions = suggestUploadTags(
      previousUploads: _uploads,
      current: current,
    );
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Suggested from your uploads'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in suggestions)
                ActionChip(
                  label: Text(tag),
                  onPressed: () {
                    final current = widget.controller.text.trim();
                    widget.controller.text = current.isEmpty
                        ? '$tag '
                        : '$current $tag ';
                    widget.controller.selection = TextSelection.collapsed(
                      offset: widget.controller.text.length,
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
