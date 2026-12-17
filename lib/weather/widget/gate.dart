import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';

/// Whether this session entered through the Weather disguise. The
/// lock screen reads it to present the weather-styled PIN pad (sky
/// elements instead of dots) instead of the ordinary one, so the
/// whole unlock flow stays in costume.
class DisguiseSession extends InheritedWidget {
  const DisguiseSession({
    super.key,
    required this.weatherEntry,
    required super.child,
  });

  final bool weatherEntry;

  static DisguiseSession? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DisguiseSession>();

  @override
  bool updateShouldNotify(DisguiseSession oldWidget) =>
      weatherEntry != oldWidget.weatherEntry;
}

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
      return const DisguiseSession(
        weatherEntry: false,
        child: Scaffold(
          backgroundColor: Color(0xFF10131A),
          body: SizedBox.expand(),
        ),
      );
    }
    if (disguised && !_unlocked) {
      return DisguiseSession(
        weatherEntry: true,
        child: WeatherScreen(onUnlock: () => setState(() => _unlocked = true)),
      );
    }
    return DisguiseSession(weatherEntry: disguised, child: widget.child);
  }
}
