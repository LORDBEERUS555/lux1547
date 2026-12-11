import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the tag bundles section of the feed drawers. One tap
/// on a bundle runs it as a search; the current search can be saved
/// as a new bundle.
class DrawerTagBundles extends StatelessWidget {
  const DrawerTagBundles({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final client = context.watch<Client>();
    final identity = client.identity.id;
    return ValueListenableBuilder<String>(
      valueListenable: settings.tagBundles,
      builder: (context, store, child) {
        final bundles = bundlesForIdentity(store, identity);
        final params = context.watch<PostParamsController?>();
        final currentTags = params?.value.tags?.trim() ?? '';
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
                child: Text('No bundles yet. Save a search you love.'),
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
                        identity,
                        bundles.remove(bundle.name),
                      ),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          PostsPage(params: PostParams(tags: bundle.query)),
                    ),
                  );
                },
              ),
            if (currentTags.isNotEmpty)
              ListTile(
                dense: true,
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Save current search as bundle'),
                subtitle: Text(
                  currentTags,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _saveCurrent(context, settings, currentTags),
              ),
          ],
        );
      },
    );
  }

  Future<void> _saveCurrent(
    BuildContext context,
    Settings settings,
    String tags,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name this bundle'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'the good stuff'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !context.mounted) return;
    final client = context.read<Client>();
    final identity = client.identity.id;
    final bundles = bundlesForIdentity(settings.tagBundles.value, identity);
    settings.tagBundles.value = storeBundlesForIdentity(
      settings.tagBundles.value,
      identity,
      bundles.add(TagBundle(name: name, tags: tags)),
    );
  }
}
