import 'dart:convert';

import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:e1547/lux/data/sync.dart';
import 'package:flutter_test/flutter_test.dart';

SyncEntry entry(String value, int at, {bool deleted = false}) =>
    SyncEntry(value: value, updatedAt: at, deleted: deleted);

SyncPayload payload({
  String device = 'dev',
  int at = 0,
  Map<String, SyncEntry> values = const {},
  Map<String, SyncEntry> follows = const {},
}) => SyncPayload(
  deviceId: device,
  generatedAt: at,
  values: values,
  follows: follows,
);

void main() {
  group('payload codec', () {
    test('round-trips values, follows and tombstones', () {
      final source = payload(
        device: 'phone',
        at: 42,
        values: {'theme': entry('luxPurple', 7)},
        follows: {'k': entry('{"tags":"a"}', 9, deleted: true)},
      );
      final decoded = SyncPayload.decode(source.encode());
      expect(decoded.deviceId, 'phone');
      expect(decoded.generatedAt, 42);
      expect(decoded.values['theme']!.value, 'luxPurple');
      expect(decoded.values['theme']!.updatedAt, 7);
      expect(decoded.follows['k']!.deleted, isTrue);
    });

    test('garbage decodes to an empty payload', () {
      expect(SyncPayload.decode('not json').isEmpty, isTrue);
      expect(SyncPayload.decode('').isEmpty, isTrue);
    });
  });

  group('plain value merge', () {
    test('a change on one side wins', () {
      final base = payload(values: {'tileSize': entry('200', 1)});
      final local = payload(values: {'tileSize': entry('300', 5)});
      final remote = payload(values: {'tileSize': entry('200', 1)});
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      expect(merged.values['tileSize']!.value, '300');
    });

    test('both sides changed: the newer stamp wins', () {
      final base = payload(values: {'tileSize': entry('200', 1)});
      final local = payload(values: {'tileSize': entry('300', 5)});
      final remote = payload(values: {'tileSize': entry('400', 8)});
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      expect(merged.values['tileSize']!.value, '400');
    });

    test('a key only the other side has is adopted', () {
      final merged = mergeSyncPayloads(
        local: payload(),
        remote: payload(values: {'engine': entry('rule34', 3)}),
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      expect(merged.values['engine']!.value, 'rule34');
    });
  });

  group('shelf merge', () {
    test('unions identities and ids, losing nothing', () {
      final local = payload(
        values: {'remiShelf': entry('{"e621.net|mal":[1,2]}', 5)},
      );
      final remote = payload(
        values: {'remiShelf': entry('{"e621.net|mal":[2,3],"raw:-34":[9]}', 6)},
      );
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      final shelf = jsonDecode(merged.values['remiShelf']!.value);
      expect(shelf['e621.net|mal'], [1, 2, 3]);
      expect(shelf['raw:-34'], [9]);
    });
  });

  group('rule34 favourites merge', () {
    test('unions ids from both sides', () {
      final merged = mergeSyncPayloads(
        local: payload(values: {'r34Favourites': entry('[1,2]', 5)}),
        remote: payload(values: {'r34Favourites': entry('[2,3]', 6)}),
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      expect(jsonDecode(merged.values['r34Favourites']!.value), [1, 2, 3]);
    });
  });

  group('tag bundle merge', () {
    String bundles(List<List<String>> pairs) => jsonEncode({
      'e621.net|mal': jsonEncode([
        for (final pair in pairs) {'name': pair[0], 'tags': pair[1]},
      ]),
    });

    test('unions bundles and resolves edits to the newer side', () {
      final local = payload(
        values: {
          'tagBundles': entry(
            bundles([
              ['Faves', 'fav:mal'],
              ['Wolves', 'wolf'],
            ]),
            5,
          ),
        },
      );
      final remote = payload(
        values: {
          'tagBundles': entry(
            bundles([
              ['Faves', 'fav:mal rating:e'],
              ['Foxes', 'fox'],
            ]),
            9,
          ),
        },
      );
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      final store = jsonDecode(merged.values['tagBundles']!.value);
      final list = jsonDecode(store['e621.net|mal']) as List;
      final byName = {for (final b in list) b['name']: b['tags']};
      expect(byName.keys, containsAll(['Faves', 'Wolves', 'Foxes']));
      expect(byName['Faves'], 'fav:mal rating:e');
    });
  });

  group('arstar memory merge', () {
    ArstarMemoryLine line(String id, String text, {int day = 1}) =>
        ArstarMemoryLine(id: id, text: text, at: DateTime.utc(2026, 1, day));

    String store(List<ArstarMemoryLine> lines) =>
        ArstarMemories(lines: lines).encode();

    SyncPayload withMemories(String value, int at) =>
        payload(values: {'arstarMemories': entry(value, at)});

    test('lines added on either side all survive', () {
      final merged = mergeSyncPayloads(
        local: withMemories(store([line('a', 'one')]), 5),
        remote: withMemories(store([line('b', 'two')]), 6),
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      final lines = ArstarMemories.decode(
        merged.values['arstarMemories']!.value,
      );
      expect(lines.lines.map((e) => e.id), containsAll(['a', 'b']));
    });

    test('a line deleted on one side stays deleted', () {
      final base = withMemories(store([line('a', 'one'), line('b', 'two')]), 1);
      final local = withMemories(store([line('a', 'one')]), 5);
      final remote = withMemories(
        store([line('a', 'one'), line('b', 'two')]),
        1,
      );
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      final lines = ArstarMemories.decode(
        merged.values['arstarMemories']!.value,
      );
      expect(lines.lines.map((e) => e.id), ['a']);
    });

    test('an edit beats the other side deleting the old line', () {
      final base = withMemories(store([line('a', 'one')]), 1);
      final local = withMemories(store([line('a', 'one, edited')]), 5);
      final remote = withMemories(store([]), 6);
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      final lines = ArstarMemories.decode(
        merged.values['arstarMemories']!.value,
      );
      expect(lines.lines.single.text, 'one, edited');
    });
  });

  group('arstar thread merge', () {
    test('unions messages in time order without duplicates', () {
      ArstarChatMessage msg(String text, int minute, {bool user = true}) =>
          ArstarChatMessage(
            fromUser: user,
            text: text,
            at: DateTime.utc(2026, 1, 1, 0, minute),
          );
      final localThread = ArstarThread(
        summary: 'old',
        messages: [msg('hi', 1), msg('hello', 2, user: false)],
      );
      final remoteThread = ArstarThread(
        summary: 'newer',
        messages: [msg('hello', 2, user: false), msg('again', 3)],
      );
      final merged = mergeSyncPayloads(
        local: payload(
          values: {'arstarThread': entry(localThread.encode(), 5)},
        ),
        remote: payload(
          values: {'arstarThread': entry(remoteThread.encode(), 9)},
        ),
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      final thread = ArstarThread.decode(merged.values['arstarThread']!.value);
      expect(thread.messages.map((m) => m.text), ['hi', 'hello', 'again']);
      expect(thread.summary, 'newer');
    });
  });

  group('follow merge', () {
    const key = 'e621.net|mal|update|wolf';
    const value = '{"tags":"wolf","type":"update"}';

    test('a follow new on one side is adopted', () {
      final merged = mergeSyncPayloads(
        local: payload(follows: {key: entry(value, 5)}),
        remote: payload(),
        baseline: payload(),
        deviceId: 'dev',
        now: 10,
      );
      expect(merged.follows[key]!.deleted, isFalse);
    });

    test('an unsubscribe propagates as a tombstone', () {
      final base = payload(at: 1, follows: {key: entry(value, 1)});
      final local = payload(at: 9);
      final remote = payload(at: 2, follows: {key: entry(value, 1)});
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      expect(merged.follows[key]!.deleted, isTrue);
    });

    test('re-adding after an unsubscribe beats the tombstone', () {
      final base = payload(at: 1, follows: {key: entry(value, 1)});
      final local = payload(at: 9);
      final remote = payload(at: 2, follows: {key: entry(value, 1)});
      final first = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      expect(first.follows[key]!.deleted, isTrue);
      // The phone re-subscribes later, with a fresh stamp.
      final reAdded = payload(at: 20, follows: {key: entry(value, 20)});
      final second = mergeSyncPayloads(
        local: reAdded,
        remote: first,
        baseline: first,
        deviceId: 'dev',
        now: 30,
      );
      expect(second.follows[key]!.deleted, isFalse);
    });

    test('merging a merged payload again changes nothing', () {
      final base = payload(values: {'tileSize': entry('200', 1)});
      final local = payload(
        values: {'tileSize': entry('300', 5)},
        follows: {key: entry(value, 5)},
      );
      final remote = payload(values: {'tileSize': entry('200', 1)});
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: base,
        deviceId: 'dev',
        now: 10,
      );
      final again = mergeSyncPayloads(
        local: merged,
        remote: remote,
        baseline: merged,
        deviceId: 'dev',
        now: 11,
      );
      expect(again.values['tileSize']!.value, '300');
      expect(again.follows[key]!.deleted, isFalse);
    });
  });
}
