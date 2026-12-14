import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:e1547/app/data/storage.dart';
import 'package:e1547/app/data/theme.dart';
import 'package:e1547/follow/data/database.dart';
import 'package:e1547/follow/data/follow.dart';
import 'package:e1547/identity/data/database.dart';
import 'package:e1547/identity/data/identity.dart';
import 'package:e1547/lux/data/bundles.dart';
import 'package:e1547/lux/data/sync.dart';
import 'package:e1547/lux/data/sync_auth.dart';
import 'package:e1547/settings/data/settings.dart';
import 'package:e1547/settings/widget/handedness.dart';
import 'package:e1547/shared/widget/tiles.dart';
import 'package:e1547/shared/widget/video.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Lux1547 v5.5: Lux Sync — the service that keeps this device
/// in step with the user's other device through Google Drive.
///
/// What syncs: the user's settings, tag bundles, the From Remi
/// shelf, rule34 local favourites, Arstar's memory and thread,
/// and follows (subscriptions). What never syncs: credentials
/// and device-local state — the app PIN, the Arstar/HuggingFace
/// and rule34 API keys, download paths, caches, watermarks and
/// the weather disguise cache stay on the device they were set
/// on. The Penis Checker's history (`arstarCheckerHistory`)
/// never syncs either: it is deliberately not in the setting
/// list below, and a test guards that. The sync file itself
/// lives in Drive's private app-data folder; the app can see
/// nothing else in the user's Drive.
///
/// Sync runs on launch and a few seconds after any synced
/// value changes. When Drive cannot be reached, nothing breaks:
/// the merge simply happens on a later run.

enum SyncStatus { notConfigured, signedOut, idle, syncing, error }

/// The Drive-side home of the sync file.
abstract class SyncTransport {
  Future<String?> read();
  Future<void> write(String contents);
}

class DriveSyncTransport implements SyncTransport {
  DriveSyncTransport(this._api);

  final drive.DriveApi _api;

  static const String fileName = 'lux1547-sync.json';

  String? _fileId;

  Future<String?> _find() async {
    if (_fileId != null) return _fileId;
    final list = await _api.files.list(
      q: "name = '$fileName'",
      spaces: 'appDataFolder',
      $fields: 'files(id)',
    );
    final files = list.files;
    if (files == null || files.isEmpty) return null;
    return _fileId = files.first.id;
  }

  @override
  Future<String?> read() async {
    final id = await _find();
    if (id == null) return null;
    final media =
        await _api.files.get(
              id,
              downloadOptions: drive.DownloadOptions.fullMedia,
            )
            as drive.Media;
    return media.stream.transform(utf8.decoder).join();
  }

  @override
  Future<void> write(String contents) async {
    final bytes = utf8.encode(contents);
    final media = drive.Media(
      Stream.fromIterable([bytes]),
      bytes.length,
      contentType: 'application/json',
    );
    final id = await _find();
    if (id != null) {
      final file = drive.File();
      file.name = fileName;
      await _api.files.update(file, id, uploadMedia: media);
    } else {
      final file = drive.File();
      file.name = fileName;
      file.parents = ['appDataFolder'];
      final created = await _api.files.create(file, uploadMedia: media);
      _fileId = created.id;
    }
  }
}

class _SettingRef {
  const _SettingRef({
    required this.key,
    required this.read,
    required this.write,
    required this.listenable,
  });

  final String key;
  final Future<String> Function() read;
  final Future<void> Function(String value) write;
  final ValueListenable<dynamic> listenable;
}

class LuxSyncService extends ChangeNotifier {
  LuxSyncService({SyncAuth? auth, Future<SyncTransport?> Function()? transport})
    : _auth = auth ?? createSyncAuth(),
      _transportFactory = transport;

  final SyncAuth _auth;
  final Future<SyncTransport?> Function()? _transportFactory;

  static const String _kDeviceId = 'luxSyncDeviceId';
  static const String _kBaseline = 'luxSyncBaseline';
  static const String _kKeyTimes = 'luxSyncKeyTimes';
  static const String _kFollowTimes = 'luxSyncFollowTimes';
  static const String _kEmail = 'luxSyncEmail';
  static const String _kLastSync = 'luxSyncLastAt';

  late Settings _settings;
  late AppDatabase _database;
  SharedPreferences? _prefs;
  List<_SettingRef> _registry = const [];
  bool _attached = false;
  bool _applying = false;
  bool _syncing = false;
  Timer? _debounce;

  String _deviceId = '';
  SyncPayload _baseline = const SyncPayload(deviceId: '', generatedAt: 0);
  late Map<String, int> _keyTimes;
  late Map<String, int> _followTimes;
  Map<String, ({Follow follow, int identityId})> _lastFollowRows = {};

  SyncStatus status = SyncStatus.signedOut;
  String? statusMessage;
  String? accountEmail;
  DateTime? lastSyncedAt;

  bool get configured => _auth.configured || _transportFactory != null;
  bool get signedIn => _auth.signedIn || accountEmail != null;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  Future<void> attach({
    required Settings settings,
    required AppDatabase database,
  }) async {
    if (_attached) return;
    _attached = true;
    _settings = settings;
    _database = database;
    _prefs = await SharedPreferences.getInstance();
    _deviceId = _prefs!.getString(_kDeviceId) ?? _newDeviceId();
    await _prefs!.setString(_kDeviceId, _deviceId);
    _baseline = SyncPayload.decode(_prefs!.getString(_kBaseline) ?? '');
    _keyTimes = _decodeTimes(_prefs!.getString(_kKeyTimes));
    _followTimes = _decodeTimes(_prefs!.getString(_kFollowTimes));
    accountEmail = _prefs!.getString(_kEmail) ?? _auth.email;
    final last = _prefs!.getInt(_kLastSync);
    if (last != null) {
      lastSyncedAt = DateTime.fromMillisecondsSinceEpoch(last);
    }
    _registry = _buildRegistry();
    for (final ref in _registry) {
      ref.listenable.addListener(() => _onSettingChanged(ref.key));
    }
    status = !configured
        ? SyncStatus.notConfigured
        : signedIn
        ? SyncStatus.idle
        : SyncStatus.signedOut;
    notifyListeners();
  }

  String _newDeviceId() {
    final random = math.Random.secure();
    final hex = List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '${Platform.operatingSystem}-$hex';
  }

  Map<String, int> _decodeTimes(String? source) {
    if (source == null || source.isEmpty) return {};
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) return {};
      return decoded.map(
        (key, value) => MapEntry(key, value is int ? value : 0),
      );
    } on FormatException {
      return {};
    }
  }

  Future<void> _persistTimes() async {
    await _prefs?.setString(_kKeyTimes, jsonEncode(_keyTimes));
    await _prefs?.setString(_kFollowTimes, jsonEncode(_followTimes));
  }

  void _onSettingChanged(String key) {
    if (_applying) return;
    _keyTimes[key] = _now();
    _persistTimes();
    _scheduleSync();
  }

  void _scheduleSync() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 6), () => syncNow());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> signIn() async {
    if (!configured) {
      status = SyncStatus.notConfigured;
      notifyListeners();
      return;
    }
    try {
      final ok = await _auth.signIn();
      if (!ok) {
        statusMessage = 'Sign-in was cancelled.';
        notifyListeners();
        return;
      }
      accountEmail = _auth.email ?? accountEmail;
      await syncNow();
    } on Object catch (error) {
      status = SyncStatus.error;
      statusMessage = _humanError(error);
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
    accountEmail = null;
    await _prefs?.remove(_kEmail);
    status = SyncStatus.signedOut;
    statusMessage = null;
    notifyListeners();
  }

  Future<void> syncNow() async {
    if (!_attached || _syncing) return;
    if (!configured) {
      status = SyncStatus.notConfigured;
      notifyListeners();
      return;
    }
    _syncing = true;
    status = SyncStatus.syncing;
    statusMessage = null;
    notifyListeners();
    http.Client? client;
    try {
      SyncTransport? transport;
      if (_transportFactory != null) {
        transport = await _transportFactory();
      } else {
        client = await _auth.client();
        if (client != null) {
          final api = drive.DriveApi(client);
          transport = DriveSyncTransport(api);
          if (accountEmail == null) {
            try {
              final about = await api.about.get($fields: 'user(emailAddress)');
              final email = about.user?.emailAddress;
              if (email != null) {
                accountEmail = email;
                await _prefs?.setString(_kEmail, email);
              }
            } on Object {
              // The email is a nicety for the settings page;
              // sync itself does not need it.
            }
          }
        }
      }
      if (transport == null) {
        status = SyncStatus.signedOut;
        return;
      }
      final remote = SyncPayload.decode(await transport.read() ?? '');
      final local = await _snapshot();
      final merged = mergeSyncPayloads(
        local: local,
        remote: remote,
        baseline: _baseline,
        deviceId: _deviceId,
        now: _now(),
      );
      await _applyValues(merged, local);
      await _applyFollows(merged, local);
      if (!_contentEquals(merged, remote)) {
        await transport.write(merged.encode());
      }
      _baseline = merged;
      await _prefs?.setString(_kBaseline, merged.encode());
      for (final e in merged.values.entries) {
        _keyTimes[e.key] = e.value.updatedAt;
      }
      await _persistTimes();
      lastSyncedAt = DateTime.now();
      await _prefs?.setInt(_kLastSync, lastSyncedAt!.millisecondsSinceEpoch);
      status = SyncStatus.idle;
      statusMessage = null;
    } on Object catch (error) {
      status = SyncStatus.error;
      statusMessage = _humanError(error);
    } finally {
      client?.close();
      _syncing = false;
      notifyListeners();
    }
  }

  bool _contentEquals(SyncPayload a, SyncPayload b) {
    bool entriesEqual(Map<String, SyncEntry> x, Map<String, SyncEntry> y) {
      if (x.length != y.length) return false;
      for (final key in x.keys) {
        final other = y[key];
        if (other == null || !x[key]!.sameContent(other)) return false;
      }
      return true;
    }

    return entriesEqual(a.values, b.values) &&
        entriesEqual(a.follows, b.follows);
  }

  String _humanError(Object error) {
    if (error is SocketException || error is http.ClientException) {
      return 'Could not reach Google Drive. Sync will try again later.';
    }
    if (error is PlatformException) {
      return 'Google sign-in failed. The app registration with '
          'Google may not be finished yet.';
    }
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return 'Could not reach Google Drive. Sync will try again later.';
    }
    return 'Sync hit a problem. It will try again later.';
  }

  // -- snapshots -------------------------------------------------

  Future<SyncPayload> _snapshot() async {
    final values = <String, SyncEntry>{};
    for (final ref in _registry) {
      values[ref.key] = SyncEntry(
        value: await ref.read(),
        updatedAt:
            _keyTimes[ref.key] ?? _baseline.values[ref.key]?.updatedAt ?? 0,
      );
    }
    return SyncPayload(
      deviceId: _deviceId,
      generatedAt: _now(),
      values: values,
      follows: await _exportFollows(),
    );
  }

  Future<Map<String, SyncEntry>> _exportFollows() async {
    final db = _database;
    final identities = await IdentityRepository(db).all();
    final byId = {for (final identity in identities) identity.id: identity};
    final follows = await FollowRepository(database: db).all();
    final links = await db.select(db.followsIdentitiesTable).get();
    final identityOf = <int, List<int>>{};
    for (final link in links) {
      identityOf.putIfAbsent(link.follow, () => []).add(link.identity);
    }
    final out = <String, SyncEntry>{};
    _lastFollowRows = {};
    var timesChanged = false;
    for (final follow in follows) {
      for (final identityId in identityOf[follow.id] ?? const <int>[]) {
        final identity = byId[identityId];
        if (identity == null) continue;
        final key = syncFollowKey(
          host: identity.host,
          username: identity.username ?? '',
          type: follow.type.name,
          tags: follow.tags,
        );
        final value = jsonEncode({
          'tags': follow.tags,
          'title': follow.title,
          'alias': follow.alias,
          'type': follow.type.name,
        });
        final base = _baseline.follows[key];
        int stamp;
        if (base == null || base.deleted || base.value != value) {
          stamp = _now();
          if (_followTimes[key] != stamp) {
            _followTimes[key] = stamp;
            timesChanged = true;
          }
        } else {
          stamp = _followTimes[key] ?? base.updatedAt;
        }
        out[key] = SyncEntry(value: value, updatedAt: stamp);
        _lastFollowRows[key] = (follow: follow, identityId: identityId);
      }
    }
    if (timesChanged) await _persistTimes();
    return out;
  }

  // -- applying --------------------------------------------------

  Future<void> _applyValues(SyncPayload merged, SyncPayload local) async {
    _applying = true;
    try {
      for (final ref in _registry) {
        final entry = merged.values[ref.key];
        if (entry == null) continue;
        final localEntry = local.values[ref.key];
        if (localEntry != null && localEntry.value == entry.value) {
          continue;
        }
        await ref.write(entry.value);
        _keyTimes[ref.key] = entry.updatedAt;
      }
    } finally {
      _applying = false;
    }
  }

  Future<void> _applyFollows(SyncPayload merged, SyncPayload local) async {
    final db = _database;
    final repo = FollowRepository(database: db);
    final identities = await IdentityRepository(db).all();
    for (final e in merged.follows.entries) {
      final localEntry = local.follows[e.key];
      if (localEntry != null && localEntry.sameContent(e.value)) {
        continue;
      }
      final row = _lastFollowRows[e.key];
      if (e.value.deleted) {
        if (row != null) await repo.remove(row.follow.id);
        continue;
      }
      final parts = e.key.split('|');
      if (parts.length < 4) continue;
      final host = parts[0];
      final username = parts[1];
      Identity? identity;
      for (final candidate in identities) {
        if (candidate.host == host && (candidate.username ?? '') == username) {
          identity = candidate;
          break;
        }
      }
      if (identity == null) continue; // account not on this device (yet)
      final Object? decoded;
      try {
        decoded = jsonDecode(e.value.value);
      } on FormatException {
        continue;
      }
      if (decoded is! Map<String, dynamic>) continue;
      final tags = decoded['tags'];
      if (tags is! String) continue;
      final title = decoded['title'] as String?;
      final alias = decoded['alias'] as String?;
      final type =
          FollowType.values.asNameMap()[decoded['type']] ?? FollowType.update;
      if (row == null) {
        await repo.add(
          FollowRequest(tags: tags, title: title, alias: alias, type: type),
          identity.id,
        );
      } else if (row.follow.title != title || row.follow.alias != alias) {
        await repo.replace(row.follow.copyWith(title: title, alias: alias));
      }
      _followTimes[e.key] = e.value.updatedAt;
    }
  }

  // -- the shelf and bundles: per-identity canonicalisation -----

  Future<Map<int, String>> _identityKeyMap() async {
    final identities = await IdentityRepository(_database).all();
    return {
      for (final identity in identities)
        identity.id: '${identity.host}|${identity.username ?? ''}',
    };
  }

  Map<String, List<int>> _decodeIdMap(String source) {
    if (source.isEmpty) return {};
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) return {};
      return decoded.map(
        (key, value) => MapEntry(
          key,
          value is List ? value.whereType<int>().toList() : <int>[],
        ),
      );
    } on FormatException {
      return {};
    }
  }

  String _encodeIdMap(Map<String, List<int>> map) {
    final keys = map.keys.toList()..sort();
    return jsonEncode({for (final key in keys) key: map[key]});
  }

  Map<String, String> _decodeStringMap(String source) {
    if (source.isEmpty) return {};
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) return {};
      return decoded.map(
        (key, value) => MapEntry(key, value is String ? value : ''),
      );
    } on FormatException {
      return {};
    }
  }

  String _canonicalKey(Map<int, String> keys, String localKey) {
    final id = int.tryParse(localKey);
    return (id != null && keys.containsKey(id)) ? keys[id]! : 'raw:$localKey';
  }

  int? _localId(Map<int, String> keys, String canonicalKey) {
    if (canonicalKey.startsWith('raw:')) {
      return int.tryParse(canonicalKey.substring(4));
    }
    for (final entry in keys.entries) {
      if (entry.value == canonicalKey) return entry.key;
    }
    return null;
  }

  Future<String> _canonicalShelf() async {
    final keys = await _identityKeyMap();
    final out = <String, List<int>>{};
    for (final e in _decodeIdMap(_settings.remiShelf.value).entries) {
      out[_canonicalKey(keys, e.key)] = e.value;
    }
    return _encodeIdMap(out);
  }

  Future<void> _applyCanonicalShelf(String canonical) async {
    final keys = await _identityKeyMap();
    final local = _decodeIdMap(_settings.remiShelf.value);
    var changed = false;
    for (final e in _decodeIdMap(canonical).entries) {
      final id = _localId(keys, e.key);
      if (id == null) continue; // stays in the payload for its device
      final existing = local['$id'] ?? const <int>[];
      final merged = [...existing];
      for (final postId in e.value) {
        if (!merged.contains(postId)) merged.add(postId);
      }
      if (merged.length != existing.length) {
        local['$id'] = merged;
        changed = true;
      }
    }
    if (changed) _settings.remiShelf.value = _encodeIdMap(local);
  }

  Future<String> _canonicalBundles() async {
    final keys = await _identityKeyMap();
    final out = <String, String>{};
    for (final e in _decodeStringMap(_settings.tagBundles.value).entries) {
      out[_canonicalKey(keys, e.key)] = e.value;
    }
    final sorted = out.keys.toList()..sort();
    return jsonEncode({for (final key in sorted) key: out[key]});
  }

  Future<void> _applyCanonicalBundles(String canonical) async {
    final keys = await _identityKeyMap();
    final local = _decodeStringMap(_settings.tagBundles.value);
    var changed = false;
    for (final e in _decodeStringMap(canonical).entries) {
      final id = _localId(keys, e.key);
      if (id == null) continue;
      final mine = TagBundles.decode(local['$id'] ?? '');
      final names = {
        for (final bundle in mine.bundles) bundle.name.toLowerCase(),
      };
      var result = mine;
      for (final bundle in TagBundles.decode(e.value).bundles) {
        if (names.add(bundle.name.toLowerCase())) {
          result = result.add(bundle);
        }
      }
      final encoded = result.encode();
      if (encoded != (local['$id'] ?? '')) {
        local['$id'] = encoded;
        changed = true;
      }
    }
    if (changed) _settings.tagBundles.value = jsonEncode(local);
  }

  // -- the registry of synced settings ----------------------------

  List<_SettingRef> _buildRegistry() {
    final s = _settings;
    _SettingRef stringRef(String key, ValueNotifier<String> notifier) =>
        _SettingRef(
          key: key,
          read: () async => notifier.value,
          write: (value) async {
            notifier.value = value;
          },
          listenable: notifier,
        );
    _SettingRef boolRef(String key, ValueNotifier<bool> notifier) =>
        _SettingRef(
          key: key,
          read: () async => notifier.value.toString(),
          write: (value) async {
            notifier.value = value == 'true';
          },
          listenable: notifier,
        );
    _SettingRef intRef(String key, ValueNotifier<int> notifier) => _SettingRef(
      key: key,
      read: () async => notifier.value.toString(),
      write: (value) async {
        final parsed = int.tryParse(value);
        if (parsed != null) notifier.value = parsed;
      },
      listenable: notifier,
    );
    _SettingRef doubleRef(String key, ValueNotifier<double> notifier) =>
        _SettingRef(
          key: key,
          read: () async => notifier.value.toString(),
          write: (value) async {
            final parsed = double.tryParse(value);
            if (parsed != null) notifier.value = parsed;
          },
          listenable: notifier,
        );
    _SettingRef enumRef<T extends Enum>(
      String key,
      ValueNotifier<T> notifier,
      List<T> values,
    ) => _SettingRef(
      key: key,
      read: () async => notifier.value.name,
      write: (value) async {
        final parsed = values.asNameMap()[value];
        if (parsed != null) notifier.value = parsed;
      },
      listenable: notifier,
    );

    return [
      enumRef('theme', s.theme, AppTheme.values),
      enumRef('handedness', s.handedness, Handedness.values),
      intRef('tileSize', s.tileSize),
      enumRef('comicFilter', s.comicFilter, ComicFilter.values),
      enumRef('quilt', s.quilt, GridQuilt.values),
      boolRef('filterUnseenFollows', s.filterUnseenFollows),
      boolRef('showPostInfo', s.showPostInfo),
      boolRef('upvoteFavs', s.upvoteFavs),
      boolRef('swipeToClose', s.swipeToClose),
      boolRef('muteVideos', s.muteVideos),
      enumRef('videoResolution', s.videoResolution, VideoResolution.values),
      boolRef('videoQualityWarning', s.videoQualityWarning),
      boolRef('disguiseWeather', s.disguiseWeather),
      boolRef('notifySubscriptions', s.notifySubscriptions),
      boolRef('notifyFavLive', s.notifyFavLive),
      boolRef('notifyOwnPosts', s.notifyOwnPosts),
      doubleRef('moodDial', s.moodDial),
      boolRef('colourFilterEnabled', s.colourFilterEnabled),
      intRef('colourFilterValue', s.colourFilterValue),
      boolRef('doubleTapFavourite', s.doubleTapFavourite),
      stringRef('customThemes', s.customThemes),
      stringRef('activeCustomTheme', s.activeCustomTheme),
      stringRef('battles', s.battles),
      stringRef('tournaments', s.tournaments),
      stringRef('engine', s.engine),
      stringRef('favLiveSources', s.favLiveSources),
      boolRef('toyEnabled', s.toyEnabled),
      stringRef('toyAddress', s.toyAddress),
      doubleRef('toyIntensity', s.toyIntensity),
      boolRef('toyDriveVideos', s.toyDriveVideos),
      stringRef('r34Favourites', s.r34Favourites),
      stringRef('arstarThread', s.arstarThread),
      stringRef('arstarMemories', s.arstarMemories),
      stringRef('arstarArchives', s.arstarArchives),
      stringRef('arstarSuppressedLearned', s.arstarSuppressedLearned),
      _SettingRef(
        key: 'remiShelf',
        read: _canonicalShelf,
        write: _applyCanonicalShelf,
        listenable: s.remiShelf,
      ),
      _SettingRef(
        key: 'tagBundles',
        read: _canonicalBundles,
        write: _applyCanonicalBundles,
        listenable: s.tagBundles,
      ),
    ];
  }
}
