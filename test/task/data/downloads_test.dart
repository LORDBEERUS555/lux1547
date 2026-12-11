import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase sqlite;
  late TaskRepository repository;
  late int identity;
  late int otherIdentity;

  setUpAll(() async {
    sqlite = AppDatabase(NativeDatabase.memory());
    repository = TaskRepository(database: sqlite);
    final Identity first = await sqlite
        .into(sqlite.identitiesTable)
        .insertReturning(
          const IdentityCompanion(
            host: Value('https://e621.net'),
            username: Value('tester'),
          ),
        );
    identity = first.id;
    final Identity second = await sqlite
        .into(sqlite.identitiesTable)
        .insertReturning(
          const IdentityCompanion(
            host: Value('https://e926.net'),
            username: Value('tester'),
          ),
        );
    otherIdentity = second.id;
  });

  tearDownAll(() => sqlite.close());

  test('a post is not recorded before it downloads', () async {
    expect(await repository.downloadedAt(42, identity: identity), isNull);
    expect(await repository.downloadedAtFor([42], identity: identity), isEmpty);
  });

  test('recording a download makes it known, per identity', () async {
    await repository.recordDownload(42, identity);

    final DateTime? at = await repository.downloadedAt(42, identity: identity);
    expect(at, isNotNull);
    expect(
      DateTime.now().difference(at!).inMinutes,
      lessThan(1),
      reason: 'the recorded date should be about now',
    );

    expect(
      await repository.downloadedAtFor([42, 43], identity: identity),
      contains(42),
    );
    expect(
      (await repository.downloadedAtFor([42, 43], identity: identity)).keys,
      isNot(contains(43)),
    );

    // A different identity has its own downloads.
    expect(await repository.downloadedAt(42, identity: otherIdentity), isNull);
  });

  test('recording twice keeps one record', () async {
    await repository.recordDownload(42, identity);
    await repository.recordDownload(42, identity);
    final rows = await (sqlite.select(
      sqlite.downloadsTable,
    )..where((tbl) => tbl.postId.equals(42))).get();
    expect(rows, hasLength(1));
  });

  test('the record can be watched', () async {
    await repository.recordDownload(77, identity);
    expect(
      await repository.watchDownloadedAt(77, identity: identity).first,
      isNotNull,
    );
    expect(
      await repository.watchDownloadedAt(78, identity: identity).first,
      isNull,
    );
  });
}
