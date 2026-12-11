import 'package:e1547/lux/data/bundles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TagBundles', () {
    test('adds and replaces by name, case-insensitively', () {
      final bundles = const TagBundles()
          .add(const TagBundle(name: 'Good stuff', tags: 'wolf solo'))
          .add(const TagBundle(name: 'good stuff', tags: 'fox solo'));
      expect(bundles.bundles, hasLength(1));
      expect(bundles.bundles.single.tags, 'fox solo');
    });

    test('removes by name', () {
      final bundles = const TagBundles()
          .add(const TagBundle(name: 'A', tags: 'a'))
          .add(const TagBundle(name: 'B', tags: 'b'))
          .remove('a');
      expect(bundles.bundles.map((e) => e.name), ['B']);
    });

    test('round-trips through its encoding', () {
      final bundles = const TagBundles().add(
        const TagBundle(name: 'Refs', tags: 'raccoon reference'),
      );
      final decoded = TagBundles.decode(bundles.encode());
      expect(decoded.bundles.single.name, 'Refs');
      expect(decoded.bundles.single.query, 'raccoon reference');
    });

    test('empty and broken bundles are dropped on decode', () {
      final decoded = TagBundles.decode(
        '[{"name":"","tags":"x"},{"name":"Y","tags":" "},{"name":"Z","tags":"z"}]',
      );
      expect(decoded.bundles.map((e) => e.name), ['Z']);
    });
  });

  group('per-identity store', () {
    test('identities keep separate bundles', () {
      var store = storeBundlesForIdentity(
        '',
        1,
        const TagBundles().add(const TagBundle(name: 'One', tags: 'a')),
      );
      store = storeBundlesForIdentity(
        store,
        2,
        const TagBundles().add(const TagBundle(name: 'Two', tags: 'b')),
      );
      expect(bundlesForIdentity(store, 1).bundles.single.name, 'One');
      expect(bundlesForIdentity(store, 2).bundles.single.name, 'Two');
      expect(bundlesForIdentity(store, 3).isEmpty, isTrue);
    });
  });
}
