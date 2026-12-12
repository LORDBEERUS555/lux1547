import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/lux/data/arstar_duties.dart';
import 'package:e1547/lux/data/own_posts.dart';
import 'package:e1547/lux/data/shelf.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

const String followsBackgroundTaskKey = 'net.clynamic.e1547.follows';

Future<void> runFollowUpdates({
  required AppStorage storage,
  required FlutterLocalNotificationsPlugin notifications,
  CancelToken? cancelToken,
}) async {
  // this ensures continued scheduling on iOS.
  FollowRepository allFollows = FollowRepository(database: storage.sqlite);
  registerFollowBackgroundTask(allFollows);

  List<Identity> identities = await IdentityClient(
    database: storage.sqlite,
  ).all();

  final clientFactory = ClientFactory();

  for (final identity in identities) {
    TraitsClient traits = TraitsClient(database: storage.sqlite);
    await traits.activate(identity.id);

    final client = clientFactory.create(
      ClientConfig(
        identity: identity,
        traits: traits.notifier,
        storage: storage,
      ),
    );

    await runClientFollowUpdate(
      client: client,
      database: storage.sqlite,
      notifications: notifications,
      cancelToken: cancelToken,
    );
  }

  registerFollowBackgroundTask(allFollows);
}

Future<void> runClientFollowUpdate({
  required Client client,
  required GeneratedDatabase database,
  required FlutterLocalNotificationsPlugin notifications,
  CancelToken? cancelToken,
}) async {
  List<Follow> previous = await client.follows.all(
    query: FollowsQuery(types: [FollowType.notify]),
  );

  cancelToken?.whenCancel.then(
    (_) => client.followServer.currentSync?.cancel(),
  );

  await client.followServer.sync();

  List<Follow> updated = await client.follows.all(
    query: FollowsQuery(types: [FollowType.notify]),
  );

  final BaseCacheManager cache = createFileCache(
    dio: client.dio,
    database: database,
  );

  // Lux1547 v4: the Subscriptions notification source can be
  // muted in settings; the sync above still runs either way, so
  // the in-app Subscriptions feed is untouched.
  final settings = await Settings.getInstance();
  try {
    if (settings.notifySubscriptions.value) {
      await updateFollowNotifications(
        identity: client.identity.id,
        previous: previous,
        updated: updated,
        notifications: notifications,
        cache: cache,
      );
    }
  } finally {
    await cache.dispose();
  }

  await runLuxBackgroundChecks(
    client: client,
    settings: settings,
    notifications: notifications,
  );
}

/// Lux1547 v4: the two new background notification sources —
/// Favourites Live (new posts past a dedicated watermark) and
/// activity on the user's own uploads (favourites/comments
/// growth against a stored baseline). First sightings only set
/// the baselines; they never notify.
Future<void> runLuxBackgroundChecks({
  required Client client,
  required Settings settings,
  required FlutterLocalNotificationsPlugin notifications,
}) async {
  final Logger logger = Logger('LuxNotifications', {
    'identity': client.identity.id,
  });
  final username = client.identity.username;
  if (username == null) return;

  if (settings.notifyFavLive.value) {
    try {
      final stored = FavLiveSources.decode(settings.favLiveSources.value);
      final sources = stored.isEmpty
          ? await deriveFavLiveSources(client, username)
          : stored;
      if (!sources.isEmpty) {
        final query = '( ${sources.query} )';
        final posts = await client.posts.page(
          query: PostParams(tags: query).toQuery(),
          limit: 20,
        );
        if (posts.isNotEmpty) {
          final newest = posts.map((post) => post.id).max;
          final watermark = settings.favLiveNotifyWatermark.value;
          final fresh = posts.where((post) => post.id > watermark).length;
          if (watermark != 0 && fresh > 0) {
            await notifications.show(
              id: 0x4C5558,
              title: 'Favourites Live',
              body: fresh == 1 ? 'has a new post!' : 'has $fresh new posts!',
              notificationDetails: _luxNotificationDetails(),
              payload: json.encode(
                NotificationPayload(
                  identity: client.identity.id,
                  type: 'follow',
                  query: {'tags': query},
                  id: fresh == 1 ? newest : null,
                ),
              ),
            );
            logger.info('Notified: Favourites Live {count}', {'count': fresh});
          }
          if (newest > watermark) {
            settings.favLiveNotifyWatermark.value = newest;
          }
        }
      }
    } on Exception catch (e, s) {
      logger.warn('Favourites Live check failed', null, e, s);
    }
  }

  if (settings.notifyOwnPosts.value) {
    try {
      final uploads = await client.posts.page(
        query: PostParams(tags: 'user:$username').toQuery(),
        limit: 50,
      );
      final current = <int, OwnPostStats>{
        for (final post in uploads)
          post.id: OwnPostStats(
            favourites: post.favCount,
            comments: post.commentCount,
          ),
      };
      final diff = diffOwnPosts(
        decodeOwnPostStats(settings.ownPostStats.value),
        current,
      );
      settings.ownPostStats.value = encodeOwnPostStats(diff.baseline);
      for (final activity in diff.activity) {
        final parts = [
          if (activity.newFavourites > 0)
            '+${activity.newFavourites} favourites',
          if (activity.newComments > 0) '+${activity.newComments} comments',
        ];
        await notifications.show(
          id: 1000000 + activity.postId,
          title: 'Your post #${activity.postId}',
          body: parts.join(' · '),
          notificationDetails: _luxNotificationDetails(),
          payload: json.encode(
            NotificationPayload(
              identity: client.identity.id,
              type: 'follow',
              query: {'tags': 'user:$username'},
              id: activity.postId,
            ),
          ),
        );
        logger.info('Notified: own post {id} {body}', {
          'id': activity.postId,
          'body': parts.join(' · '),
        });
      }
    } on Exception catch (e, s) {
      logger.warn('Own posts check failed', null, e, s);
    }
  }

  // Lux1547 v5 (Arstar): pre-build Today's Shelf inside this
  // hourly task, so it is already waiting when the user opens the
  // app in the early morning. Skips when today's shelf is cached.
  try {
    final now = DateTime.now();
    final cache = ShelfCache.decode(settings.shelfCache.value);
    if (!cache.isFor(now)) {
      await buildShelf(client, settings, now);
      logger.info('Pre-built Today\'s Shelf');
    }
  } on Exception catch (e, s) {
    logger.warn('Shelf warm-up failed', null, e, s);
  }

  // Lux1547 v5.1 (Arstar): one behavioural learning pass in the
  // same hourly task, so Arstar's auto-learned memory stays
  // current even when the Arstar page is not opened. All
  // on-device, from data the app already fetches.
  try {
    if (await runArstarLearning(client, settings)) {
      logger.info('Arstar learned new memory lines');
    }
  } on Exception catch (e, s) {
    logger.warn('Arstar learning failed', null, e, s);
  }
}

NotificationDetails _luxNotificationDetails() {
  return const NotificationDetails(
    android: AndroidNotificationDetails(
      'lux_updates',
      'Lux updates',
      channelDescription: 'Favourites Live and activity on your own posts',
      groupKey: followsBackgroundTaskKey,
    ),
    iOS: DarwinNotificationDetails(threadIdentifier: followsBackgroundTaskKey),
  );
}

Future<void> updateFollowNotifications({
  required int identity,
  required List<Follow> previous,
  required List<Follow> updated,
  required FlutterLocalNotificationsPlugin notifications,
  required BaseCacheManager cache,
}) async {
  final Logger logger = Logger('FollowNotifications', {'identity': identity});

  Map<Follow, int> updates = {};
  List<Follow> seen = [];

  for (final update in updated) {
    Follow? old = previous.firstWhereOrNull((e) => e.tags == update.tags);
    if (old == null) continue;
    int previousUnseen = old.unseen ?? 0;
    int nextUnseen = update.unseen ?? 0;
    if (previousUnseen < nextUnseen) {
      updates[update] = nextUnseen - previousUnseen;
    } else if (previousUnseen > 0 && nextUnseen <= 0) {
      seen.add(update);
    }
  }

  for (final MapEntry(key: follow, value: unseen) in updates.entries) {
    String? thumbnail = follow.thumbnail;
    String? picture;
    if (thumbnail != null) {
      try {
        picture = (await cache.getSingleFile(thumbnail)).path;
      } on Exception catch (e, s) {
        logger.warn(
          'Failed to load thumbnail for {tags}',
          {'tags': follow.tags},
          e,
          s,
        );
      }
    }

    logger.debug('{tags} has {unseen} new posts', {
      'tags': follow.tags,
      'unseen': unseen,
    });

    NotificationDetails notificationDetails = _createNotificationDetails(
      thumbnailPath: picture,
    );

    String title = follow.name;
    String description = 'has $unseen new posts!';
    if (unseen == 1) {
      description = 'has a new post!';
    }

    await notifications.show(
      id: follow.id,
      title: title,
      body: description,
      notificationDetails: notificationDetails,
      payload: json.encode(
        NotificationPayload(
          identity: identity,
          type: 'follow',
          query: {'tags': follow.tags},
          id: unseen == 1 ? follow.latest : null,
        ),
      ),
    );

    if (Platform.isAndroid) {
      List<ActiveNotification> active = await notifications
          .getActiveNotifications();

      List<ActiveNotification> grouped = active
          .where((e) => e.groupKey == followsBackgroundTaskKey)
          .toList();

      if (grouped.length > 3) {
        NotificationDetails notificationDetails = _createNotificationDetails(
          summary: true,
        );
        await notifications.show(
          id: followsBackgroundTaskKey.hashCode,
          title: 'New posts!',
          notificationDetails: notificationDetails,
          payload: json.encode(
            NotificationPayload(identity: identity, type: 'follow'),
          ),
        );
      } else {
        notifications.cancel(id: followsBackgroundTaskKey.hashCode);
      }
    }

    logger.info('Notified: {title} {body}', {
      'title': title,
      'body': description,
    });
  }

  for (final follow in seen) {
    notifications.cancel(id: follow.id);
  }
}

NotificationDetails _createNotificationDetails({
  String? thumbnailPath,
  bool? summary,
}) {
  return NotificationDetails(
    android: AndroidNotificationDetails(
      'follows',
      'Followed Tags',
      channelDescription: 'Notifications for tags you are following',
      largeIcon: thumbnailPath != null
          ? FilePathAndroidBitmap(thumbnailPath)
          : null,
      styleInformation: thumbnailPath != null
          ? BigPictureStyleInformation(
              FilePathAndroidBitmap(thumbnailPath),
              hideExpandedLargeIcon: true,
            )
          : null,
      groupKey: followsBackgroundTaskKey,
      setAsGroupSummary: summary ?? false,
    ),
    iOS: DarwinNotificationDetails(
      threadIdentifier: followsBackgroundTaskKey,
      attachments: [
        if (thumbnailPath != null) DarwinNotificationAttachment(thumbnailPath),
      ],
    ),
  );
}
