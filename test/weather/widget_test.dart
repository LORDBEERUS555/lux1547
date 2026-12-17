import 'dart:io';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../_support/harness.dart';

/// Fails every request immediately so the screen runs off its cached
/// report — the offline path — instead of a real fetch hanging in
/// the sandbox and leaving dart:io timers pending at test end.
class _OfflineHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw const SocketException('offline in tests');
}

void main() {
  setUpAll(() async {
    await initializeTestApp();
    HttpOverrides.global = _OfflineHttpOverrides();
  });

  late Settings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.getInstance();
    // Seed a cached report so the screen has real weather to show
    // even if the fetch cannot complete during the test.
    settings.weatherCache.value = WeatherReport(
      temperature: -4,
      code: 3,
      humidity: 80,
      windSpeed: 12,
      days: const [],
      fetchedAt: DateTime(2026, 12, 17, 9, 30),
    ).encode();
  });

  // Unmounting disposes the screen, which cancels its refresh and
  // sequence-reset timers before the framework's invariant check.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Future<void> show(WidgetTester tester, VoidCallback onUnlock) async {
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: settings,
        child: MaterialApp(home: WeatherScreen(onUnlock: onUnlock)),
      ),
    );
    await tester.pump();
  }

  // Tap a corner and let the screen settle.
  Future<void> tapCorner(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }

  // The guide is the one restless bird: exactly one CornerBird in
  // the flock carries the guide flag at any time.
  Finder guideBird() =>
      find.byWidgetPredicate((w) => w is CornerBird && w.guide);

  Offset guideCenter(WidgetTester tester) => tester.getCenter(guideBird());

  // The default test surface is 800x600; corners sit inside the
  // 104x104 tap zones.
  const topLeft = Offset(24, 24);
  const topRight = Offset(776, 24);
  const bottomRight = Offset(776, 576);
  const bottomLeft = Offset(24, 576);

  testWidgets('a flock of birds perches at all four corners', (tester) async {
    await show(tester, () {});

    // Four corner birds plus two decoys elsewhere in the scene.
    expect(find.byType(CornerBird), findsNWidgets(6));

    final centers = tester
        .widgetList<CornerBird>(find.byType(CornerBird))
        .map((bird) => tester.getCenter(find.byWidget(bird)))
        .toList();
    bool near(double dx, double dy) =>
        centers.any((c) => (c.dx - dx).abs() < 60 && (c.dy - dy).abs() < 60);
    expect(near(49, 49), isTrue, reason: 'a bird at the top-left corner');
    expect(near(751, 49), isTrue, reason: 'a bird at the top-right corner');
    expect(near(751, 551), isTrue, reason: 'a bird at the bottom-right');
    expect(near(49, 551), isTrue, reason: 'a bird at the bottom-left corner');

    // Let the screen's startup work run out before unmounting.
    await tester.pump(const Duration(seconds: 1));
    await unmount(tester);
  });

  testWidgets('exactly one bird is the guide, starting at the first corner', (
    tester,
  ) async {
    await show(tester, () {});

    expect(guideBird(), findsOneWidget);
    expect(guideCenter(tester).dx, lessThan(100));
    expect(guideCenter(tester).dy, lessThan(100));

    await tester.pump(const Duration(seconds: 1));
    await unmount(tester);
  });

  testWidgets('the hop moves to the next corner bird after a correct tap', (
    tester,
  ) async {
    await show(tester, () {});

    await tapCorner(tester, topLeft);

    expect(guideBird(), findsOneWidget);
    expect(guideCenter(tester).dx, greaterThan(700));
    expect(guideCenter(tester).dy, lessThan(100));

    await tapCorner(tester, topRight);

    expect(guideCenter(tester).dx, greaterThan(700));
    expect(guideCenter(tester).dy, greaterThan(500));

    await unmount(tester);
  });

  testWidgets('tapping the four corners in order unlocks', (tester) async {
    var unlocked = false;
    await show(tester, () => unlocked = true);

    await tapCorner(tester, topLeft);
    await tapCorner(tester, topRight);
    await tapCorner(tester, bottomRight);
    expect(unlocked, isFalse);
    await tapCorner(tester, bottomLeft);

    expect(unlocked, isTrue);

    await unmount(tester);
  });

  testWidgets('a wrong corner sends the guide back to the first corner', (
    tester,
  ) async {
    var unlocked = false;
    await show(tester, () => unlocked = true);

    await tapCorner(tester, topLeft);
    // Bottom-right is not next; the sequence silently resets.
    await tapCorner(tester, bottomRight);

    expect(guideBird(), findsOneWidget);
    expect(guideCenter(tester).dx, lessThan(100));
    expect(guideCenter(tester).dy, lessThan(100));

    // And the full sequence is needed again from the top.
    await tester.tapAt(topRight);
    await tester.tapAt(bottomRight);
    await tester.tapAt(bottomLeft);
    expect(unlocked, isFalse);
    await tester.tapAt(topLeft);
    await tester.tapAt(topRight);
    await tester.tapAt(bottomRight);
    await tester.tapAt(bottomLeft);
    expect(unlocked, isTrue);

    await unmount(tester);
  });

  testWidgets('an abandoned sequence resets the guide after a pause', (
    tester,
  ) async {
    await show(tester, () {});

    await tapCorner(tester, topLeft);
    expect(guideCenter(tester).dx, greaterThan(700));

    // Leave it half-finished for longer than the forgive window.
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(guideBird(), findsOneWidget);
    expect(guideCenter(tester).dx, lessThan(100));
    expect(guideCenter(tester).dy, lessThan(100));

    await unmount(tester);
  });
}
