import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Lux1547 v3: how post feeds treat comic posts. A post counts as a
/// comic when it belongs to a pool or carries the `comic` tag.
enum ComicFilter {
  all,
  noComics,
  comicsOnly;

  String get title => switch (this) {
    ComicFilter.all => 'Everything',
    ComicFilter.noComics => 'No comics',
    ComicFilter.comicsOnly => 'Comics only',
  };
}

class Settings extends NotifiedSettings {
  Settings(super.preferences);

  /// Lux1547 v2: the theme stored as "blue" upstream is "luxPurple"
  /// now. Enum settings are persisted by name, so the stored value is
  /// rewritten before a Settings instance reads it. Called at every
  /// construction site.
  static void migrate(SharedPreferences preferences) {
    if (preferences.getString('theme') == 'blue') {
      preferences.setString('theme', AppTheme.luxPurple.name);
    }
  }

  static Future<Settings> getInstance() async {
    final preferences = await SharedPreferences.getInstance();
    migrate(preferences);
    return Settings(preferences);
  }

  late final ValueNotifier<int> identity = createSetting(
    key: 'identity',
    initialValue: 1,
  );

  late final ValueNotifier<bool> onboardingSeen = createSetting<bool>(
    key: 'onboardingSeen',
    initialValue: false,
  );

  late final ValueNotifier<AppTheme> theme = createEnumSetting(
    key: 'theme',
    initialValue: AppTheme.values.first,
    values: AppTheme.values,
  );
  late final ValueNotifier<Handedness> handedness = createEnumSetting(
    key: 'handedness',
    initialValue: Handedness.right,
    values: Handedness.values,
  );

  late final ValueNotifier<int> tileSize = createSetting(
    key: 'tileSize',
    initialValue: 200,
  );
  // Lux1547 v3: comic filter for post feeds. Persisted like the other
  // view settings; applied as a view layer by the post filter.
  late final ValueNotifier<ComicFilter> comicFilter = createEnumSetting(
    key: 'comicFilter',
    initialValue: ComicFilter.all,
    values: ComicFilter.values,
  );
  late final ValueNotifier<GridQuilt> quilt = createEnumSetting(
    key: 'quilt',
    initialValue: GridQuilt.square,
    values: GridQuilt.values,
  );

  late final ValueNotifier<bool> filterUnseenFollows = createSetting(
    key: 'filterUnseenFollows',
    initialValue: false,
  );
  late final ValueNotifier<bool> showPostInfo = createSetting<bool>(
    key: 'showPostInfo',
    initialValue: false,
  );
  late final ValueNotifier<bool> upvoteFavs = createSetting<bool>(
    key: 'upvoteFavs',
    initialValue: false,
  );
  late final ValueNotifier<bool> swipeToClose = createSetting<bool>(
    key: 'swipeToClose',
    initialValue: true,
  );
  late final ValueNotifier<String?> downloadPath = createSetting<String?>(
    key: 'downloadPath',
    initialValue: null,
  );
  late final ValueNotifier<bool> muteVideos = createSetting<bool>(
    key: 'muteVideos',
    initialValue: true,
  );
  late final ValueNotifier<VideoResolution> videoResolution = createEnumSetting(
    key: 'videoResolution',
    initialValue: VideoResolution.source,
    values: VideoResolution.values,
  );
  // Lux1547 v3: one-time-per-video warning before playing a very
  // heavy rendition, offering a lower quality instead.
  late final ValueNotifier<bool> videoQualityWarning = createSetting<bool>(
    key: 'videoQualityWarning',
    initialValue: true,
  );

  late final ValueNotifier<bool> secureDisplay = createSetting<bool>(
    key: 'secureDisplay',
    initialValue: false,
  );
  late final ValueNotifier<bool> incognitoKeyboard = createSetting<bool>(
    key: 'incognitoKeyboard',
    initialValue: false,
  );
  late final ValueNotifier<String?> appPin = createSetting(
    key: 'appPin',
    initialValue: null,
  );
  late final ValueNotifier<bool> biometricAuth = createSetting<bool>(
    key: 'biometricAuth',
    initialValue: false,
  );

  // Lux1547 v2: when true, the launcher shows the Weather disguise
  // instead of Lux1547 (see the launcher aliases in the manifest).
  late final ValueNotifier<bool> disguiseWeather = createSetting<bool>(
    key: 'disguiseWeather',
    initialValue: false,
  );

  // Lux1547 v2: Favourites Live. Sources are a JSON object of the form
  // {"artists": [...], "tags": [...], "muted": [...]} derived from the
  // user's favourited posts; the watermark is the highest post id the
  // feed has shown, used for the NEW badge.
  late final ValueNotifier<String> favLiveSources = createSetting(
    key: 'favLiveSources',
    initialValue: '',
  );
  late final ValueNotifier<int> favLiveWatermark = createSetting(
    key: 'favLiveWatermark',
    initialValue: 0,
  );

  // Lux1547 v2: last fetched weather report for the disguise screen,
  // as JSON, so it still shows something sensible while offline.
  late final ValueNotifier<String> weatherCache = createSetting(
    key: 'weatherCache',
    initialValue: '',
  );

  late final ValueNotifier<bool> showBeta = createSetting<bool>(
    key: 'showBeta',
    initialValue: false,
  );
  late final ValueNotifier<bool> verboseLogs = createSetting<bool>(
    key: 'verboseLogs',
    initialValue: false,
  );

  late final ValueNotifier<bool> showDev = createSetting<bool>(
    key: 'showDev',
    initialValue: false,
  );
}
