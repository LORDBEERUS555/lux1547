import 'package:e1547/follow/follow.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/task/task.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

const String _drawerSearchGroup = 'search';
const String _drawerFollowsGroup = 'follows';
const String _drawerCollectionsGroup = 'collections';
const String _drawerSettingsGroup = 'settings';

/// Lux1547 v4: engine gates for the E621/R34 switcher. The drawer
/// reads the persisted engine when it builds; switching engines
/// navigates to the other side's home, so the drawer is rebuilt
/// with the new value.
bool _onE621(BuildContext context) =>
    context.read<Settings>().engine.value != 'r34';
bool _onR34(BuildContext context) =>
    context.read<Settings>().engine.value == 'r34';

final List<RouterDrawerDestination> rootDestintations = [
  NamedRouterDrawerDestination(
    path: '/engine',
    name: 'Switch engine',
    icon: const Icon(Icons.swap_horiz),
    builder: (context) => const EngineSwitchPage(),
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/',
    name: 'Home',
    icon: const Icon(Icons.home),
    builder: (context) => const HomePage(),
    unique: true,
    visible: _onE621,
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/r34',
    name: 'rule34',
    icon: const Icon(Icons.explicit),
    builder: (context) => const R34HomePage(),
    unique: true,
    visible: _onR34,
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/art-tips',
    name: 'Art Tips',
    icon: const Icon(Icons.school),
    // Lux1547 v5: the plain `tutorial` search was not a tutorial
    // feed at all — on e621 `tutorial` is aliased to the general
    // `how-to` tag (alias active since 2015), whose 793 posts are
    // full of meme and comic "how-tos". Searching `how-to` directly
    // with the noise tags excluded keeps 568 of the 793 posts and
    // drops every comic/meme/humor/parody post (verified against
    // the live tag set, December 2026).
    builder: (context) => const PostsPage(
      params: PostParams(tags: 'how-to -comic -meme -humor -parody'),
    ),
    visible: _onE621,
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/hot',
    name: 'Hot',
    icon: const Icon(Icons.whatshot),
    builder: (context) => const HotPage(),
    unique: true,
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/search',
    name: 'Search',
    icon: const Icon(Icons.search),
    builder: (context) => const PostsPage(),
    group: _drawerSearchGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/favorites',
    name: 'Favorites',
    icon: const Icon(Icons.favorite),
    builder: (context) => const FavPage(),
    unique: true,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/timeline',
    name: 'Timeline',
    icon: const Icon(Icons.feed),
    builder: (context) => const FollowsTimelinePage(),
    unique: true,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/subscriptions',
    name: 'Subscriptions',
    icon: const Icon(Icons.person_add),
    builder: (context) => const FollowsSubscriptionsPage(),
    unique: true,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/favourites-live',
    name: 'Favourites Live',
    icon: const Icon(Icons.stream),
    builder: (context) => const FavouritesLivePage(),
    unique: true,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/r34/favourites',
    name: 'rule34 favourites',
    icon: const Icon(Icons.favorite),
    builder: (context) => const R34FavouritesPage(),
    unique: true,
    visible: _onR34,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/arstar',
    name: 'Arstar',
    icon: const Icon(Icons.auto_awesome),
    builder: (context) => const ArstarPage(),
    unique: true,
    visible: _onE621,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/todays-shelf',
    name: "Today's shelf",
    icon: const Icon(Icons.local_library),
    builder: (context) => const TodaysShelfPage(),
    unique: true,
    visible: _onE621,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/from-remi',
    name: 'From Remi',
    icon: const Icon(Icons.mail),
    builder: (context) => const FromRemiPage(),
    unique: true,
    visible: _onE621,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/hidden-gems',
    name: 'Hidden gems',
    icon: const Icon(Icons.diamond),
    builder: (context) => const HiddenGemsPage(),
    unique: true,
    visible: _onE621,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/battles',
    name: 'Battles',
    icon: const Icon(Icons.sports_kabaddi),
    builder: (context) => const BattlesPage(),
    unique: true,
    visible: _onE621,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/bookmarks',
    name: 'Bookmarks',
    icon: const Icon(Icons.bookmark),
    builder: (context) => const FollowsBookmarkPage(),
    unique: true,
    group: _drawerFollowsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/pools',
    name: 'Pools',
    icon: const Icon(Icons.collections),
    builder: (context) => const PoolsPage(),
    unique: true,
    group: _drawerCollectionsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/offline-packs',
    name: 'Offline packs',
    icon: const Icon(Icons.luggage),
    builder: (context) => const OfflinePacksPage(),
    unique: true,
    visible: _onE621,
    group: _drawerCollectionsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/download-doctor',
    name: 'Download doctor',
    icon: const Icon(Icons.health_and_safety),
    builder: (context) => const DownloadDoctorPage(),
    unique: true,
    visible: _onE621,
    group: _drawerCollectionsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/forum',
    name: 'Forum',
    icon: const Icon(Icons.forum),
    builder: (context) => const TopicsPage(),
    unique: true,
    group: _drawerCollectionsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/history',
    name: 'History',
    icon: const Icon(Icons.history),
    builder: (context) => const HistoriesPage(),
    group: _drawerSettingsGroup,
  ),
  RouterDrawerDestination(
    path: '/blacklist',
    builder: (context) => const DenyListPage(),
  ),
  NamedRouterDrawerDestination(
    path: '/tasks',
    name: 'Tasks',
    icon: const Icon(Icons.task_alt),
    builder: (context) => const TasksPage(),
    enabled: _nonRecursive<TasksPage>,
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/settings',
    name: 'Settings',
    icon: const Icon(Icons.settings),
    builder: (context) => const SettingsPage(),
    enabled: _nonRecursive<SettingsPage>,
    group: _drawerSettingsGroup,
  ),
  NamedRouterDrawerDestination(
    path: '/about',
    name: 'About',
    icon: const DrawerUpdateIcon(),
    builder: (context) => const AboutPage(),
    group: _drawerSettingsGroup,
  ),
];

bool _nonRecursive<T extends Widget>(BuildContext context) =>
    context.findAncestorWidgetOfExactType<T>() == null;
