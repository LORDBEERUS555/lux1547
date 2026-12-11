import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';

/// Lux1547 v2: carries the "already seen" watermark of the feed that
/// is currently on screen. Posts with an id above the watermark are
/// unseen and get the NEW badge on their tile. A null watermark (the
/// default outside subscription-style feeds) disables the badge.
class UnseenPostsScope extends InheritedWidget {
  const UnseenPostsScope({
    super.key,
    required this.watermark,
    required super.child,
  });

  final int? watermark;

  static int? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UnseenPostsScope>()?.watermark;

  @override
  bool updateShouldNotify(UnseenPostsScope oldWidget) =>
      watermark != oldWidget.watermark;
}

/// Lux1547 v2: the NEW badge — a yellow triangle anchored to the top
/// corner of a post tile, shown while the post is newer than the
/// surrounding feed's seen watermark.
class NewPostBadge extends StatelessWidget {
  const NewPostBadge({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    final int? watermark = UnseenPostsScope.of(context);
    if (watermark == null || post.id <= watermark) {
      return const SizedBox.shrink();
    }
    return const CustomPaint(
      size: Size(30, 30),
      painter: _NewPostBadgePainter(),
    );
  }
}

/// Lux1547 v2: the standalone yellow corner triangle, for tiles that
/// are not posts themselves (e.g. subscription tiles with unseen
/// posts waiting).
class NewCornerTriangle extends StatelessWidget {
  const NewCornerTriangle({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: const _NewPostBadgePainter(),
    );
  }
}

class _NewPostBadgePainter extends CustomPainter {
  const _NewPostBadgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFD600));
  }

  @override
  bool shouldRepaint(_NewPostBadgePainter oldDelegate) => false;
}
