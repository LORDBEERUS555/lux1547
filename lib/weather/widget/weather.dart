import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';

/// Lux1547 v2: the Weather disguise screen. A plain, working weather
/// app for Fort St. James, BC — current conditions and a short
/// forecast, straight from Open-Meteo. Offline it shows the last
/// fetched report, or a simple no-connection state.
///
/// The real app is reached by tapping the four corners of the screen
/// in order — top-left, top-right, bottom-right, bottom-left. A wrong
/// tap resets the sequence silently; nothing on screen hints that a
/// pattern exists.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key, required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  static const List<int> _sequence = [0, 1, 2, 3];
  int _progress = 0;

  WeatherReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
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
      _progress += 1;
      if (_progress == _sequence.length) {
        _progress = 0;
        widget.onUnlock();
      }
    } else {
      _progress = corner == _sequence.first ? 1 : 0;
    }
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
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2F6DB3), Color(0xFF7FA8D0)],
          ),
        ),
        child: Stack(
          children: [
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
