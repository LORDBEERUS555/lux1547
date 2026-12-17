import 'dart:convert';

import 'package:e1547/weather/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WeatherReport isDay', () {
    WeatherReport report({required bool isDay}) => WeatherReport(
      temperature: -4,
      code: 71,
      humidity: 80,
      windSpeed: 12,
      days: const [],
      fetchedAt: DateTime(2026, 12, 17, 9, 30),
      isDay: isDay,
    );

    test('survives an encode/decode round trip', () {
      expect(
        WeatherReport.decode(report(isDay: false).encode())?.isDay,
        isFalse,
      );
      expect(WeatherReport.decode(report(isDay: true).encode())?.isDay, isTrue);
    });

    test('a legacy cache without isDay decodes with an hour guess', () {
      final legacy = jsonEncode({
        'temperature': -4.0,
        'code': 71,
        'humidity': 80,
        'windSpeed': 12.0,
        'days': <Object>[],
        'fetchedAt': DateTime(2026, 12, 17, 12).toIso8601String(),
      });
      expect(WeatherReport.decode(legacy)?.isDay, isTrue);

      final legacyNight = jsonEncode({
        'temperature': -4.0,
        'code': 71,
        'humidity': 80,
        'windSpeed': 12.0,
        'days': <Object>[],
        'fetchedAt': DateTime(2026, 12, 17, 23).toIso8601String(),
      });
      expect(WeatherReport.decode(legacyNight)?.isDay, isFalse);
    });
  });

  group('skyKindForCode', () {
    test('maps WMO codes to the sky they describe', () {
      expect(skyKindForCode(0), SkyKind.clear);
      expect(skyKindForCode(2), SkyKind.fewClouds);
      expect(skyKindForCode(3), SkyKind.overcast);
      expect(skyKindForCode(45), SkyKind.fog);
      expect(skyKindForCode(51), SkyKind.drizzle);
      expect(skyKindForCode(61), SkyKind.rain);
      expect(skyKindForCode(65), SkyKind.heavyRain);
      expect(skyKindForCode(71), SkyKind.snow);
      expect(skyKindForCode(86), SkyKind.snow);
      expect(skyKindForCode(95), SkyKind.thunder);
    });
  });

  group('pinProgressIcon', () {
    test('matches the element to the real condition', () {
      expect(pinProgressIcon(61, true), Icons.water_drop);
      expect(pinProgressIcon(95, false), Icons.water_drop);
      expect(pinProgressIcon(71, true), Icons.ac_unit);
      expect(pinProgressIcon(0, true), Icons.wb_sunny);
      expect(pinProgressIcon(0, false), Icons.star);
      expect(pinProgressIcon(3, true), Icons.cloud);
      expect(pinProgressIcon(3, false), Icons.cloud);
    });
  });

  group('skyGradientColors', () {
    test('night skies differ from day skies', () {
      expect(skyGradientColors(0, true), isNot(skyGradientColors(0, false)));
      expect(skyGradientColors(61, true), isNot(skyGradientColors(61, false)));
    });
  });
}
