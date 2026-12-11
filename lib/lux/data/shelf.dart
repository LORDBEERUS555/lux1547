import 'dart:convert';

/// Lux1547 v4: how many posts Today's Shelf holds on [day].
/// Fridays are the user's biggest favouriting day, so the Friday
/// shelf is a double helping.
int shelfSizeFor(DateTime day) => day.weekday == DateTime.friday ? 40 : 20;

/// Lux1547 v4: artists the user used to favourite but has not
/// favourited anything from in a long while. [favouritesByArtist]
/// maps an artist to the creation dates of the user's favourited
/// posts by them. An artist counts as forgotten when their most
/// recent favourited post is older than [away] and they have at
/// least [minFavourites] favourited posts — a one-off favourite
/// from long ago is not an old love.
List<String> forgottenArtists(
  Map<String, List<DateTime>> favouritesByArtist, {
  required DateTime now,
  Duration away = const Duration(days: 180),
  int minFavourites = 2,
  int cap = 10,
}) {
  final cutoff = now.subtract(away);
  final entries = favouritesByArtist.entries.where((entry) {
    if (entry.value.length < minFavourites) return false;
    final newest = entry.value.reduce((a, b) => a.isAfter(b) ? a : b);
    return newest.isBefore(cutoff);
  }).toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
  return entries.take(cap).map((e) => e.key).toList();
}

/// Lux1547 v4: the cached build of Today's Shelf for one day, so
/// the shelf is stable across visits and only rebuilt tomorrow.
class ShelfCache {
  const ShelfCache({
    this.day = '',
    this.postIds = const [],
    this.forgottenIds = const [],
  });

  factory ShelfCache.decode(String source) {
    if (source.isEmpty) return const ShelfCache();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const ShelfCache();
    }
    if (decoded is! Map<String, dynamic>) return const ShelfCache();
    final json = decoded;
    List<int> ids(String key) {
      final value = json[key];
      return value is List ? value.whereType<int>().toList() : const [];
    }

    return ShelfCache(
      day: json['day'] is String ? json['day'] as String : '',
      postIds: ids('postIds'),
      forgottenIds: ids('forgottenIds'),
    );
  }

  final String day;
  final List<int> postIds;
  final List<int> forgottenIds;

  static String dayKey(DateTime moment) =>
      '${moment.year.toString().padLeft(4, '0')}-'
      '${moment.month.toString().padLeft(2, '0')}-'
      '${moment.day.toString().padLeft(2, '0')}';

  bool isFor(DateTime moment) => day == dayKey(moment);

  String encode() => jsonEncode({
    'day': day,
    'postIds': postIds,
    'forgottenIds': forgottenIds,
  });
}
