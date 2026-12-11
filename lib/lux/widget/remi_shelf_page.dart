import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the From Remi shelf — posts from a local list of
/// post ids/URLs that Remi hands over, imported by pasting text or
/// picking a text file. No server; the list lives on the device.
class FromRemiPage extends StatefulWidget {
  const FromRemiPage({super.key});

  @override
  State<FromRemiPage> createState() => _FromRemiPageState();
}

class _FromRemiPageState extends State<FromRemiPage> {
  List<Post> _posts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  List<int> get _ids => remiShelfForIdentity(
    context.read<Settings>().remiShelf.value,
    context.read<Client>().identity.id,
  );

  Future<void> _load() async {
    final ids = _ids;
    if (ids.isEmpty) {
      setState(() {
        _posts = const [];
        _loading = false;
      });
      return;
    }
    try {
      final posts = await context.read<Client>().posts.byIds(ids: ids);
      if (!mounted) return;
      setState(() {
        _posts = posts;
        _loading = false;
      });
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _store(List<int> ids) {
    final settings = context.read<Settings>();
    settings.remiShelf.value = storeRemiShelfForIdentity(
      settings.remiShelf.value,
      context.read<Client>().identity.id,
      ids,
    );
  }

  Future<void> _importPaste() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import from Remi'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Post ids or e621 links, any mix',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !mounted) return;
    _store([..._ids, ...parseRemiShelf(text)]);
    setState(() => _loading = true);
    await _load();
  }

  Future<void> _importFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final text = await File(path).readAsString();
    if (!mounted) return;
    _store([..._ids, ...parseRemiShelf(text)]);
    setState(() => _loading = true);
    await _load();
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear the shelf?'),
        content: const Text('Every post on the From Remi shelf goes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    _store(const []);
    setState(() => _posts = const []);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1: drawer attached, like every stock page.
      drawer: const RouterDrawer(),
      appBar: AppBar(
        title: const Text('From Remi'),
        actions: [
          IconButton(
            icon: const Icon(Icons.content_paste),
            tooltip: 'Import pasted list',
            onPressed: () => unawaited(_importPaste()),
          ),
          IconButton(
            icon: const Icon(Icons.file_open_outlined),
            tooltip: 'Import text file',
            onPressed: () => unawaited(_importFile()),
          ),
          if (_ids.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: 'Clear shelf',
              onPressed: () => unawaited(_clear()),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _posts.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nothing here yet. When Remi finds you something, '
                  'import the list and it lands on this shelf.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: _posts.length,
              itemBuilder: (context, index) => PostTile(post: _posts[index]),
            ),
    );
  }
}

/// Reads one identity's shelf ids out of the shared store.
List<int> remiShelfForIdentity(String store, int identityId) {
  if (store.isEmpty) return const [];
  try {
    final decoded = jsonDecode(store);
    if (decoded is! Map<String, dynamic>) return const [];
    final value = decoded['$identityId'];
    return value is List ? value.whereType<int>().toList() : const [];
  } on FormatException {
    return const [];
  }
}

/// Writes one identity's shelf ids into the shared store.
String storeRemiShelfForIdentity(String store, int identityId, List<int> ids) {
  Map<String, dynamic> decoded = {};
  if (store.isNotEmpty) {
    try {
      final parsed = jsonDecode(store);
      if (parsed is Map<String, dynamic>) decoded = parsed;
    } on FormatException {
      decoded = {};
    }
  }
  if (ids.isEmpty) {
    decoded.remove('$identityId');
  } else {
    decoded['$identityId'] = ids;
  }
  return jsonEncode(decoded);
}
