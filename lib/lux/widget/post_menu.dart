import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5.4: true on desktop platforms, where mouse and
/// keyboard are the primary input. Desktop-only affordances
/// (right-click menus, scrollbars, window memory) gate on this
/// so phone behaviour stays completely unchanged.
bool get luxDesktopPlatform =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux;

/// One entry in a tile's right-click menu.
class LuxMenuAction {
  const LuxMenuAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

/// Desktop-only: right-clicking (secondary tap) the child opens
/// a context menu at the pointer. On touch platforms — or with
/// no actions — this is a transparent wrapper and the child
/// behaves exactly as before.
class LuxTileContextMenu extends StatelessWidget {
  const LuxTileContextMenu({
    super.key,
    required this.actions,
    required this.child,
  });

  final List<LuxMenuAction> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!luxDesktopPlatform || actions.isEmpty) return child;
    return GestureDetector(
      onSecondaryTapDown: (details) =>
          _showMenu(context, details.globalPosition),
      child: child,
    );
  }

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selected = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(position, position),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final action in actions)
          PopupMenuItem<VoidCallback>(
            value: action.onPressed,
            child: Row(
              children: [
                Icon(action.icon, size: 20),
                const SizedBox(width: 12),
                Text(action.label),
              ],
            ),
          ),
      ],
    );
    selected?.call();
  }
}

/// The standard tile actions for an e621 post — the same actions
/// the post page offers: open, favourite, download, and open in
/// the browser.
List<LuxMenuAction> postTileActions(
  BuildContext context,
  Post post, {
  VoidCallback? onOpen,
}) => [
  LuxMenuAction(
    icon: Icons.open_in_full,
    label: 'Open post',
    onPressed: onOpen ?? () => defaultPushPostDetail(context, post),
  ),
  LuxMenuAction(
    icon: post.isFavorited ? Icons.favorite : Icons.favorite_border,
    label: post.isFavorited ? 'Unfavourite' : 'Favourite',
    onPressed: () =>
        postFavoritingNotification(context, {post}, post.isFavorited),
  ),
  if (post.file != null)
    LuxMenuAction(
      icon: Icons.file_download,
      label: 'Download',
      onPressed: () => postDownloadingNotification(context, {post}),
    ),
  LuxMenuAction(
    icon: Icons.open_in_browser,
    label: 'Open in browser',
    onPressed: () => launch(context.read<Client>().withHost(post.link)),
  ),
];
