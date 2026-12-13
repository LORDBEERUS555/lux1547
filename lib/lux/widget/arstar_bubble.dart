import 'package:flutter/material.dart';

/// Lux1547 v5.6: one Arstar chat bubble.
///
/// The fix this widget carries: before v5.6 the "remember
/// this" bookmark button sat in its own full-width row under
/// the text. That row's minimum height padded every bubble
/// (a one-line "Hello" rendered ~2.5× taller than its text,
/// measured from a real screenshot) and its full width forced
/// every bubble to the maximum width. Now the button is a
/// compact 26×26 chip riding at the bottom-right of the text
/// itself, and the bubble shrink-wraps its content up to
/// [maxWidth]. Colours, alignment (user right, Arstar left)
/// and the bookmark action itself are unchanged.
class ArstarBubble extends StatelessWidget {
  const ArstarBubble({
    super.key,
    required this.fromUser,
    required this.text,
    required this.maxWidth,
    this.actions,
    this.chips = const [],
    this.onRemember,
  });

  final bool fromUser;
  final String text;
  final double maxWidth;

  /// Extra controls under the message (post tiles, save
  /// buttons), when the entry carries them.
  final Widget? actions;

  /// Small chips under the message (verified post links,
  /// "Remembered:" confirmations).
  final List<Widget> chips;

  /// The bookmark action; null hides the button entirely.
  final VoidCallback? onRemember;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          color: fromUser
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(text),
                  if (actions != null) ...[const SizedBox(height: 8), actions!],
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: chips),
                  ],
                ],
              ),
            ),
            if (onRemember != null) ...[
              const SizedBox(width: 2),
              // The tight SizedBox is load-bearing: IconButton's
              // own minimum size (40) would otherwise re-inflate
              // the bubble this widget exists to keep hugging.
              SizedBox(
                width: 26,
                height: 26,
                child: IconButton(
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  tooltip: 'Teach Arstar to remember this',
                  padding: const EdgeInsets.all(2),
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemember,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
