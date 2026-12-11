import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v3: three-way comic filter for post feeds, mirroring the
/// video resolution picker. The choice persists in [Settings] and the
/// page's post filter applies it as a view layer.
class DrawerComicFilter extends StatelessWidget {
  const DrawerComicFilter({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<ComicFilter>(
      valueListenable: settings.comicFilter,
      builder: (context, value, child) => ListTile(
        title: const Text('Comics'),
        subtitle: Text(value.title),
        leading: const Icon(Icons.auto_stories),
        onTap: () => showDialog(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Comics'),
            children: ComicFilter.values
                .map(
                  (filter) => ListTile(
                    title: Text(filter.title),
                    trailing: filter == value ? const Icon(Icons.check) : null,
                    onTap: () {
                      settings.comicFilter.value = filter;
                      Navigator.of(context).maybePop();
                    },
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }
}
