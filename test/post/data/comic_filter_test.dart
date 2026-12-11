import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/fake_e621.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  late FakeE621 fake;
  late Client client;
  late AppDatabase sqlite;

  final Post pooled = samplePost(pools: const [10]);
  final Post tagged = samplePost(
    id: 2,
    tags: const {
      'general': ['comic'],
    },
  );
  final Post plain = samplePost(id: 3);

  setUpAll(() async {
    await initializeTestApp();
    sqlite = AppDatabase(NativeDatabase.memory());
  });

  tearDownAll(() => sqlite.close());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fake = await FakeE621.start();
    client = Client(
      identity: Identity(id: 1, host: fake.url, username: null, headers: null),
      traits: ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: sqlite,
      ),
    );
  });

  tearDown(() async {
    await fake.stop();
  });

  test('a post is a comic by pool membership or by tag', () {
    expect(pooled.isComic, isTrue);
    expect(tagged.isComic, isTrue);
    expect(plain.isComic, isFalse);
  });

  group('PostFilter comic modes', () {
    late ValueNotifier<ComicFilter> mode;
    late PostFilter filter;

    setUp(() {
      mode = ValueNotifier(ComicFilter.all);
      filter = PostFilter(client, comicFilter: mode);
    });

    tearDown(() {
      filter.dispose();
      mode.dispose();
    });

    test('everything passes in all mode', () {
      expect(filter.filter(pooled), isTrue);
      expect(filter.filter(tagged), isTrue);
      expect(filter.filter(plain), isTrue);
    });

    test('noComics hides pooled and tagged posts', () {
      mode.value = ComicFilter.noComics;
      expect(filter.filter(pooled), isFalse);
      expect(filter.filter(tagged), isFalse);
      expect(filter.filter(plain), isTrue);
    });

    test('comicsOnly keeps only comics', () {
      mode.value = ComicFilter.comicsOnly;
      expect(filter.filter(pooled), isTrue);
      expect(filter.filter(tagged), isTrue);
      expect(filter.filter(plain), isFalse);
    });

    test('a filter without the setting never filters comics', () {
      final PostFilter stock = PostFilter(client);
      addTearDown(stock.dispose);
      expect(stock.comicFilterMode, ComicFilter.all);
      expect(stock.filter(pooled), isTrue);
    });
  });
}
