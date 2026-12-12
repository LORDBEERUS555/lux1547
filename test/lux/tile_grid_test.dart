import 'package:e1547/lux/widget/tile_grid.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

/// Lux1547 v5.4: the Lux post grids (Hidden gems, Today's shelf,
/// From Remi, the rule34 grids) hardcoded 2 columns and ignored
/// the Tile size setting. On a phone that looked fine; in a wide
/// desktop window it made ~950px tiles. The grids now share
/// LuxTileGrid, whose column count is the stock TileLayout math
/// over the tileSize setting. These tests pin the math and prove
/// the built grid actually follows the setting — including live,
/// when the setting changes under an already-built grid.
void main() {
  group('luxCrossAxisCount matches the stock TileLayout math', () {
    test('phone width keeps the familiar two columns', () {
      expect(luxCrossAxisCount(412, 180), 2);
      expect(luxCrossAxisCount(412, 200), 2);
    });

    test('desktop width fans out instead of blowing up tiles', () {
      expect(luxCrossAxisCount(1920, 180), 11);
      expect(luxCrossAxisCount(1920, 200), 10);
    });

    test('narrow widths never drop below one column', () {
      expect(luxCrossAxisCount(100, 400), 1);
      expect(luxCrossAxisCount(0, 200), 1);
    });
  });

  group('LuxTileGrid', () {
    late Settings settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = Settings(await SharedPreferences.getInstance());
    });

    Future<void> pumpGrid(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: MaterialApp(
            home: Scaffold(
              body: LuxTileGrid(
                itemCount: 30,
                itemBuilder: (context, index) =>
                    const SizedBox.expand(child: ColoredBox(color: Colors.red)),
              ),
            ),
          ),
        ),
      );
    }

    int columnCount(WidgetTester tester) {
      final GridView grid = tester.widget(find.byType(GridView));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      return delegate.crossAxisCount;
    }

    testWidgets('phone width lays out two columns', (tester) async {
      settings.tileSize.value = 180;
      await pumpGrid(tester, 412);
      expect(columnCount(tester), 2);
    });

    testWidgets('desktop width lays out many columns', (tester) async {
      settings.tileSize.value = 180;
      await pumpGrid(tester, 1920);
      expect(columnCount(tester), 11);
    });

    testWidgets('follows the setting when it changes', (tester) async {
      settings.tileSize.value = 180;
      await pumpGrid(tester, 1920);
      expect(columnCount(tester), 11);

      settings.tileSize.value = 400;
      await tester.pump();
      expect(columnCount(tester), 5);
    });
  });
}
