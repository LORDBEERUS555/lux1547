import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// Lux1547 v2: one day of forecast for the Weather disguise screen.
class WeatherDay {
  const WeatherDay({
    required this.date,
    required this.code,
    required this.max,
    required this.min,
  });

  factory WeatherDay.fromJson(Map<String, dynamic> json) => WeatherDay(
    date: DateTime.parse(json['date'] as String),
    code: json['code'] as int,
    max: (json['max'] as num).toDouble(),
    min: (json['min'] as num).toDouble(),
  );

  final DateTime date;
  final int code;
  final double max;
  final double min;

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'code': code,
    'max': max,
    'min': min,
  };
}

/// A weather report for Fort St. James, BC.
class WeatherReport {
  const WeatherReport({
    required this.temperature,
    required this.code,
    required this.humidity,
    required this.windSpeed,
    required this.days,
    required this.fetchedAt,
    this.isDay = true,
  });

  final double temperature;
  final int code;
  final int humidity;
  final double windSpeed;
  final List<WeatherDay> days;
  final DateTime fetchedAt;

  /// Whether the sun was up when this report was fetched, straight
  /// from Open-Meteo's `is_day`. Drives the disguise screen's sky.
  final bool isDay;

  String encode() => jsonEncode({
    'temperature': temperature,
    'code': code,
    'humidity': humidity,
    'windSpeed': windSpeed,
    'days': days.map((e) => e.toJson()).toList(),
    'fetchedAt': fetchedAt.toIso8601String(),
    'isDay': isDay,
  });

  // A factory cannot return null for an undecodable cache entry.
  // ignore: prefer_constructors_over_static_methods
  static WeatherReport? decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final temperature = decoded['temperature'];
    final code = decoded['code'];
    final humidity = decoded['humidity'];
    final windSpeed = decoded['windSpeed'];
    final days = decoded['days'];
    final fetchedAt = decoded['fetchedAt'];
    if (temperature is! num ||
        code is! int ||
        humidity is! int ||
        windSpeed is! num ||
        days is! List ||
        fetchedAt is! String) {
      return null;
    }
    final parsedDays = <WeatherDay>[];
    for (final day in days) {
      if (day is! Map<String, dynamic>) return null;
      final date = day['date'];
      final dayCode = day['code'];
      final max = day['max'];
      final min = day['min'];
      if (date is! String || dayCode is! int || max is! num || min is! num) {
        return null;
      }
      parsedDays.add(
        WeatherDay(
          date: DateTime.parse(date),
          code: dayCode,
          max: max.toDouble(),
          min: min.toDouble(),
        ),
      );
    }
    final parsedFetchedAt = DateTime.parse(fetchedAt);
    final storedIsDay = decoded['isDay'];
    return WeatherReport(
      temperature: temperature.toDouble(),
      code: code,
      humidity: humidity,
      windSpeed: windSpeed.toDouble(),
      days: parsedDays,
      fetchedAt: parsedFetchedAt,
      // Caches written before is_day was stored fall back to a rough
      // daylight guess from the fetch hour; the next fetch replaces it
      // with the real value.
      isDay: storedIsDay is bool
          ? storedIsDay
          : parsedFetchedAt.hour >= 7 && parsedFetchedAt.hour < 19,
    );
  }
}

/// The kind of sky a WMO weather code describes. The disguise
/// screen's living scene is slaved to this: the scene only ever shows
/// what the real reported condition is doing — clouds when it is
/// cloudy, rain when it is raining, snow when it is snowing.
enum SkyKind {
  clear,
  fewClouds,
  overcast,
  fog,
  drizzle,
  rain,
  heavyRain,
  snow,
  thunder,
}

SkyKind skyKindForCode(int code) => switch (code) {
  0 => SkyKind.clear,
  1 || 2 => SkyKind.fewClouds,
  3 => SkyKind.overcast,
  45 || 48 => SkyKind.fog,
  51 || 53 || 55 || 56 || 57 => SkyKind.drizzle,
  61 || 63 || 80 || 81 => SkyKind.rain,
  65 || 66 || 67 || 82 => SkyKind.heavyRain,
  71 || 73 || 75 || 77 || 85 || 86 => SkyKind.snow,
  95 || 96 || 99 => SkyKind.thunder,
  _ => SkyKind.fewClouds,
};

/// Top-to-bottom sky gradient for a condition and time of day, shared
/// by the weather screen and the weather-styled PIN pad.
List<Color> skyGradientColors(int code, bool isDay) {
  final kind = skyKindForCode(code);
  if (!isDay) {
    return switch (kind) {
      SkyKind.clear => const [Color(0xFF0B1026), Color(0xFF27356B)],
      SkyKind.fewClouds => const [Color(0xFF10182E), Color(0xFF2E3D66)],
      SkyKind.fog => const [Color(0xFF232A33), Color(0xFF49525C)],
      SkyKind.snow => const [Color(0xFF1C2733), Color(0xFF46586B)],
      _ => const [Color(0xFF131C2E), Color(0xFF35486B)],
    };
  }
  return switch (kind) {
    SkyKind.clear => const [Color(0xFF2F6DB3), Color(0xFF7FA8D0)],
    SkyKind.fewClouds => const [Color(0xFF3570AC), Color(0xFF87A9CC)],
    SkyKind.overcast => const [Color(0xFF5B7186), Color(0xFF93A5B5)],
    SkyKind.fog => const [Color(0xFF77828C), Color(0xFFA9B2B8)],
    SkyKind.drizzle ||
    SkyKind.rain => const [Color(0xFF46617E), Color(0xFF7E97AE)],
    SkyKind.heavyRain ||
    SkyKind.thunder => const [Color(0xFF374C63), Color(0xFF687E94)],
    SkyKind.snow => const [Color(0xFF6E8CAE), Color(0xFFB9C9D9)],
  };
}

/// The small sky element that marks one entered PIN digit on the
/// weather-styled pad, matched to what the real sky is doing: a
/// raindrop while it rains, a snowflake in snow, a sun on a clear
/// day, a star on a clear night, a little cloud otherwise. It reads
/// as ordinary weather decoration to anyone else.
IconData pinProgressIcon(int code, bool isDay) {
  final kind = skyKindForCode(code);
  return switch (kind) {
    SkyKind.drizzle ||
    SkyKind.rain ||
    SkyKind.heavyRain ||
    SkyKind.thunder => Icons.water_drop,
    SkyKind.snow => Icons.ac_unit,
    SkyKind.clear => isDay ? Icons.wb_sunny : Icons.star,
    _ => Icons.cloud,
  };
}

/// Human label and icon for a WMO weather code (Open-Meteo).
(String, IconData) describeWeatherCode(int code) => switch (code) {
  0 => ('Clear sky', Icons.wb_sunny),
  1 => ('Mostly clear', Icons.wb_sunny),
  2 => ('Partly cloudy', Icons.wb_cloudy),
  3 => ('Overcast', Icons.cloud),
  45 || 48 => ('Fog', Icons.cloud),
  51 || 53 || 55 => ('Drizzle', Icons.grain),
  56 || 57 => ('Freezing drizzle', Icons.grain),
  61 || 63 || 65 => ('Rain', Icons.water_drop),
  66 || 67 => ('Freezing rain', Icons.water_drop),
  71 || 73 || 75 || 77 => ('Snow', Icons.ac_unit),
  80 || 81 || 82 => ('Rain showers', Icons.water_drop),
  85 || 86 => ('Snow showers', Icons.ac_unit),
  95 || 96 || 99 => ('Thunderstorm', Icons.thunderstorm),
  _ => ('Unknown', Icons.wb_cloudy),
};

/// Keyless weather for Fort St. James, BC, from Open-Meteo.
abstract class WeatherService {
  static const String _url =
      'https://api.open-meteo.com/v1/forecast'
      '?latitude=54.4436&longitude=-124.2481'
      '&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,is_day'
      '&daily=weather_code,temperature_2m_max,temperature_2m_min'
      '&timezone=America%2FVancouver&forecast_days=5';

  static Future<WeatherReport?> fetch() async {
    try {
      final response = await Dio().get<Map<String, dynamic>>(_url);
      final data = response.data;
      if (data == null) return null;
      final current = data['current'];
      final daily = data['daily'];
      if (current is! Map<String, dynamic> || daily is! Map<String, dynamic>) {
        return null;
      }
      final temperature = current['temperature_2m'];
      final code = current['weather_code'];
      final humidity = current['relative_humidity_2m'];
      final windSpeed = current['wind_speed_10m'];
      final isDayRaw = current['is_day'];
      final times = daily['time'];
      final codes = daily['weather_code'];
      final maxes = daily['temperature_2m_max'];
      final mins = daily['temperature_2m_min'];
      if (temperature is! num ||
          code is! int ||
          humidity is! int ||
          windSpeed is! num ||
          times is! List ||
          codes is! List ||
          maxes is! List ||
          mins is! List) {
        return null;
      }
      final days = <WeatherDay>[];
      for (int i = 0; i < times.length; i++) {
        final time = times[i];
        final dayCode = codes[i];
        final max = maxes[i];
        final min = mins[i];
        if (time is! String || dayCode is! int || max is! num || min is! num) {
          return null;
        }
        days.add(
          WeatherDay(
            date: DateTime.parse(time),
            code: dayCode,
            max: max.toDouble(),
            min: min.toDouble(),
          ),
        );
      }
      final now = DateTime.now();
      return WeatherReport(
        temperature: temperature.toDouble(),
        code: code,
        humidity: humidity,
        windSpeed: windSpeed.toDouble(),
        days: days,
        fetchedAt: now,
        // Open-Meteo reports is_day as 1 or 0; if a response ever
        // omits it, fall back to a rough daylight guess.
        isDay: isDayRaw is num ? isDayRaw != 0 : now.hour >= 7 && now.hour < 19,
      );
    } on Exception {
      return null;
    }
  }
}
