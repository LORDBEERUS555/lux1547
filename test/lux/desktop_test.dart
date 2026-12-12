import 'package:e1547/app/data/initialize.dart';
import 'package:e1547/app/data/theme.dart';
import 'package:e1547/lux/widget/post_menu.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5.4: the desktop polish package. The Windows build
/// should feel like a desktop app: right-click menus on post
/// tiles, a visible scrollbar, and a window that reopens where
/// it was left — while phone behaviour stays untouched. These
/// tests pin the pieces that can be pinned without a real
/// window: the context menu opens on secondary tap only on
/// desktop platforms, the standard tile actions match the post
/// page's, the scrollbar appears only on desktop platforms,
/// and the window-bounds codec round-trips and rejects junk.
void main() {
  Post fakePost({String? file, bool isFavorited = false}) => Post(
    id: 42,
    file: file,
    sample: null,
    preview: null,
    width: 100,
    height: 100,
    ext: 'jpg',
    size: 1000,
    variants: null,
    tags: const {},
    uploaderId: 1,
    uploaderName: 'tester',
    createdAt: DateTime.utc(2026),
    updatedAt: null,
    score: 10,
    vote: null,
    isDeleted: false,
    rating: Rating.s,
    favCount: 3,
    isFavorited: isFavorited,
    commentCount: 0,
    description: '',
    sources: const [],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );

  group('LuxTileContextMenu', () {
    Future<void> pumpMenu(
      WidgetTester tester,
      TargetPlatform platform, {
      required void Function() onOpen,
    }) async {
      // Reset at the end of each test body: addTearDown runs
      // after the binding's invariant check and would trip it.
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LuxTileContextMenu(
              actions: [
                LuxMenuAction(
                  icon: Icons.open_in_full,
                  label: 'Open post',
                  onPressed: onOpen,
                ),
              ],
              child: const ColoredBox(
                key: Key('tile'),
                color: Colors.blue,
                child: SizedBox(width: 120, height: 120),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('right-click opens the menu on desktop, tap runs it', (
      tester,
    ) async {
      var opened = false;
      await pumpMenu(
        tester,
        TargetPlatform.windows,
        onOpen: () => opened = true,
      );

      await tester.tap(
        find.byKey(const Key('tile')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Open post'), findsOneWidget);

      await tester.tap(find.text('Open post'));
      await tester.pumpAndSettle();
      expect(opened, isTrue);
      expect(find.text('Open post'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('no menu on touch platforms', (tester) async {
      var opened = false;
      await pumpMenu(
        tester,
        TargetPlatform.android,
        onOpen: () => opened = true,
      );

      await tester.tap(
        find.byKey(const Key('tile')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Open post'), findsNothing);
      expect(opened, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('postTileActions mirrors the post page', () {
    Future<List<LuxMenuAction>> actionsFor(
      WidgetTester tester,
      Post post,
    ) async {
      late List<LuxMenuAction> result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = postTileActions(context, post);
              return const SizedBox();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('full set for a post with a file', (tester) async {
      final actions = await actionsFor(
        tester,
        fakePost(file: 'https://example.com/file.jpg'),
      );
      expect(actions.map((a) => a.label), [
        'Open post',
        'Favourite',
        'Download',
        'Open in browser',
      ]);
    });

    testWidgets('no download without a file, unfavourite when faved', (
      tester,
    ) async {
      final actions = await actionsFor(tester, fakePost(isFavorited: true));
      expect(actions.map((a) => a.label), [
        'Open post',
        'Unfavourite',
        'Open in browser',
      ]);
    });
  });

  group('LuxScrollBehaviour', () {
    // ScrollBehavior.getPlatform reads defaultTargetPlatform,
    // which the test binding pins to android — so each case sets
    // the override instead of a theme platform.
    Future<void> pumpFeed(WidgetTester tester, TargetPlatform platform) {
      // Reset at the end of each test body: addTearDown runs
      // after the binding's invariant check and would trip it.
      debugDefaultTargetPlatformOverride = platform;
      return tester.pumpWidget(
        MaterialApp(
          scrollBehavior: LuxScrollBehaviour(),
          home: Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < 100; i++)
                  SizedBox(height: 50, child: Text('row $i')),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('desktop feeds get a scrollbar', (tester) async {
      await pumpFeed(tester, TargetPlatform.windows);
      expect(find.bySubtype<Scrollbar>(), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('touch feeds do not', (tester) async {
      await pumpFeed(tester, TargetPlatform.android);
      expect(find.bySubtype<Scrollbar>(), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('window bounds codec', () {
    test('round-trips a rect', () {
      const rect = Rect.fromLTWH(120, 80, 1440, 900);
      expect(luxWindowBoundsFromString(luxWindowBoundsToString(rect)), rect);
    });

    test('rejects missing and corrupt values', () {
      expect(luxWindowBoundsFromString(null), isNull);
      expect(luxWindowBoundsFromString(''), isNull);
      expect(luxWindowBoundsFromString('a,b,c,d'), isNull);
      expect(luxWindowBoundsFromString('1,2,3'), isNull);
    });

    test('rejects insane sizes and positions', () {
      // Too small to be a usable window.
      expect(luxWindowBoundsFromString('0,0,100,100'), isNull);
      // A rect parked far off any plausible monitor.
      expect(luxWindowBoundsFromString('99999,0,1280,720'), isNull);
      expect(luxWindowBoundsFromString('0,0,99999,720'), isNull);
    });

    test('accepts the runner default and negative multi-monitor spots', () {
      expect(
        luxWindowBoundsFromString('0,0,1280,720'),
        const Rect.fromLTWH(0, 0, 1280, 720),
      );
      expect(
        luxWindowBoundsFromString('-1280,0,1280,720'),
        const Rect.fromLTWH(-1280, 0, 1280, 720),
      );
    });
  });
}
