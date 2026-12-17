import 'dart:async';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lux1547 v2: the Weather disguise screen. A plain, working weather
/// app for Fort St. James, BC — current conditions and a short
/// forecast, straight from Open-Meteo. Offline it shows the last
/// fetched report, or a simple no-connection state.
///
/// The real app is reached by tapping the four corners of the screen
/// in order — top-left, top-right, bottom-right, bottom-left. A wrong
/// tap resets the sequence silently; nothing on screen hints that a
/// pattern exists. The only guide is hidden in the flock of little
/// birds perched around the scene: the one at the next corner to tap
/// is restless — it hops and pecks every few seconds while the rest
/// sit still — and the fidget moves corner to corner as the sequence
/// advances. To anyone else it is just birds being birds.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key, required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  static const List<int> _sequence = [0, 1, 2, 3];

  /// A half-finished sequence forgives itself after this long, and
  /// the fidget quietly returns to the first corner's bird.
  static const Duration _abandonAfter = Duration(seconds: 6);

  int _progress = 0;
  Timer? _resetTimer;
  Timer? _refreshTimer;

  WeatherReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    // The scene follows the real weather as it changes: re-fetch
    // while the screen sits open so clouds, rain and light never go
    // stale.
    _refreshTimer = Timer.periodic(const Duration(minutes: 10), (_) => _load());
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = context.read<Settings>();
    final fetched = await WeatherService.fetch();
    if (!mounted) return;
    setState(() {
      _report = fetched ?? WeatherReport.decode(settings.weatherCache.value);
      _loading = false;
    });
    if (fetched != null) {
      settings.weatherCache.value = fetched.encode();
    }
  }

  void _cornerTap(int corner) {
    if (corner == _sequence[_progress]) {
      // Only Mal can feel this: a faint tick confirms the tap landed
      // and the fidget moving to the next corner's bird confirms it
      // was the right corner.
      HapticFeedback.selectionClick();
      _progress += 1;
      if (_progress == _sequence.length) {
        _resetTimer?.cancel();
        _progress = 0;
        widget.onUnlock();
        return;
      }
    } else {
      _progress = corner == _sequence.first ? 1 : 0;
    }
    setState(() {});
    _resetTimer?.cancel();
    if (_progress > 0) {
      _resetTimer = Timer(_abandonAfter, () {
        if (mounted) setState(() => _progress = 0);
      });
    }
  }

  /// One perched bird of the flock. [guide] marks the single
  /// restless bird — the one at the corner the sequence wants next.
  Widget _perchedBird({
    double? left,
    double? right,
    double? top,
    double? bottom,
    bool guide = false,
    bool facingLeft = false,
    required bool isDay,
  }) {
    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      width: 38,
      height: 38,
      child: IgnorePointer(
        child: CornerBird(isDay: isDay, guide: guide, facingLeft: facingLeft),
      ),
    );
  }

  /// The whole flock: a bird perched at every corner plus a couple
  /// elsewhere in the sky, so the guide bird has company to hide in.
  List<Widget> _flock(Size size, bool isDay) {
    const inset = 30.0;
    final next = _sequence[_progress];
    return [
      _perchedBird(left: inset, top: inset, guide: next == 0, isDay: isDay),
      _perchedBird(
        right: inset,
        top: inset,
        guide: next == 1,
        facingLeft: true,
        isDay: isDay,
      ),
      _perchedBird(
        right: inset,
        bottom: inset,
        guide: next == 2,
        facingLeft: true,
        isDay: isDay,
      ),
      _perchedBird(left: inset, bottom: inset, guide: next == 3, isDay: isDay),
      // Decoys: one keeping the sun (or moon) company, one watching
      // from the right-hand sky. Never guides, never anything but
      // scenery.
      _perchedBird(
        left: size.width * 0.64,
        top: size.height * 0.1,
        isDay: isDay,
      ),
      _perchedBird(
        left: size.width * 0.86,
        top: size.height * 0.44,
        facingLeft: true,
        isDay: isDay,
      ),
    ];
  }

  Widget _cornerZone(int corner, Alignment alignment) {
    return Align(
      alignment: alignment,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _cornerTap(corner),
        child: const SizedBox(width: 104, height: 104),
      ),
    );
  }

  String _weekday(DateTime date) => switch (date.weekday) {
    DateTime.monday => 'Mon',
    DateTime.tuesday => 'Tue',
    DateTime.wednesday => 'Wed',
    DateTime.thursday => 'Thu',
    DateTime.friday => 'Fri',
    DateTime.saturday => 'Sat',
    _ => 'Sun',
  };

  String _time(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final now = DateTime.now();
    final isDay = report?.isDay ?? (now.hour >= 7 && now.hour < 19);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: skyGradientColors(report?.code ?? 0, isDay),
          ),
        ),
        child: Stack(
          children: [
            if (report != null)
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 900),
                  child: WeatherScene(
                    key: ValueKey((skyKindForCode(report.code), report.isDay)),
                    code: report.code,
                    isDay: report.isDay,
                    windSpeed: report.windSpeed,
                  ),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  children: [
                    const SizedBox(height: 48),
                    const Text(
                      'Fort St. James',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'British Columbia',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 48),
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    else if (report == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 48),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.cloud_off,
                              color: Colors.white,
                              size: 56,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No connection',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Weather is unavailable right now.',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._reportBody(report),
                    const Spacer(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (report != null)
                          Text(
                            'Updated ${_time(report.fetchedAt)}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 12,
                            ),
                          ),
                        TextButton(
                          onPressed: _loading
                              ? null
                              : () {
                                  setState(() => _loading = true);
                                  _load();
                                },
                          child: const Text(
                            'Refresh',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            // The flock: birds perched all around the scene. The
            // tell is that exactly one of them — the one at the next
            // corner — hops and pecks while the rest sit still.
            // Scenery to anyone else; a guide to Mal.
            ..._flock(MediaQuery.sizeOf(context), isDay),
            _cornerZone(0, Alignment.topLeft),
            _cornerZone(1, Alignment.topRight),
            _cornerZone(2, Alignment.bottomRight),
            _cornerZone(3, Alignment.bottomLeft),
          ],
        ),
      ),
    );
  }

  List<Widget> _reportBody(WeatherReport report) {
    final (label, icon) = describeWeatherCode(report.code);
    return [
      Text(
        '${report.temperature.round()}°',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 96,
          fontWeight: FontWeight.w200,
          height: 1,
        ),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 18),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text(
        'Humidity ${report.humidity}%   ·   '
        'Wind ${report.windSpeed.round()} km/h',
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.85),
          fontSize: 14,
        ),
      ),
      const SizedBox(height: 32),
      const Divider(color: Colors.white24),
      for (final day in report.days)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  _weekday(day.date),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              Icon(
                describeWeatherCode(day.code).$2,
                color: Colors.white,
                size: 18,
              ),
              const Spacer(),
              Text(
                '${day.min.round()}°',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${day.max.round()}°',
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
            ],
          ),
        ),
    ];
  }
}
