import 'package:e1547/lux/data/custom_theme.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Lux1547 rebrand: deep purple primary swatch (was e621 orange upstream).
const MaterialColor primarySwatch = MaterialColor(0xFF9C27B0, <int, Color>{
  50: Color(0xFFF3E5F5),
  100: Color(0xFFE1BEE7),
  200: Color(0xFFCE93D8),
  300: Color(0xFFBA68C8),
  400: Color(0xFFAB47BC),
  500: Color(0xFF9C27B0),
  600: Color(0xFF8E24AA),
  700: Color(0xFF7B1FA2),
  800: Color(0xFF6A1B9A),
  900: Color(0xFF4A148C),
});

// Lux1547 rebrand: red accent (was shade400 of the primary swatch upstream).
const Color accentColor = Color(0xFFE53935);

enum AppTheme {
  dark,
  amoled,
  light,
  luxPurple;

  ThemeData get data {
    switch (this) {
      case AppTheme.light:
        return M2ThemeData.from(
          colorScheme: ColorScheme.fromSwatch(
            primarySwatch: primarySwatch,
            accentColor: accentColor,
            cardColor: Colors.white,
            backgroundColor: Colors.grey[50],
          ),
        ).copyWith(
          floatingActionButtonTheme: const FloatingActionButtonThemeData(
            foregroundColor: Colors.white,
          ),
        );
      case AppTheme.dark:
        return M2ThemeData.from(
          colorScheme: ColorScheme.fromSwatch(
            primarySwatch: primarySwatch,
            accentColor: accentColor,
            // Lux1547 rebrand: purple-black surfaces (was neutral grey).
            cardColor: const Color.fromARGB(255, 30, 22, 44),
            backgroundColor: const Color.fromARGB(255, 18, 12, 28),
            brightness: Brightness.dark,
          ),
        );
      case AppTheme.amoled:
        return M2ThemeData.from(
          colorScheme: ColorScheme.fromSwatch(
            primarySwatch: primarySwatch,
            accentColor: accentColor,
            cardColor: const Color.fromARGB(255, 20, 20, 20),
            backgroundColor: Colors.black,
            brightness: Brightness.dark,
          ),
        );
      case AppTheme.luxPurple:
        return M2ThemeData.from(
          colorScheme: ColorScheme.fromSwatch(
            primarySwatch: primarySwatch,
            accentColor: accentColor,
            // Lux1547: rich purple surfaces (was upstream's blue theme).
            cardColor: const Color.fromARGB(255, 52, 36, 80),
            backgroundColor: const Color.fromARGB(255, 26, 17, 46),
            brightness: Brightness.dark,
          ),
        );
    }
  }
}

extension AppThemeLabel on AppTheme {
  /// User-visible name of the theme, shown in settings and onboarding.
  String get label => switch (this) {
    AppTheme.dark => 'Dark',
    AppTheme.amoled => 'AMOLED',
    AppTheme.light => 'Light',
    AppTheme.luxPurple => 'Lux Purple',
  };
}

extension M2ThemeData on ThemeData {
  static ThemeData from({required ColorScheme colorScheme}) {
    final bool isDark = colorScheme.brightness == Brightness.dark;

    final Color primarySurfaceColor = isDark
        ? colorScheme.surface
        : colorScheme.primary;
    final Color onPrimarySurfaceColor = isDark
        ? colorScheme.onSurface
        : colorScheme.onPrimary;

    return prepareTheme(
      ThemeData(
        colorScheme: colorScheme,
        brightness: colorScheme.brightness,
        primaryColor: primarySurfaceColor,
        // ignore: deprecated_member_use
        canvasColor: colorScheme.background,
        // ignore: deprecated_member_use
        scaffoldBackgroundColor: colorScheme.background,
        cardColor: colorScheme.surface,
        dividerColor: colorScheme.onSurface.withAlpha(31),
        // ignore: deprecated_member_use
        dialogBackgroundColor: colorScheme.background,
        tabBarTheme: TabBarThemeData(indicatorColor: onPrimarySurfaceColor),
        applyElevationOverlayColor: isDark,
        useMaterial3: false,
      ),
    );
  }

  static ThemeData prepareTheme(ThemeData theme) => theme.copyWith(
    extensions: [
      AppStyle.from(theme),
      // Lux1547 v4: stock gradients; a custom theme replaces this
      // extension with its own.
      const LuxGradients(bar: luxBarGradient, accent: luxAccentGradient),
    ],
    applyElevationOverlayColor: false,
    appBarTheme: theme.appBarTheme.copyWith(
      surfaceTintColor:
          theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: theme.brightness,
        statusBarIconBrightness: theme.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: theme.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
      ),
      backgroundColor: theme.canvasColor,
      foregroundColor: theme.iconTheme.color,
    ),
    // Lux1547 "Premium paw": soft generous rounding, elevated cards,
    // pill-shaped buttons, chips and toggles throughout the app.
    dialogTheme: theme.dialogTheme.copyWith(
      backgroundColor: theme.canvasColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    cardTheme: theme.cardTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: theme.cardTheme.color,
      elevation: 3,
      margin: const EdgeInsets.all(6),
      clipBehavior: Clip.antiAlias,
      shadowColor: Colors.black.withValues(alpha: 0.45),
    ),
    bottomSheetTheme: theme.bottomSheetTheme.copyWith(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: const StadiumBorder()),
    ),
    chipTheme: theme.chipTheme.copyWith(shape: const StadiumBorder()),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? theme.colorScheme.primary
            : null,
      ),
    ),
    bannerTheme: theme.bannerTheme.copyWith(backgroundColor: theme.canvasColor),
    tooltipTheme: theme.tooltipTheme.copyWith(
      waitDuration: const Duration(milliseconds: 400),
    ),
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      width: 600,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
  );
}

class AndroidStretchScrollBehaviour extends ScrollBehavior {
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (getPlatform(context) == TargetPlatform.android) {
      return StretchingOverscrollIndicator(
        axisDirection: details.direction,
        child: child,
      );
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}

/// Lux1547 v5.4: desktop platforms get a visible scrollbar, like
/// any desktop app. The stock behaviour above only customizes
/// the overscroll indicator and inherits the base ScrollBehavior
/// scrollbar, which draws nothing — so the Windows build had no
/// scrollbar anywhere. Touch platforms keep the stock behaviour
/// exactly; on desktop this mirrors MaterialScrollBehavior,
/// with the thumb kept visible while content overflows.
class LuxScrollBehaviour extends AndroidStretchScrollBehaviour {
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.windows:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
        return Scrollbar(
          controller: details.controller,
          thumbVisibility: true,
          child: child,
        );
      default:
        return super.buildScrollbar(context, child, details);
    }
  }
}
