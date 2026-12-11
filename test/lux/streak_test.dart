import 'package:e1547/lux/data/streak.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StreakState', () {
    final monday = DateTime(2026, 12, 7, 9, 30);
    final tuesday = DateTime(2026, 12, 8, 22, 5);
    final wednesday = DateTime(2026, 12, 9, 0, 15);
    final friday = DateTime(2026, 12, 11, 12);

    test('first open lights the flame at day 1', () {
      final state = const StreakState().touch(monday);
      expect(state.count, 1);
      expect(state.lastDay, DateTime(2026, 12, 7));
      expect(state.isLit(monday), isTrue);
    });

    test('opening again the same day changes nothing', () {
      final state = const StreakState()
          .touch(monday)
          .touch(DateTime(2026, 12, 7, 23, 59));
      expect(state.count, 1);
    });

    test('consecutive days climb', () {
      final state = const StreakState()
          .touch(monday)
          .touch(tuesday)
          .touch(wednesday);
      expect(state.count, 3);
      expect(state.isLit(wednesday), isTrue);
    });

    test('the flame survives into the day after the last open', () {
      final state = const StreakState().touch(monday).touch(tuesday);
      expect(state.isLit(wednesday), isTrue);
    });

    test('a missed day puts the flame out', () {
      final state = const StreakState().touch(monday).touch(tuesday);
      expect(state.isLit(friday), isFalse);
    });

    test('relighting after a missed day restarts at 1', () {
      final state = const StreakState()
          .touch(monday)
          .touch(tuesday)
          .touch(friday);
      expect(state.count, 1);
      expect(state.lastDay, DateTime(2026, 12, 11));
    });

    test('round-trips through its encoding', () {
      final state = const StreakState().touch(monday).touch(tuesday);
      final decoded = StreakState.decode(state.encode());
      expect(decoded.count, state.count);
      expect(decoded.lastDay, state.lastDay);
    });

    test('garbage decodes to an unlit streak', () {
      final decoded = StreakState.decode('not json');
      expect(decoded.count, 0);
      expect(decoded.isLit(monday), isFalse);
    });
  });
}
