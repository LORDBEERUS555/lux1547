import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter/material.dart';

/// Enqueues download tasks for [items]. The floating task bubble surfaces
/// progress; this call returns as soon as the tasks are persisted.
///
/// Lux1547 v3: posts that are already in the downloads are called out
/// first, so the same file does not silently land on the device twice.
Future<void> postDownloadingNotification(
  BuildContext context,
  Set<Post> items,
) async {
  if (items.isEmpty) return;
  final TasksController controller = context.read<TasksController>();
  final Map<int, DateTime> saved = await controller.repository.downloadedAtFor(
    items.map((post) => post.id),
    identity: controller.identity,
  );
  if (!context.mounted) return;

  Set<Post> targets = items;
  if (saved.isNotEmpty) {
    final List<Post> duplicates = items
        .where((post) => saved.containsKey(post.id))
        .toList();
    final bool all = duplicates.length == items.length;
    final _DuplicateChoice? choice = await showDialog<_DuplicateChoice>(
      context: context,
      builder: (context) =>
          _AlreadySavedDialog(duplicates: duplicates, saved: saved, all: all),
    );
    if (!context.mounted) return;
    targets = switch (choice) {
      _DuplicateChoice.anyway => items,
      _DuplicateChoice.skip =>
        items.where((post) => !saved.containsKey(post.id)).toSet(),
      _ => const {},
    };
    if (targets.isEmpty) return;
  }

  await controller.enqueueAll(
    targets.map(
      (post) => TaskRequest(
        action: TaskAction.download,
        postId: post.id,
        metadata: TaskMetadata(
          previewUrl: post.preview,
          fileUrl: post.file,
          fileName: post.downloadFileName,
        ),
      ),
    ),
  );
}

enum _DuplicateChoice { anyway, skip }

class _AlreadySavedDialog extends StatelessWidget {
  const _AlreadySavedDialog({
    required this.duplicates,
    required this.saved,
    required this.all,
  });

  final List<Post> duplicates;
  final Map<int, DateTime> saved;
  final bool all;

  @override
  Widget build(BuildContext context) {
    final bool single = duplicates.length == 1;
    return AlertDialog(
      title: Text(single ? 'Already saved' : 'Some already saved'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            single
                ? 'You already downloaded post #${duplicates.single.id} '
                      'on ${DateFormatting.date(saved[duplicates.single.id]!.toLocal())}.'
                : '${duplicates.length} of these posts are already '
                      'in your downloads:',
          ),
          if (!single) ...[
            const SizedBox(height: 8),
            ...duplicates
                .take(6)
                .map(
                  (post) => Text(
                    '#${post.id} — '
                    '${DateFormatting.date(saved[post.id]!.toLocal())}',
                  ),
                ),
            if (duplicates.length > 6)
              Text('…and ${duplicates.length - 6} more'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (!all)
          TextButton(
            onPressed: () => Navigator.of(context).pop(_DuplicateChoice.skip),
            child: const Text('Skip saved'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_DuplicateChoice.anyway),
          child: const Text('Download anyway'),
        ),
      ],
    );
  }
}

/// Enqueues favorite or unfavorite tasks for [items], skipping ones already in
/// the target state.
Future<void> postFavoritingNotification(
  BuildContext context,
  Set<Post> items,
  bool isLiked,
) async {
  if (items.isEmpty) return;
  final TasksController controller = context.read<TasksController>();
  final TaskAction action = isLiked
      ? TaskAction.unfavorite
      : TaskAction.favorite;
  final Iterable<Post> targets = items.where(
    (post) => isLiked ? post.isFavorited : !post.isFavorited,
  );
  if (targets.isEmpty) return;
  await controller.enqueueAll(
    targets.map(
      (post) => TaskRequest(
        action: action,
        postId: post.id,
        metadata: TaskMetadata(previewUrl: post.preview),
      ),
    ),
  );
}
