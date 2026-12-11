import 'dart:typed_data';

import 'package:e1547/lux/data/colour.dart';
import 'package:e1547/lux/data/cum_pool.dart';
import 'package:e1547/lux/data/mood.dart';
import 'package:e1547/lux/data/own_posts.dart';
import 'package:e1547/lux/data/packs.dart';
import 'package:e1547/lux/data/remi_shelf.dart';
import 'package:e1547/lux/data/shelf.dart';
import 'package:e1547/lux/data/upload_tags.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('dominantColour', () {
    Uint8List pixels(List<List<int>> rgba) =>
        Uint8List.fromList(rgba.expand((e) => e).toList());

    test('a solid image yields its colour', () {
      final colour = dominantColour(
        pixels(List.filled(16, [200, 30, 40, 255])),
      );
      expect(colour, 0xFFC81E28);
    });

    test('the majority colour wins', () {
      final colour = dominantColour(
        pixels([
          ...List.filled(12, [0, 0, 255, 255]),
          ...List.filled(4, [255, 0, 0, 255]),
        ]),
      );
      expect(colour, 0xFF0000FF);
    });

    test('transparent pixels are ignored', () {
      final colour = dominantColour(
        pixels([
          ...List.filled(12, [255, 0, 0, 0]),
          ...List.filled(4, [0, 255, 0, 255]),
        ]),
      );
      expect(colour, 0xFF00FF00);
    });

    test('a fully transparent image has no colour', () {
      expect(dominantColour(pixels(List.filled(4, [0, 0, 0, 0]))), isNull);
    });
  });

  group('sortByColour', () {
    test('closest first, unknown last, nothing dropped', () {
      const black = 0xFF000000;
      const white = 0xFFFFFFFF;
      const grey = 0xFF808080;
      final colours = <String, int?>{
        'a': white,
        'b': black,
        'c': null,
        'd': grey,
      };
      final sorted = sortByColour(
        ['a', 'b', 'c', 'd'],
        (item) => colours[item],
        black,
      );
      expect(sorted, ['b', 'd', 'a', 'c']);
    });
  });

  group('MoodDial', () {
    test('bands map to rating mixes', () {
      expect(MoodDial.ratingsFor(0), {Rating.s});
      expect(MoodDial.ratingsFor(0.3), {Rating.s, Rating.q});
      expect(MoodDial.ratingsFor(0.625), {Rating.s, Rating.q, Rating.e});
      expect(MoodDial.ratingsFor(1), {Rating.q, Rating.e});
    });

    test('the neutral position allows everything', () {
      for (final rating in Rating.values) {
        expect(MoodDial.allows(MoodDial.neutral, rating), isTrue);
      }
    });
  });

  group('CumPool', () {
    test('deals every post without immediate repeats', () {
      final pool = CumPool()..warm([1, 2, 3]);
      int? previous;
      for (int i = 0; i < 30; i++) {
        final next = pool.deal();
        expect(next, isNot(previous));
        expect([1, 2, 3], contains(next));
        previous = next;
      }
    });

    test('an empty pool deals nothing', () {
      expect(CumPool().deal(), isNull);
    });

    test('warming deduplicates', () {
      final pool = CumPool()..warm([1, 1, 2]);
      expect(pool.posts, [1, 2]);
    });
  });

  group('parseRemiShelf', () {
    test('parses ids, urls and paths', () {
      final ids = parseRemiShelf(
        '123\nhttps://e621.net/posts/456\n/posts/789, 42 #100',
      );
      expect(ids, [123, 456, 789, 42, 100]);
    });

    test('duplicates and junk are dropped', () {
      expect(parseRemiShelf('5 5 hello 0 -3'), [5]);
    });
  });

  group('suggestUploadTags', () {
    test('frequent tags first, current tags excluded', () {
      final suggestions = suggestUploadTags(
        previousUploads: [
          ['wolf', 'solo', 'red'],
          ['wolf', 'male', 'red'],
          ['wolf', 'solo'],
        ],
        current: ['solo'],
      );
      expect(suggestions, ['wolf', 'red', 'male']);
    });
  });

  group('own posts diff', () {
    test('first sightings are silent, growth notifies', () {
      const first = {1: OwnPostStats(favourites: 5, comments: 2)};
      final sighting = diffOwnPosts(const {}, first);
      expect(sighting.activity, isEmpty);
      final grown = diffOwnPosts(sighting.baseline, const {
        1: OwnPostStats(favourites: 8, comments: 2),
      });
      expect(grown.activity.single.newFavourites, 3);
      expect(grown.activity.single.newComments, 0);
    });

    test('shrinking counts never notify', () {
      final diff = diffOwnPosts(
        const {1: OwnPostStats(favourites: 8, comments: 3)},
        const {1: OwnPostStats(favourites: 5, comments: 1)},
      );
      expect(diff.activity, isEmpty);
    });

    test('stats round-trip', () {
      const stats = {7: OwnPostStats(favourites: 1, comments: 2)};
      expect(decodeOwnPostStats(encodeOwnPostStats(stats))[7]?.favourites, 1);
    });
  });

  group('shelf', () {
    test('fridays get a double shelf', () {
      // 2026-12-11 is a Friday; 2026-12-10 is a Thursday.
      expect(shelfSizeFor(DateTime(2026, 12, 11)), 40);
      expect(shelfSizeFor(DateTime(2026, 12, 10)), 20);
    });

    test('forgotten artists need history and distance', () {
      final now = DateTime(2026, 12, 11);
      final forgotten = forgottenArtists({
        'oldlove': [DateTime(2025), DateTime(2025, 2)],
        'current': [DateTime(2026, 12), DateTime(2026, 11)],
        'oneoff': [DateTime(2024)],
      }, now: now);
      expect(forgotten, ['oldlove']);
    });
  });

  group('OfflinePack', () {
    test('tracks size and membership, round-trips per identity', () {
      final pack = const OfflinePack().add(
        PackedPost(
          postId: 1,
          path: '1.jpg',
          size: 100,
          packedAt: DateTime(2026),
        ),
      );
      expect(pack.totalSize, 100);
      expect(pack.contains(1), isTrue);
      final store = storePackForIdentity('', 3, pack);
      expect(packForIdentity(store, 3).posts.single.postId, 1);
      expect(packForIdentity(store, 4).isEmpty, isTrue);
    });
  });
}
