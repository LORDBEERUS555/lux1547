import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

TastePost post(
  int id, {
  List<String> artists = const [],
  List<String> tags = const [],
  int favCount = 0,
}) => TastePost(
  id: id,
  artists: artists,
  generalTags: tags,
  rating: 'e',
  favCount: favCount,
  createdAt: DateTime(2026),
);

void main() {
  group('checkerStateOfTags', () {
    test('reads each state from its tags', () {
      expect(checkerStateOfTags(['flaccid', 'solo']), CheckerState.soft);
      expect(checkerStateOfTags(['partially_erect']), CheckerState.halfway);
      expect(checkerStateOfTags(['erection', 'solo']), CheckerState.hard);
      expect(checkerStateOfTags(['precum']), CheckerState.leaking);
      expect(checkerStateOfTags(['solo', 'smile']), isNull);
    });

    test('leaking outranks hard, specific tags outrank erection', () {
      expect(checkerStateOfTags(['erection', 'precum']), CheckerState.leaking);
      expect(
        checkerStateOfTags(['erection', 'partially_erect']),
        CheckerState.halfway,
      );
      expect(checkerStateOfTags(['erection', 'flaccid']), CheckerState.soft);
    });
  });

  group('parseCheckerReply', () {
    test('reads the shaped answer', () {
      final reading = parseCheckerReply(
        'STATE: leaking\n'
        'NOTE: Standing tall and already dripping.\n'
        'HEALTH: Skin looks a little dry.',
      );
      expect(reading, isNotNull);
      expect(reading!.state, CheckerState.leaking);
      expect(reading.note, 'Standing tall and already dripping.');
      expect(reading.healthNote, 'Skin looks a little dry.');
    });

    test('no health line means no health note', () {
      final reading = parseCheckerReply('STATE: soft\nNOTE: Resting.');
      expect(reading!.state, CheckerState.soft);
      expect(reading.healthNote, isNull);
    });

    test('unsure reads as no read', () {
      expect(
        parseCheckerReply('STATE: unsure\nNOTE: Too dark to tell.'),
        isNull,
      );
      expect(parseCheckerReply('I have no idea what this is.'), isNull);
    });

    test('a wandering answer still yields its state', () {
      final reading = parseCheckerReply(
        'That is a good and hard one, standing right up.',
      );
      expect(reading!.state, CheckerState.hard);
    });
  });

  group('dealCheckerLibrary', () {
    final favourites = [
      post(1, artists: ['favartist'], tags: ['flaccid']),
      post(2, tags: ['flaccid']),
      post(3, tags: ['erection']),
    ];
    final profile = TasteProfile.build(favourites);

    test('favourites come first, then fresh, no duplicates', () {
      final fresh = [
        post(4, artists: ['favartist'], tags: ['flaccid']),
        post(5, tags: ['flaccid']),
        post(2, tags: ['flaccid']),
      ];
      final dealt = dealCheckerLibrary(
        state: CheckerState.soft,
        favourites: favourites,
        fresh: fresh,
        profile: profile,
      );
      final ids = dealt.map((p) => p.id).toList();
      expect(ids.toSet(), {1, 2, 4, 5});
      expect(ids.indexOf(1), lessThan(ids.indexOf(4)));
      expect(ids.indexOf(2), lessThan(ids.indexOf(5)));
      // The favourite copy of post 2 wins; it is dealt once.
      expect(ids.where((id) => id == 2), hasLength(1));
    });

    test('widens into neighbour states when the exact state is thin', () {
      final dealt = dealCheckerLibrary(
        state: CheckerState.leaking,
        favourites: favourites,
        fresh: const [],
        profile: profile,
      );
      // No leaking posts anywhere; hard is leaking's neighbour,
      // so the one hard favourite is dealt rather than nothing.
      expect(dealt.map((p) => p.id), [3]);
    });

    test('caps the deal', () {
      final many = [
        for (var i = 100; i < 140; i++) post(i, tags: ['erection']),
      ];
      final dealt = dealCheckerLibrary(
        state: CheckerState.hard,
        favourites: many,
        fresh: const [],
        profile: profile,
      );
      expect(dealt, hasLength(24));
    });
  });

  group('CheckerHistory', () {
    test('round-trips and keeps newest first', () {
      var history = const CheckerHistory();
      history = history.add(
        CheckerCheck(at: DateTime(2026, 12, 13), state: CheckerState.soft),
      );
      history = history.add(
        CheckerCheck(
          at: DateTime(2026, 12, 14),
          state: CheckerState.leaking,
          note: 'Dripping.',
        ),
      );
      final decoded = CheckerHistory.decode(history.encode());
      expect(decoded.checks, hasLength(2));
      expect(decoded.checks.first.state, CheckerState.leaking);
      expect(decoded.checks.first.note, 'Dripping.');
      expect(decoded.checks.last.state, CheckerState.soft);
    });

    test('stores nothing but time, state and note', () {
      final encoded = const CheckerHistory()
          .add(
            CheckerCheck(
              at: DateTime(2026),
              state: CheckerState.hard,
              note: 'Up.',
            ),
          )
          .encode();
      final entries = jsonDecode(encoded) as List;
      final keys = (entries.single as Map).keys.toSet();
      expect(keys, {'at', 'state', 'note'});
    });

    test('caps at the history limit and survives junk', () {
      var history = const CheckerHistory();
      for (var i = 0; i < checkerMaxHistory + 5; i++) {
        history = history.add(
          CheckerCheck(at: DateTime(2026), state: CheckerState.soft),
        );
      }
      expect(history.checks, hasLength(checkerMaxHistory));
      expect(CheckerHistory.decode('not json').isEmpty, isTrue);
      expect(CheckerHistory.decode('').isEmpty, isTrue);
    });
  });

  group('v5.7 honesty', () {
    test('the persona makes the honest answer the FIRST answer', () {
      expect(arstarPersona, contains('first and only answer'));
      expect(arstarPersona, contains('give me a moment'));
      expect(arstarPersona, contains('cannot'));
    });

    test('the brief instruction names the forbidden stalls', () {
      expect(arstarHonestyInstruction, contains('FIRST'));
      expect(arstarHonestyInstruction, contains('let me look'));
      expect(arstarHonestyInstruction, contains('Penis Checker'));
      final brief = buildArstarBrief(
        memories: const ArstarMemories(),
        thread: const ArstarThread(),
        newMessage: 'can you look for Urethra with Xray please',
      );
      expect(brief, contains('HONESTY ABOUT WHAT YOU CAN DO'));
      expect(brief, contains('the first time, not after agreeing'));
    });

    test('the fact sheet knows the checker exists', () {
      expect(arstarAppFacts, contains('Penis Checker'));
      expect(arstarAppFacts, contains('deleted the moment'));
    });
  });

  group('v5.7 surface', () {
    test('the speed line names the one brain', () {
      final speed = ArstarSpeed(
        engine: 'qwen',
        tokensPerSecond: 43.6,
        timeToFirstTokenMs: 1400,
        tokens: 100,
        at: DateTime(2026, 12, 13),
      );
      expect(speed.describe(), contains('Qwen3-VL 4B'));
      expect(speed.describe(), contains('43.6 tok/s'));
      expect(speed.describe().toLowerCase(), isNot(contains('gemma')));
    });

    test("What's New keeps the v5.7.2, v5.7.1 and v5.7 entries", () {
      // Looked up by version, not position: newer releases add
      // entries on top without disturbing these.
      WhatsNewEntry byVersion(String version) =>
          whatsNewChangelog.firstWhere((e) => e.version == version);
      final entry = byVersion('21.3.10');
      final text = entry.points.join(' ');
      expect(text, contains('gentle way'));
      expect(text, contains('restarts it'));
      expect(text, contains('whole read'));
      expect(text, contains('log'));
      // The v5.7.1 entry it follows on from.
      final v571 = byVersion('21.3.9');
      final v571Text = v571.points.join(' ');
      expect(v571Text, contains('JPEG'));
      expect(v571Text, contains('PNG'));
      expect(v571Text, contains('shrunk'));
      // And the v5.7 entry behind that.
      final v57 = byVersion('21.3.8');
      final v57Text = v57.points.join(' ');
      expect(v57Text, contains('Penis Checker'));
      expect(v57Text, contains('Gemma is removed'));
      expect(v57Text, contains('never syncs'));
      expect(whatsNewCredits.join(' ').toLowerCase(), isNot(contains('gemma')));
    });
  });

  group('legacy Gemma cleanup', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('deletes the old model files and nothing else', () async {
      final root = await Directory.systemTemp.createTemp('lux_gemma_test');
      addTearDown(() => root.delete(recursive: true));
      final nested = Directory('${root.path}/models')..createSync();
      File('${nested.path}/gemma-3n-E2B-it-int4.task').writeAsBytesSync([1]);
      File('${root.path}/gemma-3n-E2B-it-int4.litertlm').writeAsBytesSync([2]);
      final keeper = File('${root.path}/arstar_qwen_model.gguf')
        ..writeAsBytesSync([3]);

      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getApplicationSupportDirectory' ||
                call.method == 'getApplicationDocumentsDirectory') {
              return root.path;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final service = ArstarService(settings: Settings(prefs));
      final deleted = await service.cleanupLegacyGemma();
      expect(deleted, 2);
      expect(nested.listSync(), isEmpty);
      expect(keeper.existsSync(), isTrue);
    });
  });

  group('checker history never syncs', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('a full sync leaves the checker history out of the payload', () async {
      final drive = _FakeTransport();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      Settings.migrate(prefs);
      final settings = Settings(prefs);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await IdentityRepository(
        db,
      ).add(const IdentityRequest(host: 'e621.net', username: 'mal'));
      final service = LuxSyncService(
        auth: _FakeAuth(),
        transport: () async => drive,
      );
      addTearDown(service.dispose);
      await service.attach(settings: settings, database: db);

      settings.arstarCheckerHistory.value = const CheckerHistory()
          .add(
            CheckerCheck(
              at: DateTime(2026, 12, 13),
              state: CheckerState.leaking,
              note: 'canary-note-12345',
            ),
          )
          .encode();
      settings.tileSize.value = 333;

      await service.syncNow();
      expect(service.status, SyncStatus.idle);
      expect(drive.stored, isNotNull);
      // The control key proves the payload is real and complete…
      expect(drive.stored, contains('tileSize'));
      // …and the checker history is nowhere in it: not its key,
      // not its contents.
      expect(drive.stored, isNot(contains('arstarCheckerHistory')));
      expect(drive.stored, isNot(contains('canary-note-12345')));
      expect(drive.stored, isNot(contains('leaking')));
    });
  });
}

class _FakeAuth implements SyncAuth {
  @override
  bool get configured => true;

  @override
  bool get signedIn => true;

  @override
  String? get email => 'mal@example.com';

  @override
  Future<bool> signIn() async => true;

  @override
  Future<void> signOut() async {}

  @override
  Future<http.Client?> client() async => null;
}

class _FakeTransport implements SyncTransport {
  String? stored;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String contents) async {
    stored = contents;
  }
}
