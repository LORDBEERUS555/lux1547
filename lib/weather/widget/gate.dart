import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';

/// Lux1547 v2: the disguise gate. When the app was launched through
/// the Weather launcher entry and the disguise setting is on, the
/// weather screen covers the whole app until the hidden corner-tap
/// pattern unlocks it — at which point the real app (including its
/// PIN/biometric lock, when enabled) takes over as usual.
class DisguiseGate extends StatefulWidget {
  const DisguiseGate({super.key, required this.child});

  final Widget child;

  @override
  State<DisguiseGate> createState() => _DisguiseGateState();
}

class _DisguiseGateState extends State<DisguiseGate> {
  bool? _disguised;
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final entry = await LauncherIdentity.entryPoint();
    if (!mounted) return;
    setState(() {
      _disguised =
          entry == 'weather' && context.read<Settings>().disguiseWeather.value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final disguised = _disguised;
    if (disguised == null) {
      // Neutral splash while the entry point is checked: no logo, no
      // text, nothing that hints at what this app is.
      return const Scaffold(
        backgroundColor: Color(0xFF10131A),
        body: SizedBox.expand(),
      );
    }
    if (disguised && !_unlocked) {
      return WeatherScreen(onUnlock: () => setState(() => _unlocked = true));
    }
    return widget.child;
  }
}
