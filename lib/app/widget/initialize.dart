import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sub/flutter_sub.dart';

typedef _AppInitData = ({Logs logs, AppStorage storage, VoidCallback dispose});

class AppInit extends StatefulWidget {
  const AppInit({super.key, required this.child});

  final Widget child;

  static AppInitState of(BuildContext context) =>
      context.findAncestorStateOfType<AppInitState>()!;
  static AppInitState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AppInitState>();

  @override
  State<AppInit> createState() => AppInitState();
}

class AppInitState extends State<AppInit> {
  Key _key = UniqueKey();

  /// Lux1547 v2: whether this launch came through the Weather
  /// disguise with the disguise setting on. While disguised, the
  /// loading screen stays a plain weather-blue spinner — no paw.
  late final Future<bool> _disguised = _loadDisguised();

  Future<bool> _loadDisguised() async {
    if (await LauncherIdentity.entryPoint() != 'weather') return false;
    final settings = await Settings.getInstance();
    return settings.disguiseWeather.value;
  }

  void reinitialize() => setState(() => _key = UniqueKey());

  Future<_AppInitData> _init() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await DateFormatting.ensureInitialized();
    await initializeAppInfo();
    final logs = await initializeLogger();
    final storage = await initializeAppStorage();
    await backfillOnboardingSeen(storage);
    unawaited(initializeBackgroundTasks());
    VideoService.ensureInitialized();
    return (
      logs: logs,
      storage: storage,
      dispose: () {
        logs.close();
        storage.close();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubFuture<_AppInitData>(
      create: _init,
      keys: [_key],
      dispose: (future) => future.then((data) => data.dispose()).ignore(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return FutureBuilder<bool>(
            future: _disguised,
            builder: (context, disguiseSnapshot) {
              if (disguiseSnapshot.data == true) {
                return const MaterialApp(
                  key: Key('loading'),
                  home: Scaffold(
                    backgroundColor: Color(0xFF2F6DB3),
                    body: Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
                );
              }
              return MaterialApp(
                key: const Key('loading'),
                theme: AppTheme.dark.data,
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const AppIcon(radius: 64),
                            if (snapshot.error != null) ...[
                              const SizedBox(height: 16),
                              const Text('Failed to initialize'),
                              if (kDebugMode) ...[
                                const SizedBox(height: 8),
                                Text(snapshot.error.toString()),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        }

        final (:logs, :storage, dispose: _) = snapshot.data!;
        return MultiProvider(
          providers: [
            Provider.value(value: logs),
            Provider.value(value: storage),
            ChangeNotifierProvider(create: (context) => LogErrors(logs)),
          ],
          child: widget.child,
        );
      },
    );
  }
}
