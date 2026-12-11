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
  });

  final double temperature;
  final int code;
  final int humidity;
  final double windSpeed;
  final List<WeatherDay> days;
  final DateTime fetchedAt;

  String encode() => jsonEncode({
    'temperature': temperature,
    'code': code,
    'humidity': humidity,
    'windSpeed': windSpeed,
    'days': days.map((e) => e.toJson()).toList(),
    'fetchedAt': fetchedAt.toIso8601String(),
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
    return WeatherReport(
      temperature: temperature.toDouble(),
      code: code,
      humidity: humidity,
      windSpeed: windSpeed.toDouble(),
      days: parsedDays,
      fetchedAt: DateTime.parse(fetchedAt),
    );
  }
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
      '&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m'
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
      return WeatherReport(
        temperature: temperature.toDouble(),
        code: code,
        humidity: humidity,
        windSpeed: windSpeed.toDouble(),
        days: days,
        fetchedAt: DateTime.now(),
      );
    } on Exception {
      return null;
    }
  }
}
