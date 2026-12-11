import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/task/task.dart';
import 'package:filesize/filesize.dart';
import 'package:flutter/material.dart';

class FileDisplay extends StatelessWidget {
  const FileDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SavedDisplay(post: post),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text('File', style: TextStyle(fontSize: 16)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TagGesture(
                tag: 'rating:${post.rating.name}',
                child: Text(post.rating.title),
              ),
              Text('${post.width} x ${post.height}'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(DateFormatting.dateTime(post.createdAt.toLocal())),
              Text(filesize(post.size, 1)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (post.updatedAt != null)
                Text(DateFormatting.dateTime(post.updatedAt!.toLocal())),
              TagGesture(tag: 'type:${post.ext}', child: Text(post.ext)),
            ],
          ),
        ),
        const Divider(),
      ],
    );
  }
}

/// Lux1547 v3: persistent "already saved" state on the post page,
/// driven by the permanent downloads record.
class SavedDisplay extends StatelessWidget {
  const SavedDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final int identity = context.watch<Client>().identity.id;
    final TaskRepository repository = TaskRepository(
      database: context.watch<AppStorage>().sqlite,
    );
    return StreamBuilder<DateTime?>(
      stream: repository.watchDownloadedAt(post.id, identity: identity),
      builder: (context, snapshot) {
        final DateTime? saved = snapshot.data;
        if (saved == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              Icon(
                Icons.download_done,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Saved ${DateFormatting.date(saved.toLocal())}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
        );
      },
    );
  }
}
