import 'package:e1547/post/post.dart';

/// Lux1547 v4: the mood dial. A single slider position, soft on the
/// left and wild on the right, mapped to the set of ratings a feed
/// shows. The dial is continuous; the rating mix moves in four
/// bands as it slides:
///
/// - soft (below 0.25): safe only
/// - leaning soft (0.25–0.5): safe and questionable
/// - open (0.5–0.75): everything — the stock behaviour
/// - wild (0.75 and up): questionable and explicit
abstract final class MoodDial {
  /// The position that leaves feeds untouched.
  static const double neutral = 0.625;

  static Set<Rating> ratingsFor(double position) {
    final double value = position.clamp(0, 1).toDouble();
    if (value < 0.25) return {Rating.s};
    if (value < 0.5) return {Rating.s, Rating.q};
    if (value < 0.75) return {Rating.s, Rating.q, Rating.e};
    return {Rating.q, Rating.e};
  }

  static bool allows(double position, Rating rating) =>
      ratingsFor(position).contains(rating);

  static String labelFor(double position) {
    final double value = position.clamp(0, 1).toDouble();
    if (value < 0.25) return 'Soft';
    if (value < 0.5) return 'Leaning soft';
    if (value < 0.75) return 'Open';
    return 'Wild';
  }
}
