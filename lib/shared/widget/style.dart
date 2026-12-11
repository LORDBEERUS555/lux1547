import 'dart:ui';

import 'package:e1547/lux/data/custom_theme.dart';
import 'package:flutter/material.dart';

/// Lux1547 "Premium paw" gradient for app bars, the drawer header and
/// the welcome screen: rich deep purple, darker towards the bottom.
const LinearGradient luxBarGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF7B1FA2), Color(0xFF31105E)],
);

/// Lux1547 "Premium paw" accent gradient for primary buttons and the
/// search FAB: red melting into purple.
const LinearGradient luxAccentGradient = LinearGradient(
  colors: [Color(0xFFE53935), Color(0xFF8E24AA)],
);

/// Lux1547 v4: the gradients of the active theme. A custom theme
/// from the theme studio overrides them through the [LuxGradients]
/// extension; otherwise the stock gradients apply.
extension LuxThemeGradients on ThemeData {
  LinearGradient get barGradient =>
      extension<LuxGradients>()?.bar ?? luxBarGradient;

  LinearGradient get accentGradient =>
      extension<LuxGradients>()?.accent ?? luxAccentGradient;
}

class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle({
    required this.outline,
    required this.well,
    required this.skeleton,
    required this.smallRadius,
    required this.largeRadius,
  });

  factory AppStyle.from(ThemeData theme) => AppStyle(
    outline: theme.colorScheme.onSurface.withValues(alpha: 0.3),
    well: Color.alphaBlend(
      theme.colorScheme.onSurface.withValues(alpha: 0.05),
      theme.cardColor,
    ),
    skeleton: theme.colorScheme.onSurface.withValues(alpha: 0.05),
    // Lux1547 "Premium paw": softer, rounder corners (was 4 / 8 upstream).
    smallRadius: 10,
    largeRadius: 16,
  );

  factory AppStyle.of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<AppStyle>() ?? AppStyle.from(theme);
  }

  final Color outline;
  final Color well;
  final Color skeleton;
  final double smallRadius;
  final double largeRadius;

  @override
  AppStyle copyWith({
    Color? outline,
    Color? well,
    Color? skeleton,
    double? smallRadius,
    double? largeRadius,
  }) => AppStyle(
    outline: outline ?? this.outline,
    well: well ?? this.well,
    skeleton: skeleton ?? this.skeleton,
    smallRadius: smallRadius ?? this.smallRadius,
    largeRadius: largeRadius ?? this.largeRadius,
  );

  @override
  AppStyle lerp(AppStyle? other, double t) {
    if (other == null) return this;
    return AppStyle(
      outline: Color.lerp(outline, other.outline, t)!,
      well: Color.lerp(well, other.well, t)!,
      skeleton: Color.lerp(skeleton, other.skeleton, t)!,
      smallRadius: lerpDouble(smallRadius, other.smallRadius, t)!,
      largeRadius: lerpDouble(largeRadius, other.largeRadius, t)!,
    );
  }
}
