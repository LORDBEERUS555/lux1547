import 'dart:convert';

import 'package:flutter/material.dart';

/// Lux1547 v4: the parts of the app the theme studio can colour.
enum ThemePart {
  panels,
  background,
  bars,
  icons,
  buttons,
  accent;

  String get title => switch (this) {
    ThemePart.panels => 'Panels',
    ThemePart.background => 'Background',
    ThemePart.bars => 'Bars',
    ThemePart.icons => 'Icons',
    ThemePart.buttons => 'Buttons',
    ThemePart.accent => 'Accent',
  };

  IconData get icon => switch (this) {
    ThemePart.panels => Icons.dashboard,
    ThemePart.background => Icons.wallpaper,
    ThemePart.bars => Icons.web_asset,
    ThemePart.icons => Icons.emoji_symbols,
    ThemePart.buttons => Icons.smart_button,
    ThemePart.accent => Icons.colorize,
  };
}

/// One part's colouring: a flat colour, or a gradient between two
/// colours when [gradient] is on.
class ThemePartStyle {
  const ThemePartStyle({
    required this.color,
    this.gradientEnd,
    this.gradient = false,
  });

  final Color color;
  final Color? gradientEnd;
  final bool gradient;

  Color get end => gradientEnd ?? color;

  /// The gradient for gradient-capable surfaces (bars, the search
  /// button); a flat colour renders as a gradient of itself.
  LinearGradient get asGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [color, end],
  );

  ThemePartStyle copyWith({Color? color, Color? gradientEnd, bool? gradient}) =>
      ThemePartStyle(
        color: color ?? this.color,
        gradientEnd: gradientEnd ?? this.gradientEnd,
        gradient: gradient ?? this.gradient,
      );

  Map<String, dynamic> toJson() => {
    'color': color.toARGB32(),
    'gradientEnd': gradientEnd?.toARGB32(),
    'gradient': gradient,
  };

  static ThemePartStyle? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final color = value['color'];
    if (color is! int) return null;
    return ThemePartStyle(
      color: Color(color),
      gradientEnd: value['gradientEnd'] is int
          ? Color(value['gradientEnd'] as int)
          : null,
      gradient: value['gradient'] == true,
    );
  }
}

/// Lux1547 v4: a named custom theme from the theme studio.
class LuxCustomTheme {
  const LuxCustomTheme({required this.name, required this.parts});

  /// Seeds a custom theme from the colours a stock theme uses, so
  /// the studio starts from what is on screen.
  factory LuxCustomTheme.fromTheme(String name, ThemeData theme) {
    final scheme = theme.colorScheme;
    return LuxCustomTheme(
      name: name,
      parts: {
        ThemePart.panels: ThemePartStyle(color: theme.cardColor),
        ThemePart.background: ThemePartStyle(
          color: theme.scaffoldBackgroundColor,
        ),
        ThemePart.bars: const ThemePartStyle(
          color: Color(0xFF7B1FA2),
          gradientEnd: Color(0xFF31105E),
          gradient: true,
        ),
        ThemePart.icons: ThemePartStyle(
          color: theme.iconTheme.color ?? scheme.onSurface,
        ),
        ThemePart.buttons: ThemePartStyle(color: scheme.primary),
        ThemePart.accent: const ThemePartStyle(
          color: Color(0xFFE53935),
          gradientEnd: Color(0xFF8E24AA),
          gradient: true,
        ),
      },
    );
  }

  final String name;
  final Map<ThemePart, ThemePartStyle> parts;

  ThemePartStyle operator [](ThemePart part) =>
      parts[part] ?? const ThemePartStyle(color: Colors.transparent);

  LuxCustomTheme withPart(ThemePart part, ThemePartStyle style) =>
      LuxCustomTheme(name: name, parts: {...parts, part: style});

  /// Applies this theme over [base]. Flat colours land on the
  /// matching theme roles; gradients ride along in a
  /// [LuxGradients] extension for the surfaces that draw them.
  ThemeData apply(ThemeData base) {
    final bars = this[ThemePart.bars];
    final buttons = this[ThemePart.buttons];
    final accent = this[ThemePart.accent];
    final background = this[ThemePart.background];
    final panels = this[ThemePart.panels];
    final icons = this[ThemePart.icons];
    final scheme = base.colorScheme.copyWith(
      primary: buttons.color,
      secondary: accent.color,
      surface: panels.color,
    );
    return base.copyWith(
      colorScheme: scheme,
      primaryColor: buttons.color,
      cardColor: panels.color,
      canvasColor: background.color,
      scaffoldBackgroundColor: background.color,
      // ignore: deprecated_member_use
      dialogBackgroundColor: background.color,
      iconTheme: base.iconTheme.copyWith(color: icons.color),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: bars.color,
        foregroundColor: icons.color,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style:
            base.elevatedButtonTheme.style?.copyWith(
              backgroundColor: WidgetStatePropertyAll(buttons.color),
            ) ??
            ElevatedButton.styleFrom(backgroundColor: buttons.color),
      ),
      extensions: [
        ...base.extensions.values.where((e) => e is! LuxGradients),
        LuxGradients(bar: bars.asGradient, accent: accent.asGradient),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'parts': {
      for (final MapEntry(:key, :value) in parts.entries)
        key.name: value.toJson(),
    },
  };

  static LuxCustomTheme? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final name = value['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final rawParts = value['parts'];
    final parts = <ThemePart, ThemePartStyle>{};
    if (rawParts is Map<String, dynamic>) {
      for (final part in ThemePart.values) {
        final style = ThemePartStyle.fromJson(rawParts[part.name]);
        if (style != null) parts[part] = style;
      }
    }
    return LuxCustomTheme(name: name, parts: parts);
  }
}

/// The gradients a (custom or stock) theme paints its bars and
/// accent surfaces with.
class LuxGradients extends ThemeExtension<LuxGradients> {
  const LuxGradients({required this.bar, required this.accent});

  final LinearGradient bar;
  final LinearGradient accent;

  @override
  LuxGradients copyWith({LinearGradient? bar, LinearGradient? accent}) =>
      LuxGradients(bar: bar ?? this.bar, accent: accent ?? this.accent);

  @override
  LuxGradients lerp(LuxGradients? other, double t) {
    if (other == null) return this;
    return LuxGradients(
      bar: LinearGradient.lerp(bar, other.bar, t) ?? bar,
      accent: LinearGradient.lerp(accent, other.accent, t) ?? accent,
    );
  }
}

/// Decodes the stored custom themes.
List<LuxCustomTheme> decodeCustomThemes(String source) {
  if (source.isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return const [];
  }
  if (decoded is! List) return const [];
  return decoded.map(LuxCustomTheme.fromJson).nonNulls.toList();
}

String encodeCustomThemes(List<LuxCustomTheme> themes) =>
    jsonEncode(themes.map((e) => e.toJson()).toList());

LuxCustomTheme? customThemeNamed(List<LuxCustomTheme> themes, String name) {
  for (final theme in themes) {
    if (theme.name == name) return theme;
  }
  return null;
}
