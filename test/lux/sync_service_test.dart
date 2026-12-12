import 'dart:convert';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:e1547/lux/data/sync_auth.dart';
import 'package:e1547/lux/data/sync_service.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class FakeAuth implements SyncAuth {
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

/// The shared "Drive file" both devices sync through.
class FakeTransport implements SyncTransport {
  String? stored;
  int writes = 0;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String contents) async {
    stored = contents;
    writes++;
  }
}

class Device {
  Device(this.settings, this.db, this.service, this.identityId);

  final Settings settings;
  final AppDatabase db;
  final LuxSyncService service;
  final int identityId;

  FollowRepository get follows => FollowRepository(database: db);
}

/// Builds one device with its own preferences store and its own
/// in-memory database. The mock preferences store is swapped
/// between devices; each device keeps reading through its own
/// already-loaded instance, like two real devices would.
Future<Device> makeDevice(FakeTransport drive) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  Settings.migrate(prefs);
  final settings = Settings(prefs);
  final db = AppDatabase(NativeDatabase.memory());
  final identity = await IdentityRepository(
    db,
  ).add(const IdentityRequest(host: 'e621.net', username: 'mal'));
  final service = LuxSyncService(
    auth: FakeAuth(),
    transport: () async => drive,
  );
  await service.attach(settings: settings, database: db);
  return Device(settings, db, service, identity.id);
}

ArstarMemoryLine line(String id, String text) =>
    ArstarMemoryLine(id: id, text: text, at: DateTime.utc(2026));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('two devices converge through one sync file', () async {
    final drive = FakeTransport();
    final phone = await makeDevice(drive);
    final devices = [phone];
    try {
      // The phone accumulates state.
      phone.settings.tileSize.value = 333;
      phone.settings.remiShelf.value = jsonEncode({
        '${phone.identityId}': [111, 222],
      });
      phone.settings.r34Favourites.value = '[5,6]';
      phone.settings.arstarMemories.value = ArstarMemories(
        lines: [line('a', 'likes wolves')],
      ).encode();
      await phone.follows.add(
        const FollowRequest(tags: 'wolf'),
        phone.identityId,
      );
      await phone.service.syncNow();
      expect(phone.service.status, SyncStatus.idle);
      expect(drive.stored, isNotNull);

      // The PC starts empty and pulls everything down.
      final pc = await makeDevice(drive);
      devices.add(pc);
      await pc.service.syncNow();
      expect(pc.service.status, SyncStatus.idle);
      expect(pc.settings.tileSize.value, 333);
      expect(pc.settings.r34Favourites.value, '[5,6]');
      final pcShelf = jsonDecode(pc.settings.remiShelf.value);
      expect(pcShelf['${pc.identityId}'], [111, 222]);
      expect((await pc.follows.all()).map((f) => f.tags), contains('wolf'));
      expect(
        ArstarMemories.decode(
          pc.settings.arstarMemories.value,
        ).lines.map((l) => l.id),
        ['a'],
      );

      // The PC changes a setting, deletes the memory line and
      // unsubscribes. All three must reach the phone.
      pc.settings.tileSize.value = 444;
      pc.settings.arstarMemories.value = const ArstarMemories().encode();
      final pcFollow = (await pc.follows.all()).single;
      await pc.follows.remove(pcFollow.id);
      await pc.service.syncNow();

      await phone.service.syncNow();
      expect(phone.settings.tileSize.value, 444);
      expect(
        ArstarMemories.decode(phone.settings.arstarMemories.value).lines,
        isEmpty,
      );
      expect(await phone.follows.all(), isEmpty);
      // The shelf is a union: sync never empties it.
      final phoneShelf = jsonDecode(phone.settings.remiShelf.value);
      expect(phoneShelf['${phone.identityId}'], [111, 222]);
    } finally {
      for (final device in devices) {
        device.service.dispose();
        await device.db.close();
      }
    }
  });

  test('sync without a transport reports signed out, never throws', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(prefs);
    final db = AppDatabase(NativeDatabase.memory());
    final service = LuxSyncService(
      auth: FakeAuth(),
      transport: () async => null,
    );
    try {
      await service.attach(settings: settings, database: db);
      await service.syncNow();
      expect(service.status, SyncStatus.signedOut);
    } finally {
      service.dispose();
      await db.close();
    }
  });
}
