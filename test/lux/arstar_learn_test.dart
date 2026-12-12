import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/lux/data/arstar_learn.dart';
import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5.1: the behavioural learning pass — candidates from
/// favourites, and the reconciliation rules (refresh, expire,
/// suppression, user-edited pinning). The model is not involved:
/// learning is exact counting in the app's memory layer.
void main() {
  TastePost post(
    int id, {
    List<String> artists = const [],
    List<String> general = const [],
    List<String> characters = const [],
    String rating = 's',
  }) => TastePost(
    id: id,
    artists: artists,
    generalTags: general,
    characterTags: characters,
    rating: rating,
    createdAt: DateTime(2026),
  );

  final now = DateTime(2026, 12, 11);

  group('tasteSummaryText', () {
    test('summarises artists, tags, characters and rating mix', () {
      final favourites = [
        post(
          1,
          artists: ['alpha'],
          general: ['fox'],
          characters: ['ram'],
          rating: 'e',
        ),
        post(
          2,
          artists: ['alpha'],
          general: ['fox'],
          characters: ['ram'],
          rating: 'e',
        ),
        post(3, artists: ['beta'], general: ['wolf']),
        post(4, artists: ['alpha'], general: ['night'], rating: 'e'),
      ];
      final summary = tasteSummaryText(favourites)!;
      expect(summary, contains('4 favourites'));
      expect(summary, contains('alpha (3)'));
      expect(summary, contains('fox'));
      expect(summary, contains('ram'));
      expect(summary, contains('Mostly explicit posts (75%)'));
    });

    test('no favourites, no summary', () {
      expect(tasteSummaryText(const []), isNull);
    });
  });

  group('learnCandidates', () {
    test('a new artist in the recent batch is learned', () {
      // Favourites arrive newest-first: 75 recent, then older.
      final favourites = <TastePost>[
        for (int i = 0; i < 4; i++) post(100 + i, artists: ['newcomer']),
        for (int i = 0; i < 71; i++) post(200 + i, artists: ['oldtimer']),
        for (int i = 0; i < 10; i++) post(300 + i, artists: ['oldtimer']),
      ];
      final candidates = learnCandidates(
        favourites: favourites,
        quiet: const [],
        now: now,
      );
      final keys = candidates.map((c) => c.key).toList();
      expect(keys, contains('new_artist:newcomer'));
      expect(keys, isNot(contains('new_artist:oldtimer')));
    });

    test('a fading tag is learned, a current one is not', () {
      final favourites = <TastePost>[
        for (int i = 0; i < 75; i++) post(100 + i, general: ['current']),
        for (int i = 0; i < 6; i++) post(300 + i, general: ['retro']),
        for (int i = 0; i < 6; i++) post(400 + i, general: ['current']),
      ];
      final candidates = learnCandidates(
        favourites: favourites,
        quiet: const [],
        now: now,
      );
      final keys = candidates.map((c) => c.key).toList();
      expect(keys, contains('fading_tag:retro'));
      expect(keys, isNot(contains('fading_tag:current')));
    });

    test('quiet artists are learned with their silence in days', () {
      final candidates = learnCandidates(
        favourites: [
          post(1, artists: ['alpha']),
        ],
        quiet: [
          QuietArtist(
            artist: 'alpha',
            favourites: 5,
            lastPostAt: DateTime(2026, 9, 12),
          ),
        ],
        now: now,
      );
      final quietLine = candidates.singleWhere(
        (c) => c.key == 'quiet_artist:alpha',
      );
      expect(quietLine.text, contains('90 days'));
      expect(quietLine.text, contains('5 favourites'));
    });

    test('empty favourites yield no candidates', () {
      expect(
        learnCandidates(favourites: const [], quiet: const [], now: now),
        isEmpty,
      );
    });
  });

  group('applyLearned', () {
    ArstarMemories storeWith(List<ArstarMemoryLine> lines) =>
        ArstarMemories(lines: lines);

    ArstarMemoryLine learnedLine(
      String key,
      String text, {
      bool edited = false,
    }) => ArstarMemoryLine(
      id: 'id-$key',
      text: text,
      at: now,
      source: ArstarMemorySource.learned,
      key: key,
      edited: edited,
    );

    test('adds new candidates as learned lines', () {
      final result = applyLearned(
        current: const ArstarMemories(),
        candidates: const [
          LearnedCandidate(key: 'new_artist:x', text: 'X is new'),
        ],
        suppressedKeys: const {},
        now: now,
      );
      expect(result.lines, hasLength(1));
      expect(result.lines.single.isLearned, isTrue);
      expect(result.lines.single.key, 'new_artist:x');
    });

    test('refreshes a changed fact, keeps an unchanged one', () {
      final current = storeWith([
        learnedLine('taste_summary', 'old taste'),
        learnedLine('quiet_artist:a', 'a is quiet'),
      ]);
      final result = applyLearned(
        current: current,
        candidates: const [
          LearnedCandidate(key: 'taste_summary', text: 'new taste'),
          LearnedCandidate(key: 'quiet_artist:a', text: 'a is quiet'),
        ],
        suppressedKeys: const {},
        now: now,
      );
      expect(result.lines, hasLength(2));
      expect(
        result.lines.firstWhere((l) => l.key == 'taste_summary').text,
        'new taste',
      );
    });

    test('a fact that stopped being true is removed', () {
      final current = storeWith([learnedLine('quiet_artist:a', 'a is quiet')]);
      final result = applyLearned(
        current: current,
        candidates: const [],
        suppressedKeys: const {},
        now: now,
      );
      expect(result.lines, isEmpty);
    });

    test('a suppressed key is never re-learned', () {
      final result = applyLearned(
        current: const ArstarMemories(),
        candidates: const [
          LearnedCandidate(key: 'new_artist:x', text: 'X is new'),
        ],
        suppressedKeys: const {'new_artist:x'},
        now: now,
      );
      expect(result.lines, isEmpty);
    });

    test('a user-edited learned line is pinned, never reconciled', () {
      final current = storeWith([
        learnedLine('taste_summary', 'my own wording', edited: true),
      ]);
      final result = applyLearned(
        current: current,
        candidates: const [], // the fact "expired" — pinned wins
        suppressedKeys: const {},
        now: now,
      );
      expect(result.lines.single.text, 'my own wording');
    });

    test('the user\'s own lines and Arstar\'s are never touched', () {
      final current = storeWith([
        ArstarMemoryLine(id: 'u1', text: 'mine', at: now),
        ArstarMemoryLine(
          id: 'a1',
          text: 'suggested',
          at: now,
          source: ArstarMemorySource.arstar,
        ),
      ]);
      final result = applyLearned(
        current: current,
        candidates: const [],
        suppressedKeys: const {},
        now: now,
      );
      expect(result.lines, hasLength(2));
    });
  });

  group('suppression store', () {
    test('round-trips through JSON', () {
      final keys = {'new_artist:x', 'fading_tag:y'};
      expect(decodeSuppressedKeys(encodeSuppressedKeys(keys)), keys);
      expect(decodeSuppressedKeys(''), isEmpty);
      expect(decodeSuppressedKeys('{broken'), isEmpty);
    });
  });
}
