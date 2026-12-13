import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/initialize.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/onboarding/onboarding.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:relative_time/relative_time.dart';

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return AppInit(
      child: MultiProvider(
        providers: [
          const WindowProvider(),
          AppInfoClientProvider(),
          ClientFactoryProvider(),
          SettingsProvider(),
          VideoServiceProvider(),
          AdaptiveScaffoldScope(),
          DefaultRouteObserver(),
          NavigationProvider(
            destinations: rootDestintations,
            drawerHeader: (context) => const UserDrawerHeader(),
          ),
        ],
        builder: (context, child) => LogLevelScope(
          child: ValueListenableBuilder<AppTheme>(
            valueListenable: context.watch<Settings>().theme,
            builder: (context, value, child) => ExcludeSemantics(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value:
                    value.data.appBarTheme.systemOverlayStyle ??
                    const SystemUiOverlayStyle(),
                child: SubValue<GlobalKey<NavigatorState>>(
                  create: () => GlobalKey<NavigatorState>(),
                  builder: (context, navigatorKey) => _ThemedApp(
                    navigatorKey: navigatorKey,
                    stockTheme: value.data,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lux1547 v4: applies the active theme-studio theme (if any) over
/// the stock theme, rebuilding whenever the studio saves a change.
class _ThemedApp extends StatelessWidget {
  const _ThemedApp({required this.navigatorKey, required this.stockTheme});

  final GlobalKey<NavigatorState> navigatorKey;
  final ThemeData stockTheme;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.activeCustomTheme,
      builder: (context, activeName, child) => ValueListenableBuilder<String>(
        valueListenable: settings.customThemes,
        builder: (context, rawThemes, child) {
          final custom = customThemeNamed(
            decodeCustomThemes(rawThemes),
            activeName,
          );
          return MaterialApp(
            title: AppInfo.instance.appName,
            theme: custom?.apply(stockTheme) ?? stockTheme,
            // Lux1547 v5.4: visible scrollbars on desktop.
            scrollBehavior: LuxScrollBehaviour(),
            localizationsDelegates: const [
              GlobalWidgetsLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              RelativeTimeLocalizations.delegate,
            ],
            navigatorKey: navigatorKey,
            navigatorObservers: [
              context.watch<AnyRouteObserver>(),
              RouteLoggerObserver(),
            ],
            routes: context.watch<RouterDrawerController>().routes,
            builder: (context, child) => ThemedSkeletons(
              child: WindowFrame(
                child: WindowShortcuts(
                  navigatorKey: navigatorKey,
                  child: SecureDisplay(
                    child: DisguiseGate(
                      child: LockScreen(
                        child: LoadingShell(
                          child: IdentityClientProvider(
                            child: NotificationHandler(
                              child: MultiProvider(
                                providers: [
                                  TraitsClientProvider(),
                                  ClientProvider(),
                                  FileCacheProvider(),
                                  TasksControllerProvider(),
                                  // Lux1547 v4: the toy link service.
                                  ChangeNotifierProvider<ToyService>(
                                    create: (context) => ToyService(),
                                  ),
                                  // Lux1547 v5.5: Lux Sync. Attached
                                  // to the app's settings and
                                  // database by LuxConnector.
                                  ChangeNotifierProvider<LuxSyncService>(
                                    create: (context) => LuxSyncService(),
                                  ),
                                ],
                                child: LoadingCore(
                                  child: OnboardingGate(
                                    child: WhatsNewGate(
                                      child: AccountConnector(
                                        navigatorKey: navigatorKey,
                                        child: FollowConnector(
                                          child: AppLinkHandler(
                                            navigatorKey: navigatorKey,
                                            child: NotificationOpener(
                                              navigatorKey: navigatorKey,
                                              child: LuxConnector(
                                                child:
                                                    FollowNotificationConnector(
                                                      child: AppBubbleOverlay(
                                                        navigatorKey:
                                                            navigatorKey,
                                                        child: child!,
                                                      ),
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
