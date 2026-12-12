import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_flutter/drift_flutter.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

export 'package:e1547/logs/logs.dart' show LogErrors, Logs;
export 'package:e1547/settings/settings.dart' show AppInfo;
export 'package:window_manager/window_manager.dart' show WindowManager;

/// Initializes an AppInfo with default production values.
Future<void> initializeAppInfo() => AppInfo.initializePlatform(
  developer: 'binaryfloof',
  github: 'clragon/e1547',
  discord: 'MRwKGqfmUz',
  website: 'e1547.clynamic.net',
  kofi: 'binaryfloof',
  email: 'support@clynamic.net',
  forumTopicId: 25854,
);

Future<String> getTemporaryAppDirectory() => getTemporaryDirectory().then(
  (dir) => join(dir.path, AppInfo.instance.appName),
);

Future<String> getAppDatabasePath() =>
    getApplicationSupportDirectory().then((dir) => join(dir.path, 'app.db'));

/// Initializes the logger used by the app with default production values.
Future<Logs> initializeLogger({
  String? path,
  String? postfix,
  List<LogPrinter>? printers,
  LogLevel? level,
}) async {
  setLogLevel(level ?? verboseLogLevel(verbose: false));
  path ??= await getTemporaryAppDirectory();

  final logFile = createLogFile(path, postfix);
  final logs = Logs(
    printers: [
      ...?printers,
      JsonLogPrinter(logFile),
      const ConsoleLogPrinter(),
    ],
  );

  logs.connect();

  registerFlutterErrorHandler(
    (error, trace) =>
        Logger('Flutter').error('Uncaught framework error', null, error, trace),
  );
  return logs;
}

LogLevel verboseLogLevel({required bool verbose}) {
  if (verbose) return LogLevel.trace;
  return kDebugMode ? LogLevel.debug : LogLevel.info;
}

File createLogFile(String directoryPath, String? postfix) {
  File logFile = File(
    join(
      directoryPath,
      '${logFileDateFormat.format(DateTime.now())}${postfix != null ? '.$postfix' : ''}$logFileExtension',
    ),
  );

  Directory dir = Directory(directoryPath);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  List<({File file, DateTime date})> logFiles = [];
  for (final entity in dir.listSync().whereType<File>()) {
    if (!entity.path.endsWith(logFileExtension)) continue;
    try {
      logFiles.add((file: entity, date: LogFileInfo.parse(entity.path).date));
    } on FormatException {
      continue;
    }
  }

  logFiles.sort((a, b) => b.date.compareTo(a.date));

  if (logFiles.length > 50) {
    for (final old in logFiles.sublist(10)) {
      try {
        old.file.deleteSync();
      } on FileSystemException {
        continue;
      }
    }
  }

  return logFile;
}

/// Registers an error callback for uncaught exceptions and flutter errors.
void registerFlutterErrorHandler(
  void Function(Object error, StackTrace? trace) handler,
) {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    handler(error, stack);
    return false;
  };
  FlutterError.onError = (details) => handler(details.exception, details.stack);
}

/// Initializes the storages used by the app with default production values.
Future<AppStorage> initializeAppStorage() async {
  final String temporaryFiles = await getTemporaryAppDirectory();
  await completeDbImport();
  final AppDatabase sqlite = AppDatabase(
    driftDatabase(
      name: 'app',
      native: const DriftNativeOptions(
        shareAcrossIsolates: true,
        databasePath: getAppDatabasePath,
      ),
    ),
  );
  await discardLegacyFileCache();
  return AppStorage(
    preferences: await SharedPreferences.getInstance(),
    temporaryFiles: temporaryFiles,
    // TODO: query storage is disabled because a page of writes costs a frame
    queryCache: CachedQuery.asNewInstance()
      ..configFlutter(
        config: const GlobalQueryConfig(
          staleDuration: Duration(minutes: 5),
          refetchOnResume: false,
          refetchOnConnection: false,
        ),
      ),
    sqlite: sqlite,
  );
}

Future<void> backfillOnboardingSeen(AppStorage storage) async {
  if (storage.preferences.getBool('onboardingSeen') ?? false) return;
  final identities = await IdentityRepository(storage.sqlite).all();
  final defaultHost = ClientFactory().createDefaultIdentity().host;
  final existing =
      identities.length > 1 ||
      identities.any((identity) => identity.host != defaultHost);
  if (existing) {
    await storage.preferences.setBool('onboardingSeen', true);
  }
}

class DatabaseImportException implements Exception {
  DatabaseImportException.from(this.inner);

  final Object inner;

  @override
  String toString() => '$runtimeType: $inner';
}

Future<void> stageDbImport(String source, String target) async {
  final File copy = await File(source).copy('$target.tmp');
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final AppDatabase staged = AppDatabase(
    driftDatabase(
      name: 'import',
      native: DriftNativeOptions(databasePath: () async => copy.path),
    ),
  );
  try {
    await staged.customSelect('SELECT 1').get();
  } on Exception catch (e) {
    await staged.close();
    await copy.delete();
    throw DatabaseImportException.from(e);
  } finally {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
  }
  await staged.close();
  await copy.rename(target);
}

Future<void> completeDbImport() async {
  final dbPath = await getAppDatabasePath();
  final newDbPath = '$dbPath.new';
  final newDbFile = File(newDbPath);

  if (newDbFile.existsSync()) {
    final oldDbFile = File(dbPath);
    try {
      if (oldDbFile.existsSync()) {
        await oldDbFile.delete();
      }
      await newDbFile.rename(dbPath);
    } on Exception {
      await newDbFile.copy(dbPath);
      await newDbFile.delete();
    }
  }
}

/// Lux1547 v5.4: the preferences key holding the desktop
/// window's bounds, stored as "left,top,width,height".
const String _windowBoundsKey = 'luxWindowBounds';

/// Parses stored window bounds, or returns null when there are
/// none or they are not sane enough to restore — a corrupt value
/// or a since-disconnected monitor must never strand the window
/// off-screen.
Rect? luxWindowBoundsFromString(String? raw) {
  if (raw == null) return null;
  final parts = raw.split(',').map(double.tryParse).toList();
  if (parts.length != 4 || parts.any((e) => e == null)) return null;
  final rect = Rect.fromLTWH(parts[0]!, parts[1]!, parts[2]!, parts[3]!);
  if (rect.width < 400 || rect.width > 7680) return null;
  if (rect.height < 300 || rect.height > 4320) return null;
  if (rect.left < -10000 || rect.left > 10000) return null;
  if (rect.top < -10000 || rect.top > 10000) return null;
  return rect;
}

String luxWindowBoundsToString(Rect bounds) =>
    '${bounds.left},${bounds.top},${bounds.width},${bounds.height}';

/// Saves the window bounds whenever a move or resize finishes,
/// so the next launch reopens where the window was left.
class _WindowBoundsSaver with WindowListener {
  _WindowBoundsSaver(this._manager, this._preferences);

  final WindowManager _manager;
  final SharedPreferences _preferences;

  @override
  void onWindowResized() => _save();

  @override
  void onWindowMoved() => _save();

  void _save() {
    _manager.getBounds().then((bounds) {
      _preferences.setString(_windowBoundsKey, luxWindowBoundsToString(bounds));
    });
  }
}

/// Returns an initialized WindowManager or null the current Platform is unsupported.
Future<WindowManager?> initializeWindowManager() async {
  if ([Platform.isWindows, Platform.isLinux, Platform.isMacOS].any((e) => e)) {
    WindowManager manager = WindowManager.instance;
    await manager.ensureInitialized();
    // Lux1547 v5.4: reopen at the size and position the window
    // had last time. The first launch keeps the runner's default
    // size; bounds are saved again whenever they change.
    final preferences = await SharedPreferences.getInstance();
    final bounds = luxWindowBoundsFromString(
      preferences.getString(_windowBoundsKey),
    );
    if (bounds != null) {
      await manager.setBounds(bounds);
    }
    manager.addListener(_WindowBoundsSaver(manager, preferences));
    return manager;
  }
  return null;
}
