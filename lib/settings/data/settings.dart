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

  // Lux1547 v4: background notification sources. Subscriptions
  // (followed tags) default on, matching the stock behaviour; the
  // Favourites Live and own-posts sources are new in v4.
  late final ValueNotifier<bool> notifySubscriptions = createSetting<bool>(
    key: 'notifySubscriptions',
    initialValue: true,
  );
  late final ValueNotifier<bool> notifyFavLive = createSetting<bool>(
    key: 'notifyFavLive',
    initialValue: true,
  );
  late final ValueNotifier<bool> notifyOwnPosts = createSetting<bool>(
    key: 'notifyOwnPosts',
    initialValue: true,
  );
  // Highest Favourites Live post id the background check has
  // already reported; separate from the in-app watermark so opening
  // the feed does not silence notifications.
  late final ValueNotifier<int> favLiveNotifyWatermark = createSetting(
    key: 'favLiveNotifyWatermark',
    initialValue: 0,
  );
  // JSON map of post id to {favourites, comments} for the user's
  // own uploads, the baseline for own-post activity notifications.
  late final ValueNotifier<String> ownPostStats = createSetting(
    key: 'ownPostStats',
    initialValue: '',
  );

  // Lux1547 v4: mood dial position for Home and search feeds
  // (0 = soft, 1 = wild). The neutral position shows everything.
  late final ValueNotifier<double> moodDial = createSetting<double>(
    key: 'moodDial',
    initialValue: 0.625,
  );

  // Lux1547 v4: colour filter for Home and search feeds. The
  // default colour is black — of course.
  late final ValueNotifier<bool> colourFilterEnabled = createSetting<bool>(
    key: 'colourFilterEnabled',
    initialValue: false,
  );
  late final ValueNotifier<int> colourFilterValue = createSetting(
    key: 'colourFilterValue',
    initialValue: 0xFF000000,
  );
  // JSON map of post id to dominant colour (ARGB) for thumbnails.
  late final ValueNotifier<String> postColourCache = createSetting(
    key: 'postColourCache',
    initialValue: '',
  );

  // Lux1547 v4: double-tap a grid tile to favourite it in place.
  late final ValueNotifier<bool> doubleTapFavourite = createSetting<bool>(
    key: 'doubleTapFavourite',
    initialValue: true,
  );

  // Lux1547 v4: theme studio. Custom themes as a JSON list; the
  // active one's name (empty = stock themes only).
  late final ValueNotifier<String> customThemes = createSetting(
    key: 'customThemes',
    initialValue: '',
  );
  late final ValueNotifier<String> activeCustomTheme = createSetting(
    key: 'activeCustomTheme',
    initialValue: '',
  );

  // Lux1547 v4: per-identity JSON stores for the notebook features.
  late final ValueNotifier<String> tagBundles = createSetting(
    key: 'tagBundles',
    initialValue: '',
  );
  late final ValueNotifier<String> battles = createSetting(
    key: 'battles',
    initialValue: '',
  );
  late final ValueNotifier<String> tournaments = createSetting(
    key: 'tournaments',
    initialValue: '',
  );
  late final ValueNotifier<String> remiShelf = createSetting(
    key: 'remiShelf',
    initialValue: '',
  );
  late final ValueNotifier<String> offlinePacks = createSetting(
    key: 'offlinePacks',
    initialValue: '',
  );
  late final ValueNotifier<String> shelfCache = createSetting(
    key: 'shelfCache',
    initialValue: '',
  );

  // Lux1547 v4: the streak flame (app-level, not per identity).
  late final ValueNotifier<String> streak = createSetting(
    key: 'streak',
    initialValue: '',
  );

  // Lux1547 v4: the active engine of the E621/R34 switcher.
  late final ValueNotifier<String> engine = createSetting(
    key: 'engine',
    initialValue: 'e621',
  );
  // The user's own rule34.xxx API credentials, entered in settings.
  late final ValueNotifier<String> r34UserId = createSetting(
    key: 'r34UserId',
    initialValue: '',
  );
  late final ValueNotifier<String> r34ApiKey = createSetting(
    key: 'r34ApiKey',
    initialValue: '',
  );
  // The user's own rule34.xxx favourites, kept locally (post ids).
  late final ValueNotifier<String> r34Favourites = createSetting(
    key: 'r34Favourites',
    initialValue: '',
  );

  // Lux1547 v4: toy link (Intiface Central / Buttplug). Off until
  // the user enables it in the toy panel.
  late final ValueNotifier<bool> toyEnabled = createSetting<bool>(
    key: 'toyEnabled',
    initialValue: false,
  );
  late final ValueNotifier<String> toyAddress = createSetting(
    key: 'toyAddress',
    initialValue: 'ws://127.0.0.1:12345',
  );
  late final ValueNotifier<double> toyIntensity = createSetting<double>(
    key: 'toyIntensity',
    initialValue: 0.5,
  );
  late final ValueNotifier<bool> toyDriveVideos = createSetting<bool>(
    key: 'toyDriveVideos',
    initialValue: true,
  );

  // Lux1547 v5: Arstar, the on-device AI helper.
  // (v5.7 removed the Hugging Face token setting along with the
  // Gemma engine it served: Arstar's one brain, Qwen3-VL,
  // downloads from an ungated repo and needs no token. A token
  // stored by an older build is simply never read again.)

  // Lux1547 v5.1: Arstar's memory, all stored on-device as JSON:
  // the one persistent conversation thread (rolling summary plus
  // recent messages), the long-term memory lines the user curates
  // on the "What Arstar remembers" page, and any archived
  // conversations from starting fresh. Nothing here is touched
  // by the model download or by app updates.
  late final ValueNotifier<String> arstarThread = createSetting(
    key: 'arstarThread',
    initialValue: '',
  );
  late final ValueNotifier<String> arstarMemories = createSetting(
    key: 'arstarMemories',
    initialValue: '',
  );
  late final ValueNotifier<String> arstarArchives = createSetting(
    key: 'arstarArchives',
    initialValue: '',
  );
  // Keys of auto-learned memory lines the user deleted: a
  // deleted learned fact is never silently re-learned.
  late final ValueNotifier<String> arstarSuppressedLearned = createSetting(
    key: 'arstarSuppressedLearned',
    initialValue: '',
  );

  // Lux1547 v5.7: the Penis Checker's history (date + state +
  // note per check, as JSON). LOCAL-ONLY, NEVER SYNCED: this
  // key is deliberately absent from Lux Sync's setting list in
  // sync_service.dart, whose header names it among the things
  // that never leave the device. The check photos themselves
  // are never stored anywhere.
  late final ValueNotifier<String> arstarCheckerHistory = createSetting(
    key: 'arstarCheckerHistory',
    initialValue: '',
  );
  // Lux1547 v5.6: the last Arstar speed measurement, as JSON
  // ({engine, tps, ttftMs, tokens, at}) — the trial's speed
  // readout, shown on the Arstar page. Device-local.
  late final ValueNotifier<String> arstarLastSpeed = createSetting(
    key: 'arstarLastSpeed',
    initialValue: '',
  );
  // Lux1547 v5.6: the newest app version whose "What's New"
  // dialog this device has already seen. Device-local: every
  // device gets its own one showing.
  late final ValueNotifier<String> lastSeenVersion = createSetting(
    key: 'lastSeenVersion',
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
