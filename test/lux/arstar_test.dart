import 'package:e1547/lux/data/arstar.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5: Arstar's app-side brain is pure Dart on purpose —
/// the database does the exact work and the model only judges a
/// shortlist. These tests pin the exact work down.
void main() {
  TastePost post(
    int id, {
    List<String> artists = const [],
    List<String> general = const [],
    String rating = 's',
    int favCount = 0,
    DateTime? createdAt,
  }) => TastePost(
    id: id,
    artists: artists,
    generalTags: general,
    rating: rating,
    favCount: favCount,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
  );

  group('TasteProfile', () {
    test('counts artists, tags and ratings from favourites', () {
      final profile = TasteProfile.build([
        post(1, artists: ['alpha'], general: ['fox', 'red'], rating: 'e'),
        post(2, artists: ['alpha', 'beta'], general: ['fox']),
        post(3, artists: ['beta'], general: ['wolf'], rating: 'e'),
      ]);
      expect(profile.favouriteCount, 3);
      expect(profile.artistCounts, {'alpha': 2, 'beta': 2});
      expect(profile.tagCounts['fox'], 2);
      expect(profile.ratingCounts, {'e': 2, 's': 1});
      expect(profile.topArtists().first.key, 'alpha');
      expect(profile.describe(), contains('Favourites: 3'));
    });

    test('empty profile describes itself honestly', () {
      const profile = TasteProfile();
      expect(profile.isEmpty, isTrue);
      expect(profile.describe(), contains('no favourites'));
    });
  });

  group('shortlistByTaste', () {
    test('favourite artists outrank raw popularity', () {
      final profile = TasteProfile.build([
        post(1, artists: ['alpha'], general: ['fox']),
        post(2, artists: ['alpha'], general: ['fox']),
      ]);
      final byLovedArtist = post(10, artists: ['alpha']);
      final popular = post(11, artists: ['stranger'], favCount: 100000);
      final shortlist = shortlistByTaste([popular, byLovedArtist], profile);
      expect(shortlist.first.id, 10);
    });

    test('respects the cap', () {
      final profile = TasteProfile.build([
        post(1, general: ['fox']),
      ]);
      final candidates = [for (int i = 0; i < 30; i++) post(100 + i)];
      expect(shortlistByTaste(candidates, profile, cap: 5), hasLength(5));
    });
  });

  group('parseRanking', () {
    test('takes the model order and appends what it forgot', () {
      final ranked = parseRanking('7 — great\n3 — good\n99 — made up', [
        3,
        5,
        7,
      ]);
      expect(ranked, [7, 3, 5]);
    });
  });

  group('quietArtists', () {
    final now = DateTime(2026, 12, 11);

    test('flags loved artists whose newest post is old', () {
      final quiet = quietArtists(
        newestPostByArtist: {
          'alpha': DateTime(2026, 1, 1), // 344 days ago
          'beta': DateTime(2026, 12, 1), // recent
          'gamma': DateTime(2026, 1, 1), // old but barely favourited
        },
        favouritesByArtist: {'alpha': 5, 'beta': 4, 'gamma': 1},
        now: now,
      );
      expect(quiet.map((a) => a.artist), ['alpha']);
      expect(quiet.single.daysQuiet(now), 344);
    });

    test('an artist missing from the lookup is not called quiet', () {
      final quiet = quietArtists(
        newestPostByArtist: const {},
        favouritesByArtist: {'alpha': 9},
        now: now,
      );
      expect(quiet, isEmpty);
    });
  });

  group('blacklistCandidates', () {
    test('only much-viewed, never-favourited, not-yet-denied tags', () {
      final candidates = blacklistCandidates(
        viewedTagCounts: {'spammy': 20, 'rare': 3, 'loved': 30, 'denied': 15},
        favouritedTags: {'loved'},
        deniedTags: {'denied'},
      );
      expect(candidates, ['spammy']);
    });
  });

  group('bundles', () {
    test('seeds pair a top artist with their co-occurring tags', () {
      final favourites = [
        post(1, artists: ['alpha'], general: ['fox', 'red', 'night']),
        post(2, artists: ['alpha'], general: ['fox', 'red']),
        post(3, artists: ['alpha'], general: ['fox']),
      ];
      final seeds = bundleSeeds(favourites);
      expect(seeds, hasLength(1));
      expect(seeds.single.query, 'artist:alpha fox red night');
    });

    test('bundle names pair back up, with the artist as fallback', () {
      final seeds = [
        const BundleSeed(artist: 'alpha', tags: ['artist:alpha']),
        const BundleSeed(artist: 'beta', tags: ['artist:beta']),
      ];
      final names = parseBundleNames('alpha — Foxy Nights', seeds);
      expect(names['alpha'], 'Foxy Nights');
      expect(names['beta'], 'beta');
    });
  });

  group('download sort', () {
    test('plans moves only for known posts by known artists', () {
      final moves = planDownloadSort(
        files: [
          (name: 'alpha - 12.jpg', postId: 12),
          (name: 'mystery.jpg', postId: null),
          (name: '34.png', postId: 34),
          (name: '99.jpg', postId: 99),
        ],
        artistsByPost: {
          12: ['alpha'],
          34: ['beta_(artist)'],
        },
      );
      expect(moves, hasLength(2));
      // Moves come back sorted by file name: '34.png' first.
      expect(moves[0].artist, 'beta_artist');
      expect(moves[1].artist, 'alpha');
    });

    test('folder names are filesystem-safe', () {
      expect(artistFolderName('Some Artist!'), 'some_artist');
      expect(artistFolderName('***'), 'unknown_artist');
      expect(artistFolderName('ok_tag-1.5'), 'ok_tag-1.5');
    });
  });
}
