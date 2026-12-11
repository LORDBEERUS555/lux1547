import 'dart:convert';

/// Lux1547 v4: the streak flame. Snapchat-style: opening the app on
/// a day keeps the flame lit for that day. The count is the number
/// of consecutive days the app was opened — time spent inside the
/// app never inflates it. Missing a whole day extinguishes the
/// flame; the next open relights it at day 1.
class StreakState {
  const StreakState({this.count = 0, this.lastDay});

  factory StreakState.decode(String source) {
    if (source.isEmpty) return const StreakState();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const StreakState();
    }
    if (decoded is! Map<String, dynamic>) return const StreakState();
    return StreakState(
      count: decoded['count'] is int ? decoded['count'] as int : 0,
      lastDay: decoded['lastDay'] is String
          ? DateTime.tryParse(decoded['lastDay'] as String)
          : null,
    );
  }

  /// Consecutive days opened, including the most recent open day.
  final int count;

  /// The calendar day of the most recent counted open (local time,
  /// time-of-day stripped).
  final DateTime? lastDay;

  static DateTime dayOf(DateTime moment) =>
      DateTime(moment.year, moment.month, moment.day);

  /// Whether the flame is lit at [now]: it was counted today or
  /// yesterday (yesterday still counts until today ends unopened).
  bool isLit(DateTime now) {
    final DateTime? last = lastDay;
    if (last == null || count <= 0) return false;
    final int gap = dayOf(now).difference(last).inDays;
    return gap <= 1;
  }

  /// Records an app open at [now] and returns the new state. Opening
  /// again on the same day changes nothing.
  StreakState touch(DateTime now) {
    final DateTime today = dayOf(now);
    final DateTime? last = lastDay;
    if (last == null) return StreakState(count: 1, lastDay: today);
    final int gap = today.difference(last).inDays;
    return switch (gap) {
      0 => this,
      1 => StreakState(count: count + 1, lastDay: today),
      _ => StreakState(count: 1, lastDay: today),
    };
  }

  String encode() =>
      jsonEncode({'count': count, 'lastDay': lastDay?.toIso8601String()});
}
