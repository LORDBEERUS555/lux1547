import 'package:flutter/services.dart';

/// Lux1547 v2: bridge to the Android launcher identity.
///
/// The app ships two launcher entry points (activity aliases in the
/// Android manifest): the normal Lux1547 entry and a Weather disguise.
/// Exactly one is enabled at a time; this channel asks the native side
/// which entry launched the app and switches between them.
abstract class LauncherIdentity {
  static const MethodChannel _channel = MethodChannel('lux1547/launcher');

  /// Which launcher entry started the app: 'weather' for the disguise,
  /// anything else (including failures on other platforms) for the
  /// normal entry.
  static Future<String> entryPoint() async {
    try {
      return await _channel.invokeMethod<String>('getEntryPoint') ?? 'lux';
    } on MissingPluginException {
      return 'lux';
    } on PlatformException {
      return 'lux';
    }
  }

  /// Enables the Weather launcher entry and disables the Lux1547 one,
  /// or the reverse when [disguised] is false.
  static Future<void> setDisguised(bool disguised) async {
    try {
      await _channel.invokeMethod<void>('setDisguised', {
        'disguised': disguised,
      });
    } on MissingPluginException {
      // Not on Android: no launcher identity to swap.
    } on PlatformException {
      // The stored setting remains the source of truth; the native
      // side applies it again on the next toggle.
    }
  }
}
