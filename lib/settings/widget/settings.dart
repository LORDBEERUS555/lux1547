import 'dart:async';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/lux/widget/sync_section.dart';
import 'package:e1547/lux/widget/theme_studio.dart';
import 'package:e1547/lux/widget/toy_panel.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:local_auth/local_auth.dart';

/// Lux1547 "Premium paw": settings sections are grouped into rounded,
/// elevated cards instead of divider-separated flat lists.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// Lux1547 v4: a small text-entry dialog for the rule34 fields.
Future<void> _editText(
  BuildContext context, {
  required String title,
  required String initial,
  required ValueChanged<String> onSave,
  bool obscure = false,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        obscureText: obscure,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'paste it here'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result != null) onSave(result);
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<Settings>(
      builder: (context, settings, child) => Scaffold(
        appBar: const DefaultAppBar(title: Text('Settings')),
        body: LimitedWidthLayout.builder(
          builder: (context) => ListView(
            primary: true,
            padding: defaultActionListPadding.add(
              LimitedWidthLayout.of(context).padding,
            ),
            children: [
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Account',
              ),
              _SettingsSection(
                children: [
                  Consumer<IdentityClient>(
                    builder: (context, client, child) => IdentityTile(
                      identity: client.identity,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const IdentitiesPage(),
                        ),
                      ),
                      trailing: const Icon(Icons.swap_horiz),
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Lux Sync',
              ),
              const LuxSyncSection(),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'User',
              ),
              _SettingsSection(
                children: [
                  Consumer<Client>(
                    builder: (context, client, child) => ValueListenableBuilder(
                      valueListenable: client.traits,
                      builder: (context, traits, child) => ListTile(
                        title: const Text('Blacklist'),
                        leading: const Icon(Icons.block),
                        subtitle: traits.denylist.isNotEmpty
                            ? Text(
                                '${traits.denylist.join(' ').split(' ').trim().where((e) => e[0] != '-').length} tags blocked',
                              )
                            : null,
                        onTap: () => Navigator.pushNamed(context, '/blacklist'),
                      ),
                    ),
                  ),
                  Consumer<Client>(
                    builder: (context, client, child) => SubStream<int>(
                      create: () => client.follows.count().streamed,
                      keys: [client],
                      builder: (context, snapshot) => ListTile(
                        title: const Text('Follows'),
                        subtitle: snapshot.data != null && snapshot.data != 0
                            ? Text('${snapshot.data} searches followed')
                            : null,
                        leading: const Icon(Icons.person_add),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const FollowEditor(),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Consumer<Client>(
                    builder: (context, client, child) => SubStream<int>(
                      create: () => client.histories.count().streamed,
                      keys: [client],
                      builder: (context, countSnapshot) {
                        int? count = countSnapshot.data;
                        return ValueListenableBuilder(
                          valueListenable: client.traits,
                          builder: (context, traits, child) {
                            bool enabled = traits.writeHistory ?? true;
                            return DividerListTile(
                              title: const Text('History'),
                              subtitle: enabled && count != null
                                  ? Text('$count pages visited')
                                  : null,
                              leading: const Icon(Icons.history),
                              onTap: () =>
                                  Navigator.pushNamed(context, '/history'),
                              onTapSeparated: () => client.traits.value = client
                                  .traits
                                  .value
                                  .copyWith(writeHistory: !enabled),
                              separated: Switch(
                                value: enabled,
                                onChanged: (value) =>
                                    client.traits.value = client.traits.value
                                        .copyWith(writeHistory: value),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Appearance',
              ),
              _SettingsSection(
                children: [
                  ValueListenableBuilder<AppTheme>(
                    valueListenable: settings.theme,
                    builder: (context, value, child) => ListTile(
                      title: const Text('Theme'),
                      subtitle: Text(value.label),
                      leading: const Icon(Icons.brightness_6),
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (context) => SimpleDialog(
                            title: const Text('Theme'),
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: AppTheme.values
                                    .map(
                                      (theme) => ListTile(
                                        title: Text(theme.label),
                                        trailing: Container(
                                          height: 28,
                                          width: 28,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: theme.data.cardColor,
                                            border: Border.all(
                                              color: Theme.of(
                                                context,
                                              ).iconTheme.color!,
                                            ),
                                          ),
                                        ),
                                        onTap: () {
                                          settings.theme.value = theme;
                                          Navigator.of(context).maybePop();
                                        },
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Column(
                    children: [
                      ValueListenableBuilder<int>(
                        valueListenable: settings.tileSize,
                        builder: (context, value, child) => ListTile(
                          title: const Text('Tile size'),
                          subtitle: Text(value.toString()),
                          leading: const Icon(Icons.crop),
                          onTap: () => showDialog(
                            context: context,
                            builder: (context) => RangeDialog(
                              title: const Text('Tile size'),
                              value: NumberRange(value),
                              initialMode: RangeDialogMode.exact,
                              enforceMax: false,
                              canChangeMode: false,
                              division: (300 / 50).round(),
                              min: 100,
                              max: 400,
                              onSubmit: (value) {
                                if (value == null || value.value <= 0) {
                                  return;
                                }
                                settings.tileSize.value = value.value;
                              },
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<GridQuilt>(
                        valueListenable: settings.quilt,
                        builder: (context, value, child) => GridSettingsTile(
                          state: value,
                          onChange: (value) => settings.quilt.value = value,
                        ),
                      ),
                    ],
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.showPostInfo,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Post info'),
                      subtitle: Text(
                        value ? 'info on post tiles' : 'image tiles only',
                      ),
                      secondary: const Icon(Icons.subtitles),
                      value: value,
                      onChanged: (value) => settings.showPostInfo.value = value,
                    ),
                  ),
                  ValueListenableBuilder<Handedness>(
                    valueListenable: settings.handedness,
                    builder: (context, value, child) => HandednessSettingsTile(
                      state: value,
                      onChange: (value) => settings.handedness.value = value,
                    ),
                  ),
                  // Lux1547 v4: the theme studio.
                  ListTile(
                    title: const Text('Theme studio'),
                    subtitle: const Text('colour every part of the app'),
                    leading: const Icon(Icons.colorize),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const ThemeStudioPage(),
                      ),
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Interactions',
              ),
              _SettingsSection(
                children: [
                  if (!Platform.isIOS)
                    ValueListenableBuilder<String?>(
                      valueListenable: settings.downloadPath,
                      builder: (context, value, child) => ListTile(
                        title: const Text('Download location'),
                        subtitle: value != null
                            ? Text(FileDownloader.displayPath(value))
                            : null,
                        leading: const Icon(Icons.folder),
                        onTap: () async {
                          String? result = await FileDownloader.pickDirectory(
                            initial: value,
                          );
                          if (result != null) {
                            unawaited(FileDownloader.forgetDirectory(value));
                            settings.downloadPath.value = result;
                          }
                        },
                      ),
                    ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.upvoteFavs,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Upvote favorites'),
                      subtitle: Text(
                        value ? 'upvote and favorite' : 'favorite only',
                      ),
                      secondary: const Icon(Icons.arrow_upward),
                      value: value,
                      onChanged: (value) => settings.upvoteFavs.value = value,
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.swipeToClose,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Swipe to close'),
                      subtitle: Text(
                        value
                            ? 'drag down to close'
                            : 'buttons and back gesture',
                      ),
                      secondary: const Icon(Icons.swipe_down),
                      value: value,
                      onChanged: (value) => settings.swipeToClose.value = value,
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.muteVideos,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Video volume'),
                      subtitle: Text(value ? 'muted' : 'with sound'),
                      secondary: Icon(
                        value ? Icons.volume_off : Icons.volume_up,
                      ),
                      value: value,
                      onChanged: (value) => settings.muteVideos.value = value,
                    ),
                  ),
                  ValueListenableBuilder<VideoResolution>(
                    valueListenable: settings.videoResolution,
                    builder: (context, value, child) => ListTile(
                      title: const Text('Video resolution'),
                      subtitle: Text(value.title),
                      leading: const Icon(Icons.video_settings),
                      onTap: () => showDialog(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: const Text('Video resolution'),
                          children: VideoResolution.values
                              .map(
                                (resolution) => ListTile(
                                  title: Text(resolution.title),
                                  onTap: () {
                                    settings.videoResolution.value = resolution;
                                    Navigator.of(context).maybePop();
                                  },
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.videoQualityWarning,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('High-quality video warning'),
                      subtitle: Text(
                        value
                            ? 'warn before playing heavy videos'
                            : 'never warn',
                      ),
                      secondary: const Icon(Icons.warning_amber),
                      value: value,
                      onChanged: (value) =>
                          settings.videoQualityWarning.value = value,
                    ),
                  ),
                  // Lux1547 v4: double-tap to favourite.
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.doubleTapFavourite,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Double-tap favourite'),
                      subtitle: Text(
                        value
                            ? 'double-tap a tile to favourite it'
                            : 'tiles open on tap only',
                      ),
                      secondary: const Icon(Icons.favorite),
                      value: value,
                      onChanged: (value) =>
                          settings.doubleTapFavourite.value = value,
                    ),
                  ),
                  // Lux1547 v4: the toy panel.
                  ListTile(
                    title: const Text('Toy link'),
                    subtitle: const Text('Lovense toys via Intiface Central'),
                    leading: const Icon(Icons.vibration),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const ToyPanelPage(),
                      ),
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Notifications',
              ),
              // Lux1547 v4: per-source background notifications.
              _SettingsSection(
                children: [
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.notifySubscriptions,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Subscriptions'),
                      subtitle: const Text('new posts for followed tags'),
                      secondary: const Icon(Icons.person_add),
                      value: value,
                      onChanged: (value) =>
                          settings.notifySubscriptions.value = value,
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.notifyFavLive,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('Favourites Live'),
                      subtitle: const Text(
                        'new posts from your favourite artists and tags',
                      ),
                      secondary: const Icon(Icons.stream),
                      value: value,
                      onChanged: (value) =>
                          settings.notifyFavLive.value = value,
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.notifyOwnPosts,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('My posts'),
                      subtitle: const Text(
                        'favourites and comments on your uploads',
                      ),
                      secondary: const Icon(Icons.upload),
                      value: value,
                      onChanged: (value) =>
                          settings.notifyOwnPosts.value = value,
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'rule34',
              ),
              // Lux1547 v4: the user's own rule34.xxx API credentials.
              _SettingsSection(
                children: [
                  ValueListenableBuilder<String>(
                    valueListenable: settings.r34UserId,
                    builder: (context, value, child) => ListTile(
                      title: const Text('User ID'),
                      subtitle: Text(value.isEmpty ? 'not set' : value),
                      leading: const Icon(Icons.person),
                      onTap: () => _editText(
                        context,
                        title: 'rule34 user id',
                        initial: value,
                        onSave: (text) => settings.r34UserId.value = text,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: settings.r34ApiKey,
                    builder: (context, value, child) => ListTile(
                      title: const Text('API key'),
                      subtitle: Text(
                        value.isEmpty ? 'not set' : 'saved on this device',
                      ),
                      leading: const Icon(Icons.key),
                      onTap: () => _editText(
                        context,
                        title: 'rule34 API key',
                        initial: value,
                        obscure: true,
                        onSave: (text) => settings.r34ApiKey.value = text,
                      ),
                    ),
                  ),
                  const ListTile(
                    subtitle: Text(
                      'From rule34.xxx → My Account → Options → API '
                      'Access. Stored only on this device.',
                    ),
                  ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Security',
              ),
              _SettingsSection(
                children: [
                  if (PlatformCapabilities.hasSecureDisplay)
                    ValueListenableBuilder<bool>(
                      valueListenable: settings.secureDisplay,
                      builder: (context, value, child) => SwitchListTile(
                        title: const Text('Secure display'),
                        subtitle: Text(
                          value ? 'screen protected' : 'screen visible',
                        ),
                        secondary: const Icon(Icons.stop_screen_share_outlined),
                        value: value,
                        onChanged: (value) =>
                            settings.secureDisplay.value = value,
                      ),
                    ),
                  if (Platform.isAndroid)
                    ValueListenableBuilder<bool>(
                      valueListenable: settings.incognitoKeyboard,
                      builder: (context, value, child) => SwitchListTile(
                        title: const Text('Incognito keyboard'),
                        subtitle: Text(value ? 'enabled' : 'disabled'),
                        secondary: const Icon(Icons.keyboard),
                        value: value,
                        onChanged: (value) =>
                            settings.incognitoKeyboard.value = value,
                      ),
                    ),
                  ValueListenableBuilder<String?>(
                    valueListenable: settings.appPin,
                    builder: (context, value, child) => SwitchListTile(
                      title: const Text('PIN lock'),
                      subtitle: Text(
                        value != null ? 'PIN enabled' : 'PIN disabled',
                      ),
                      secondary: const Icon(Icons.pin),
                      value: value != null,
                      onChanged: (value) async {
                        if (value) {
                          String? pin = await choosePin(context);
                          if (pin != null) {
                            settings.appPin.value = pin;
                          }
                        } else {
                          settings.appPin.value = null;
                        }
                      },
                    ),
                  ),
                  SubFuture<bool>(
                    create: () => LocalAuthentication()
                        .getAvailableBiometrics()
                        .then((e) => e.isNotEmpty),
                    builder: (context, snapshot) =>
                        ValueListenableBuilder<bool>(
                          valueListenable: settings.biometricAuth,
                          builder: (context, value, child) => SwitchListTile(
                            title: const Text('Biometric lock'),
                            subtitle: Text(
                              value
                                  ? 'biometrics enabled'
                                  : 'biometrics disabled',
                            ),
                            secondary: const Icon(Icons.fingerprint),
                            value: value,
                            onChanged: (snapshot.data ?? false)
                                ? (value) =>
                                      settings.biometricAuth.value = value
                                : null,
                          ),
                        ),
                  ),
                  // Lux1547 v2: launcher disguise. Swaps the launcher
                  // identity to a working Weather app; the real app is
                  // reached from the weather screen's hidden gesture.
                  if (Platform.isAndroid)
                    ValueListenableBuilder<bool>(
                      valueListenable: settings.disguiseWeather,
                      builder: (context, value, child) => SwitchListTile(
                        title: const Text('Disguise as Weather'),
                        subtitle: Text(
                          value
                              ? 'launcher shows Weather'
                              : 'launcher shows Lux1547',
                        ),
                        secondary: const Icon(Icons.wb_sunny),
                        value: value,
                        onChanged: (value) async {
                          settings.disguiseWeather.value = value;
                          await LauncherIdentity.setDisguised(value);
                        },
                      ),
                    ),
                ],
              ),
              const SectionHeader(
                indent: SectionHeader.listTileIndent,
                title: 'Development',
              ),
              _SettingsSection(
                children: [
                  ValueListenableBuilder<bool>(
                    valueListenable: settings.showDev,
                    builder: (context, value, child) {
                      if (!value) return const SizedBox();
                      return SwitchListTile(
                        title: const Text('Developer mode'),
                        subtitle: Text(
                          value ? 'options shown' : 'options hidden',
                        ),
                        secondary: const Icon(Icons.bug_report),
                        value: value,
                        onChanged: (value) => settings.showDev.value = value,
                      );
                    },
                  ),
                  if (context.watch<Logs?>() != null) ...[
                    Consumer<LogErrors>(
                      builder: (context, errors, child) => ListTile(
                        leading: const Icon(Icons.format_list_numbered),
                        title: const Text('Logs'),
                        subtitle: errors.isEmpty
                            ? null
                            : Text('${errors.length} errors logged'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const LogsPage(),
                          ),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.storage),
                      title: const Text('Database'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const DatabaseManagementPage(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
