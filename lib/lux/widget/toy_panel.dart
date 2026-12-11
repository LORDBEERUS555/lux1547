import 'dart:async';

import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Lux1547 v4: the toy panel. Connects to Intiface Central
/// (Buttplug.io) on the user's own network — the local route that
/// drives Lovense toys — and only ever runs when the user turns
/// it on here.
class ToyPanelPage extends StatelessWidget {
  const ToyPanelPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    final toy = context.watch<ToyService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Toy link')),
      body: ListView(
        children: [
          const ListTile(
            subtitle: Text(
              'Drives Lovense toys through Intiface Central '
              '(Buttplug.io) running on your own network. Start '
              'Intiface, connect your toy there, then connect here. '
              'Nothing runs until you turn this on.',
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.power_settings_new),
            title: const Text('Toy link'),
            subtitle: Text(
              settings.toyEnabled.value ? 'On' : 'Off — nothing connects',
            ),
            value: settings.toyEnabled.value,
            onChanged: (value) async {
              settings.toyEnabled.value = value;
              if (!value && toy.isConnected) {
                await toy.disconnect();
              }
            },
          ),
          if (settings.toyEnabled.value) ...[
            ListTile(
              leading: const Icon(Icons.wifi),
              title: const Text('Intiface address'),
              subtitle: Text(settings.toyAddress.value),
              trailing: const Icon(Icons.edit),
              onTap: () => _editAddress(context, settings),
            ),
            ListTile(
              leading: Icon(
                toy.isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
              ),
              title: Text(switch (toy.status) {
                ToyStatus.connected => 'Connected',
                ToyStatus.connecting => 'Connecting…',
                ToyStatus.error => 'Connection failed',
                ToyStatus.disconnected => 'Not connected',
              }),
              subtitle: Text(
                toy.error ??
                    (toy.devices.isEmpty
                        ? 'No toy found yet'
                        : toy.devices.join(', ')),
              ),
              trailing: toy.isConnected
                  ? TextButton(
                      onPressed: () => unawaited(toy.disconnect()),
                      child: const Text('Disconnect'),
                    )
                  : TextButton(
                      onPressed: () =>
                          unawaited(toy.connect(settings.toyAddress.value)),
                      child: const Text('Connect'),
                    ),
            ),
            ListTile(
              leading: const Icon(Icons.vibration),
              title: const Text('Intensity'),
              subtitle: Text('${(settings.toyIntensity.value * 100).round()}%'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Slider(
                value: settings.toyIntensity.value,
                onChanged: toy.isConnected
                    ? (value) {
                        settings.toyIntensity.value = value;
                        toy.setIntensity(value);
                      }
                    : null,
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.movie),
              title: const Text('Videos drive the toy'),
              subtitle: const Text(
                'While a video post plays, the toy runs at the '
                'intensity above; pausing stops it.',
              ),
              value: settings.toyDriveVideos.value,
              onChanged: (value) => settings.toyDriveVideos.value = value,
            ),
            ListTile(
              title: const Text('Stop everything'),
              leading: const Icon(Icons.stop_circle),
              onTap: toy.isConnected ? () => toy.setIntensity(0) : null,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _editAddress(BuildContext context, Settings settings) async {
    final controller = TextEditingController(text: settings.toyAddress.value);
    final address = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Intiface address'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'ws://127.0.0.1:12345'),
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
    if (address != null && address.isNotEmpty) {
      settings.toyAddress.value = address;
    }
  }
}

/// Lux1547 v4: while a video post plays, the toy runs at the
/// user's baseline intensity; pausing (or leaving) stops it. Only
/// active when the toy link is on, connected, and video drive is
/// enabled. Mirrors [VideoQualityGuard]'s player wiring.
class ToyDriveConnector extends StatefulWidget {
  const ToyDriveConnector({super.key, required this.post, required this.child});

  final Post post;
  final Widget child;

  @override
  State<ToyDriveConnector> createState() => _ToyDriveConnectorState();
}

class _ToyDriveConnectorState extends State<ToyDriveConnector> {
  Player? _player;
  StreamSubscription<bool>? _subscription;
  bool _driving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = widget.post.getVideo(context);
    if (player == _player) return;
    _subscription?.cancel();
    _player = player;
    _subscription = player?.stream.playing.listen(_onPlaying);
  }

  void _onPlaying(bool playing) {
    final settings = context.read<Settings>();
    if (!settings.toyEnabled.value || !settings.toyDriveVideos.value) return;
    final toy = context.read<ToyService>();
    if (!toy.isConnected) return;
    if (playing && !_driving) {
      _driving = true;
      toy.setIntensity(settings.toyIntensity.value);
    } else if (!playing && _driving) {
      _driving = false;
      toy.setIntensity(0);
    }
  }

  @override
  void dispose() {
    if (_driving) {
      final toy = context.read<ToyService>();
      toy.setIntensity(0);
    }
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
