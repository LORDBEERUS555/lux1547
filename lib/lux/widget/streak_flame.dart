import 'package:e1547/app/app.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: keeps the streak flame current. Opening the app on
/// a day lights it for that day; the touch happens once, here.
class LuxConnector extends StatefulWidget {
  const LuxConnector({super.key, required this.child});

  final Widget child;

  @override
  State<LuxConnector> createState() => _LuxConnectorState();
}

class _LuxConnectorState extends State<LuxConnector> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final settings = context.read<Settings>();
      final streak = StreakState.decode(settings.streak.value);
      final touched = streak.touch(DateTime.now());
      if (touched != streak) {
        settings.streak.value = touched.encode();
      }
      // Lux1547 v5.5: attach Lux Sync to the app's settings and
      // database, then run the launch sync. Quiet by design:
      // signed out or offline, it simply does nothing.
      final sync = context.read<LuxSyncService>();
      await sync.attach(
        settings: settings,
        database: context.read<AppStorage>().sqlite,
      );
      await sync.syncNow();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Lux1547 v4: the streak flame, shown in the drawer header.
/// Lit (orange) while the streak is alive, grey when it is out;
/// the number is the count of days opened in a row.
class StreakFlame extends StatelessWidget {
  const StreakFlame({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.streak,
      builder: (context, raw, child) {
        final streak = StreakState.decode(raw);
        final lit = streak.isLit(DateTime.now());
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_fire_department,
              size: 18,
              color: lit ? Colors.orange : Colors.white38,
            ),
            const SizedBox(width: 4),
            Text(
              '${streak.count}',
              style: TextStyle(
                color: lit ? Colors.orange : Colors.white38,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        );
      },
    );
  }
}
