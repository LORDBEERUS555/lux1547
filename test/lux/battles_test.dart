import 'dart:math';

import 'package:e1547/lux/data/battles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BattleBook', () {
    test('records wins and losses per post', () {
      final book = const BattleBook()
          .recordDuel(winner: 1, loser: 2)
          .recordDuel(winner: 1, loser: 3)
          .recordDuel(winner: 2, loser: 1);
      expect(book[1].wins, 2);
      expect(book[1].losses, 1);
      expect(book[2].wins, 1);
      expect(book[3].losses, 1);
      expect(book[99].games, 0);
    });

    test('a post cannot duel itself', () {
      final book = const BattleBook().recordDuel(winner: 1, loser: 1);
      expect(book.records, isEmpty);
    });

    test('top ranks by wins, then win rate', () {
      var book = const BattleBook();
      // Post 1: 3 wins, 0 losses. Post 2: 3 wins, 2 losses.
      // Post 3: 1 win.
      book = book
          .recordDuel(winner: 1, loser: 9)
          .recordDuel(winner: 1, loser: 9)
          .recordDuel(winner: 1, loser: 9)
          .recordDuel(winner: 2, loser: 9)
          .recordDuel(winner: 2, loser: 9)
          .recordDuel(winner: 2, loser: 9)
          .recordDuel(winner: 9, loser: 2)
          .recordDuel(winner: 9, loser: 2)
          .recordDuel(winner: 3, loser: 9);
      // Post 9 quietly collects 2 wins of its own, so it takes
      // third place ahead of post 3's single win.
      final top = book.top(4);
      expect(top.map((e) => e.key).toList(), [1, 2, 9, 3]);
    });

    test('round-trips through its encoding', () {
      final book = const BattleBook()
          .recordDuel(winner: 5, loser: 6)
          .recordDuel(winner: 6, loser: 5);
      final decoded = BattleBook.decode(book.encode());
      expect(decoded[5].wins, 1);
      expect(decoded[5].losses, 1);
      expect(decoded[6].wins, 1);
    });
  });

  group('Tournament', () {
    test('bracket size is the largest power of two available', () {
      final tournament = Tournament.start(
        List.generate(40, (i) => i + 1),
        random: Random(1),
      );
      expect(tournament.currentRound.length, 32);
      expect(tournament.matchesInRound, 16);
    });

    test('a small field still brackets', () {
      final tournament = Tournament.start([1, 2, 3], random: Random(1));
      expect(tournament.currentRound.length, 2);
      expect(tournament.currentMatch, isNotNull);
    });

    test('winners advance and a champion is crowned', () {
      var tournament = Tournament.start([1, 2, 3, 4], random: Random(4));
      final first = tournament.currentMatch!;
      tournament = tournament.advance(first.a);
      final second = tournament.currentMatch!;
      tournament = tournament.advance(second.b);
      expect(tournament.roundNumber, 2);
      final finalMatch = tournament.currentMatch!;
      expect({finalMatch.a, finalMatch.b}, {first.a, second.b});
      tournament = tournament.advance(finalMatch.a);
      expect(tournament.isComplete, isTrue);
      expect(tournament.champion, finalMatch.a);
      expect(tournament.currentMatch, isNull);
    });

    test('advancing with a non-contestant is a no-op', () {
      final tournament = Tournament.start([1, 2, 3, 4], random: Random(4));
      expect(identical(tournament.advance(999), tournament), isTrue);
    });

    test('round-trips through its encoding mid-tournament', () {
      var tournament = Tournament.start(
        List.generate(8, (i) => i + 1),
        random: Random(2),
      );
      tournament = tournament.advance(tournament.currentMatch!.a);
      final decoded = Tournament.decode(tournament.encode());
      expect(decoded.rounds, tournament.rounds);
      expect(decoded.winners, tournament.winners);
      expect(decoded.cursor, tournament.cursor);
      expect(decoded.currentMatch, tournament.currentMatch);
    });
  });

  group('isBattleEligible', () {
    test('still-image posts can battle', () {
      expect(
        isBattleEligible(
          ext: 'jpg',
          sample: 'https://x/sample.jpg',
          preview: 'https://x/preview.jpg',
          file: 'https://x/file.jpg',
        ),
        isTrue,
      );
      expect(
        isBattleEligible(
          ext: 'GIF',
          sample: null,
          preview: 'https://x/preview.jpg',
          file: 'https://x/file.gif',
        ),
        isTrue,
      );
    });

    test('video and Flash posts are kept out — they hit a wall', () {
      for (final ext in ['webm', 'mp4', 'swf']) {
        expect(
          isBattleEligible(
            ext: ext,
            sample: 'https://x/sample.$ext',
            preview: 'https://x/preview.jpg',
            file: 'https://x/file.$ext',
          ),
          isFalse,
          reason: ext,
        );
      }
    });

    test('a post with nothing to show cannot battle', () {
      expect(
        isBattleEligible(ext: 'jpg', sample: null, preview: null, file: null),
        isFalse,
      );
    });
  });
}
