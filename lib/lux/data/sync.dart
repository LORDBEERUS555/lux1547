import 'dart:convert';
import 'dart:math' as math;

import 'package:e1547/lux/data/arstar_learn.dart';
import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:e1547/lux/data/bundles.dart';

/// Lux1547 v5.5: Lux Sync — the pure merge engine.
///
/// Two devices (phone + PC) each hold a [SyncPayload]: a set of
/// settings values and a set of follows (subscriptions), every
/// entry stamped with the time it last changed. A third payload,
/// the baseline, remembers the last state both sides agreed on.
/// [mergeSyncPayloads] folds the three together:
///
/// - A value only one side changed wins (three-way merge).
/// - A value both sides changed goes to the newer stamp.
/// - List-shaped values (the From Remi shelf, rule34 favourites,
///   Arstar's thread and memory lines, tag bundles) merge by
///   content instead, so a favourite added on either device is
///   never silently dropped. Arstar memory lines additionally
///   honour deletions: a line deleted on one device stays
///   deleted, because the user curates that list by hand.
/// - Follows propagate deletions through tombstones, so an
///   unsubscribe on the phone unsubscribes the PC too.
///
/// Everything here is pure Dart and unit-tested; the Drive
/// transport and the app glue live in `sync_service.dart`.

/// The settings keys whose values merge by content rather than
/// by newest-wins. Values for `remiShelf` and `tagBundles` reach
/// the engine already canonicalised by the service: their
/// per-identity maps are keyed by `host|username` (or `raw:<id>`
/// for pseudo-identities), never by device-local identity ids.
const Set<String> syncMergedKeys = {
  'remiShelf',
  'tagBundles',
  'r34Favourites',
  'arstarThread',
  'arstarMemories',
  'arstarArchives',
  'arstarSuppressedLearned',
};

/// One synced value: its string form, the millisecond epoch it
/// last changed, and whether it is a tombstone (follows only).
class SyncEntry {
  const SyncEntry({
    required this.value,
    required this.updatedAt,
    this.deleted = false,
  });

  factory SyncEntry.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      return const SyncEntry(value: '', updatedAt: 0);
    }
    return SyncEntry(
      value: json['v'] is String ? json['v'] as String : '',
      updatedAt: json['t'] is int ? json['t'] as int : 0,
      deleted: json['d'] == true,
    );
  }

  final String value;
  final int updatedAt;
  final bool deleted;

  /// True when [other] carries the same content (stamp ignored).
  bool sameContent(SyncEntry other) =>
      value == other.value && deleted == other.deleted;

  Map<String, dynamic> toJson() => {
    'v': value,
    't': updatedAt,
    if (deleted) 'd': true,
  };
}

/// One device's complete sync state, as stored in Drive.
class SyncPayload {
  const SyncPayload({
    this.format = 1,
    required this.deviceId,
    required this.generatedAt,
    this.values = const {},
    this.follows = const {},
  });

  factory SyncPayload.decode(String source) {
    if (source.isEmpty) return const SyncPayload(deviceId: '', generatedAt: 0);
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const SyncPayload(deviceId: '', generatedAt: 0);
    }
    if (decoded is! Map<String, dynamic>) {
      return const SyncPayload(deviceId: '', generatedAt: 0);
    }
    final json = decoded;
    Map<String, SyncEntry> entries(String key) {
      final raw = json[key];
      if (raw is! Map<String, dynamic>) return const {};
      return raw.map(
        (name, value) => MapEntry(name, SyncEntry.fromJson(value)),
      );
    }

    return SyncPayload(
      format: json['format'] is int ? json['format'] as int : 1,
      deviceId: json['device'] is String ? json['device'] as String : '',
      generatedAt: json['at'] is int ? json['at'] as int : 0,
      values: entries('values'),
      follows: entries('follows'),
    );
  }

  final int format;
  final String deviceId;
  final int generatedAt;
  final Map<String, SyncEntry> values;
  final Map<String, SyncEntry> follows;

  bool get isEmpty => values.isEmpty && follows.isEmpty;

  String encode() => jsonEncode({
    'format': format,
    'device': deviceId,
    'at': generatedAt,
    'values': values.map((key, entry) => MapEntry(key, entry.toJson())),
    'follows': follows.map((key, entry) => MapEntry(key, entry.toJson())),
  });
}

/// The stable key a follow is synced under: the account it
/// belongs to plus its type and tags. Device-local database ids
/// never leave the device.
String syncFollowKey({
  required String host,
  required String username,
  required String type,
  required String tags,
}) => '$host|$username|$type|$tags';

/// Merges [local] and [remote] against their last agreed
/// [baseline]. The result is what both devices should hold (and
/// what gets uploaded) once the merge is applied.
SyncPayload mergeSyncPayloads({
  required SyncPayload local,
  required SyncPayload remote,
  required SyncPayload baseline,
  required String deviceId,
  required int now,
}) {
  final values = <String, SyncEntry>{};
  final valueKeys = {...local.values.keys, ...remote.values.keys};
  for (final key in valueKeys) {
    final entry = _mergeValueEntry(
      key,
      local.values[key],
      remote.values[key],
      baseline.values[key],
    );
    if (entry != null) values[key] = entry;
  }

  final follows = <String, SyncEntry>{};
  final followKeys = {...local.follows.keys, ...remote.follows.keys};
  for (final key in followKeys) {
    final entry = _mergeFollowEntry(
      local.follows[key],
      remote.follows[key],
      baseline.follows[key],
      localGeneratedAt: local.generatedAt,
      remoteGeneratedAt: remote.generatedAt,
    );
    if (entry != null) follows[key] = entry;
  }

  return SyncPayload(
    deviceId: deviceId,
    generatedAt: now,
    values: values,
    follows: follows,
  );
}

SyncEntry? _mergeValueEntry(
  String key,
  SyncEntry? local,
  SyncEntry? remote,
  SyncEntry? baseline,
) {
  if (local == null) return remote;
  if (remote == null) return local;
  if (local.sameContent(remote)) {
    return local.updatedAt >= remote.updatedAt ? local : remote;
  }
  if (syncMergedKeys.contains(key)) {
    return SyncEntry(
      value: mergeSyncValue(
        key,
        local.value,
        remote.value,
        baseline?.value,
        local.updatedAt,
        remote.updatedAt,
      ),
      updatedAt: math.max(local.updatedAt, remote.updatedAt),
    );
  }
  if (baseline != null) {
    // A side still holding the baseline value yields — but only
    // to a genuinely newer change. A side that simply has not
    // pulled the last merge yet is stale, not changed, and its
    // older stamp gives it away.
    if (local.sameContent(baseline) && remote.updatedAt > baseline.updatedAt) {
      return remote;
    }
    if (remote.sameContent(baseline) && local.updatedAt > baseline.updatedAt) {
      return local;
    }
    if (local.sameContent(baseline) || remote.sameContent(baseline)) {
      return local.updatedAt >= remote.updatedAt ? local : remote;
    }
  }
  return local.updatedAt >= remote.updatedAt ? local : remote;
}

SyncEntry? _mergeFollowEntry(
  SyncEntry? local,
  SyncEntry? remote,
  SyncEntry? baseline, {
  required int localGeneratedAt,
  required int remoteGeneratedAt,
}) {
  if (local != null && remote != null) {
    if (local.sameContent(remote)) {
      return local.updatedAt >= remote.updatedAt ? local : remote;
    }
    if (baseline != null) {
      if (local.sameContent(baseline) &&
          remote.updatedAt > baseline.updatedAt) {
        return remote;
      }
      if (remote.sameContent(baseline) &&
          local.updatedAt > baseline.updatedAt) {
        return local;
      }
      if (local.sameContent(baseline) || remote.sameContent(baseline)) {
        return local.updatedAt >= remote.updatedAt ? local : remote;
      }
    }
    // Both changed (or a tombstone races an edit): newer wins.
    return local.updatedAt >= remote.updatedAt ? local : remote;
  }
  if (local != null) {
    if (baseline == null) return local; // new on this device
    // Absent on the other side means deletion only when that
    // side's snapshot is younger than the follow itself —
    // otherwise it simply predates the follow and never had it.
    if (!baseline.deleted &&
        local.sameContent(baseline) &&
        remoteGeneratedAt > baseline.updatedAt) {
      return SyncEntry(
        value: baseline.value,
        updatedAt: math.max(baseline.updatedAt, remoteGeneratedAt),
        deleted: true,
      );
    }
    return local; // changed here since the baseline: the edit wins
  }
  if (remote != null) {
    if (baseline == null) return remote;
    if (!baseline.deleted &&
        remote.sameContent(baseline) &&
        localGeneratedAt > baseline.updatedAt) {
      return SyncEntry(
        value: baseline.value,
        updatedAt: math.max(baseline.updatedAt, localGeneratedAt),
        deleted: true,
      );
    }
    return remote;
  }
  return null;
}

/// Content-merges one settings value for the keys in
/// [syncMergedKeys]. Unknown keys fall back to [local].
String mergeSyncValue(
  String key,
  String local,
  String remote,
  String? baseline,
  int localUpdatedAt,
  int remoteUpdatedAt,
) {
  return switch (key) {
    'remiShelf' => _mergeShelf(local, remote),
    'tagBundles' => _mergeBundles(
      local,
      remote,
      localUpdatedAt,
      remoteUpdatedAt,
    ),
    'r34Favourites' => _mergeIdList(local, remote),
    'arstarThread' => _mergeThread(
      local,
      remote,
      localUpdatedAt,
      remoteUpdatedAt,
    ),
    'arstarMemories' => _mergeMemories(
      local,
      remote,
      baseline,
      localUpdatedAt,
      remoteUpdatedAt,
    ),
    'arstarArchives' => _mergeArchives(local, remote),
    'arstarSuppressedLearned' => _mergeSuppressed(local, remote),
    _ => local,
  };
}

Map<String, List<int>> _decodeIdMap(String source) {
  if (source.isEmpty) return {};
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return {};
  }
  if (decoded is! Map<String, dynamic>) return {};
  return decoded.map(
    (key, value) => MapEntry(
      key,
      value is List ? value.whereType<int>().toList() : const <int>[],
    ),
  );
}

String _encodeIdMap(Map<String, List<int>> map) {
  final keys = map.keys.toList()..sort();
  return jsonEncode({for (final key in keys) key: map[key]});
}

/// The From Remi shelf, canonical form: a union of every
/// identity's post ids. Nothing is ever removed by a merge —
/// the shelf is a hand-off tray, and an id one device has not
/// seen yet must not fall out of it.
String _mergeShelf(String local, String remote) {
  final merged = _decodeIdMap(local);
  for (final entry in _decodeIdMap(remote).entries) {
    final ids = merged.putIfAbsent(entry.key, () => []);
    for (final id in entry.value) {
      if (!ids.contains(id)) ids.add(id);
    }
  }
  return _encodeIdMap(merged);
}

List<int> _decodeIdList(String source) {
  if (source.isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return const [];
  }
  return decoded is List ? decoded.whereType<int>().toList() : const [];
}

/// rule34 local favourites: a union of post ids. A favourite is
/// never dropped by a merge.
String _mergeIdList(String local, String remote) {
  final merged = _decodeIdList(local).toList();
  for (final id in _decodeIdList(remote)) {
    if (!merged.contains(id)) merged.add(id);
  }
  return jsonEncode(merged);
}

/// Tag bundles, canonical form: per-identity encoded bundle
/// lists. Bundles unite by name; when both sides edited the
/// same bundle, the newer side's wording wins.
String _mergeBundles(
  String local,
  String remote,
  int localUpdatedAt,
  int remoteUpdatedAt,
) {
  Map<String, String> decode(String source) {
    if (source.isEmpty) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return {};
    }
    if (decoded is! Map<String, dynamic>) return {};
    return decoded.map(
      (key, value) => MapEntry(key, value is String ? value : ''),
    );
  }

  final merged = decode(local);
  for (final entry in decode(remote).entries) {
    final mine = merged[entry.key];
    if (mine == null) {
      merged[entry.key] = entry.value;
      continue;
    }
    final myBundles = TagBundles.decode(mine);
    final theirBundles = TagBundles.decode(entry.value);
    final names = {
      for (final bundle in myBundles.bundles) bundle.name.toLowerCase(),
    };
    var result = myBundles;
    for (final bundle in theirBundles.bundles) {
      if (names.contains(bundle.name.toLowerCase())) {
        if (remoteUpdatedAt > localUpdatedAt) {
          result = result.add(bundle); // add() replaces same-name
        }
      } else {
        result = result.add(bundle);
        names.add(bundle.name.toLowerCase());
      }
    }
    merged[entry.key] = result.encode();
  }
  final keys = merged.keys.toList()..sort();
  return jsonEncode({for (final key in keys) key: merged[key]});
}

String _messageFingerprint(ArstarChatMessage message) =>
    '${message.at.toIso8601String()}|${message.fromUser ? 1 : 0}|${message.text}';

/// Arstar's thread: the union of both sides' messages, oldest
/// first, capped like the store itself. The summary comes from
/// whichever side changed the thread most recently.
String _mergeThread(
  String local,
  String remote,
  int localUpdatedAt,
  int remoteUpdatedAt,
) {
  final mine = ArstarThread.decode(local);
  final theirs = ArstarThread.decode(remote);
  final seen = <String>{};
  final messages = <ArstarChatMessage>[];
  for (final message in [...mine.messages, ...theirs.messages]) {
    if (seen.add(_messageFingerprint(message))) messages.add(message);
  }
  messages.sort((a, b) => a.at.compareTo(b.at));
  if (messages.length > arstarMaxStoredMessages) {
    messages.removeRange(0, messages.length - arstarMaxStoredMessages);
  }
  var summary = localUpdatedAt >= remoteUpdatedAt
      ? mine.summary
      : theirs.summary;
  if (summary.isEmpty) {
    summary = summary == mine.summary ? theirs.summary : mine.summary;
  }
  return ArstarThread(summary: summary, messages: messages).encode();
}

/// Arstar's memory lines, merged per line id against the
/// baseline: an edit on one side wins, a deletion on one side
/// wins over an untouched copy, and a line edited on one side
/// survives the other side's deletion of its old form.
String _mergeMemories(
  String local,
  String remote,
  String? baseline,
  int localUpdatedAt,
  int remoteUpdatedAt,
) {
  final mine = ArstarMemories.decode(local);
  final theirs = ArstarMemories.decode(remote);
  final base = baseline == null
      ? const ArstarMemories()
      : ArstarMemories.decode(baseline);

  Map<String, ArstarMemoryLine> byId(ArstarMemories memories) => {
    for (final line in memories.lines) line.id: line,
  };
  final myLines = byId(mine);
  final theirLines = byId(theirs);
  final baseLines = byId(base);

  bool sameLine(ArstarMemoryLine a, ArstarMemoryLine b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  ArstarMemoryLine? resolve(String id) {
    final l = myLines[id];
    final r = theirLines[id];
    final b = baseLines[id];
    if (l != null && r != null) {
      if (sameLine(l, r)) return l;
      if (b != null && sameLine(l, b)) return r;
      if (b != null && sameLine(r, b)) return l;
      return localUpdatedAt >= remoteUpdatedAt ? l : r;
    }
    if (l != null) {
      if (b == null) return l; // new here
      if (sameLine(l, b)) return null; // deleted there, untouched here
      return l; // edited here, deleted there: the edit survives
    }
    if (r != null) {
      if (b == null) return r;
      if (sameLine(r, b)) return null;
      return r;
    }
    return null;
  }

  final kept = <ArstarMemoryLine>[];
  final emitted = <String>{};
  for (final line in mine.lines) {
    final resolved = resolve(line.id);
    if (resolved != null && emitted.add(line.id)) kept.add(resolved);
  }
  for (final line in theirs.lines) {
    if (emitted.contains(line.id)) continue;
    final resolved = resolve(line.id);
    if (resolved != null && emitted.add(line.id)) kept.add(resolved);
  }
  if (kept.length > arstarMaxMemoryLines) {
    final byAge = [...kept]..sort((a, b) => a.at.compareTo(b.at));
    final dropped = byAge.take(kept.length - arstarMaxMemoryLines).toSet();
    kept.removeWhere(dropped.contains);
  }
  return ArstarMemories(lines: kept).encode();
}

String _archiveFingerprint(ArstarArchive archive) =>
    '${archive.endedAt.toIso8601String()}|${archive.messages.length}|${archive.summary}';

/// Archived Arstar conversations: a union, newest last, capped
/// like the store itself.
String _mergeArchives(String local, String remote) {
  final seen = <String>{};
  final items = <ArstarArchive>[];
  for (final item in [
    ...ArstarArchives.decode(local).items,
    ...ArstarArchives.decode(remote).items,
  ]) {
    if (seen.add(_archiveFingerprint(item))) items.add(item);
  }
  items.sort((a, b) => a.endedAt.compareTo(b.endedAt));
  if (items.length > arstarMaxArchives) {
    items.removeRange(0, items.length - arstarMaxArchives);
  }
  return ArstarArchives(items: items).encode();
}

/// Suppressed learned-memory keys: a union — a fact the user
/// deleted on either device stays deleted on both.
String _mergeSuppressed(String local, String remote) {
  return encodeSuppressedKeys({
    ...decodeSuppressedKeys(local),
    ...decodeSuppressedKeys(remote),
  });
}
