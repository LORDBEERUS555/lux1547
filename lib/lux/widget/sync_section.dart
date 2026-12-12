import 'package:e1547/lux/data/sync_service.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Lux1547 v5.5: the Lux Sync card on the settings page.
///
/// Shows whether this device is signed in to sync, which
/// Google account it syncs through, and when it last synced —
/// with sign in / sync now / sign out actions. Sync itself runs
/// on its own (on launch and after changes); this card is the
/// window onto it, not the engine.
class LuxSyncSection extends StatelessWidget {
  const LuxSyncSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LuxSyncService>(
      builder: (context, sync, child) {
        final theme = Theme.of(context);
        return Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sync.status == SyncStatus.notConfigured)
                const ListTile(
                  leading: Icon(Icons.sync_disabled),
                  title: Text('Lux Sync'),
                  subtitle: Text('Sync is not set up in this build yet.'),
                )
              else if (!sync.signedIn && sync.status != SyncStatus.syncing) ...[
                ListTile(
                  leading: const Icon(Icons.cloud_off),
                  title: const Text('Lux Sync'),
                  subtitle: Text(
                    sync.statusMessage ??
                        'Keep phone and PC in step: settings, '
                            'follows, the From Remi shelf and '
                            'Arstar, synced through your Google '
                            'Drive.',
                  ),
                  onTap: () => sync.signIn(),
                ),
                ListTile(
                  leading: const Icon(Icons.login),
                  title: const Text('Sign in with Google'),
                  onTap: () => sync.signIn(),
                ),
              ] else ...[
                ListTile(
                  leading: const Icon(Icons.cloud_done),
                  title: const Text('Lux Sync'),
                  subtitle: Text(
                    [
                      if (sync.accountEmail != null) sync.accountEmail!,
                      if (sync.status == SyncStatus.error &&
                          sync.statusMessage != null)
                        sync.statusMessage!
                      else if (sync.lastSyncedAt != null)
                        'Last synced ${DateFormat('MMM d, h:mm a').format(sync.lastSyncedAt!)}',
                    ].join('\n'),
                  ),
                  subtitleTextStyle: sync.status == SyncStatus.error
                      ? TextStyle(color: theme.colorScheme.error)
                      : null,
                ),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text('Sync now'),
                  enabled: sync.status != SyncStatus.syncing,
                  trailing: sync.status == SyncStatus.syncing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: () => sync.syncNow(),
                ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sign out'),
                  onTap: () => sync.signOut(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
