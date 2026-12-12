import 'dart:convert';
import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart' as auth_io;
import 'package:googleapis_auth/googleapis_auth.dart' as gapis;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lux1547 v5.5: how Lux Sync gets an authenticated Google
/// Drive client on each platform.
///
/// Android uses the google_sign_in plugin, matched by Google to
/// the OAuth client registered for this app's package name and
/// signing certificate. Windows has no sign-in plugin, so it
/// runs the standard desktop OAuth loopback flow in the user's
/// browser instead, with the client id baked in at build time
/// from CI secrets. Both ask only for the Drive *app data*
/// scope: the sync file lives in a private app folder the user
/// never sees, and the app cannot touch anything else in the
/// user's Drive.
abstract class SyncAuth {
  /// False when this build cannot sign in at all (desktop build
  /// without a baked-in client id, or an unsupported platform).
  bool get configured;

  bool get signedIn;

  String? get email;

  /// Interactive sign-in. Returns false when the user backed
  /// out; throws when sign-in itself failed.
  Future<bool> signIn();

  Future<void> signOut();

  /// An authenticated client for Drive calls, restoring any
  /// saved session silently. Null when signed out.
  Future<http.Client?> client();
}

SyncAuth createSyncAuth() {
  if (Platform.isAndroid) return AndroidSyncAuth();
  if (Platform.isWindows) return DesktopSyncAuth();
  return UnsupportedSyncAuth();
}

class UnsupportedSyncAuth implements SyncAuth {
  @override
  bool get configured => false;

  @override
  bool get signedIn => false;

  @override
  String? get email => null;

  @override
  Future<bool> signIn() async => false;

  @override
  Future<void> signOut() async {}

  @override
  Future<http.Client?> client() async => null;
}

class AndroidSyncAuth implements SyncAuth {
  AndroidSyncAuth()
    : _signIn = GoogleSignIn(scopes: [drive.DriveApi.driveAppdataScope]);

  final GoogleSignIn _signIn;

  @override
  bool get configured => true;

  @override
  bool get signedIn => _signIn.currentUser != null;

  @override
  String? get email => _signIn.currentUser?.email;

  @override
  Future<bool> signIn() async => await _signIn.signIn() != null;

  @override
  Future<void> signOut() => _signIn.signOut();

  @override
  Future<http.Client?> client() async {
    if (_signIn.currentUser == null) {
      try {
        await _signIn.signInSilently();
      } on Object {
        // No saved session: the caller treats this as signed out.
      }
    }
    if (_signIn.currentUser == null) return null;
    return _signIn.authenticatedClient();
  }
}

/// Desktop OAuth (Windows): the loopback flow from
/// googleapis_auth. The refresh token is kept in a small file
/// in the app's support directory — the standard arrangement
/// for desktop OAuth apps; deleting it (or signing out in the
/// app) disconnects this PC.
class DesktopSyncAuth implements SyncAuth {
  // The desktop OAuth client is baked in at build time from CI
  // secrets: it identifies the app to Google, and for installed
  // apps the secret is not treated as confidential by Google.
  // ignore: do_not_use_environment
  static const String _clientId = String.fromEnvironment(
    'LUX_SYNC_DESKTOP_CLIENT_ID',
  );
  // ignore: do_not_use_environment
  static const String _clientSecret = String.fromEnvironment(
    'LUX_SYNC_DESKTOP_CLIENT_SECRET',
  );

  gapis.AccessCredentials? _credentials;
  bool _loaded = false;

  gapis.ClientId get _id => gapis.ClientId(_clientId, _clientSecret);

  @override
  bool get configured => _clientId.isNotEmpty;

  @override
  bool get signedIn => _credentials != null;

  @override
  String? get email => null; // the service reads it from Drive

  Future<File> get _file async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}lux_sync.json');
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file;
      if (!file.existsSync()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return;
      final token = decoded['accessToken'];
      if (token is! Map<String, dynamic>) return;
      _credentials = gapis.AccessCredentials(
        gapis.AccessToken(
          token['type'] is String ? token['type'] as String : 'Bearer',
          token['data'] is String ? token['data'] as String : '',
          DateTime.tryParse(token['expiry'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
        ),
        decoded['refreshToken'] is String
            ? decoded['refreshToken'] as String
            : null,
        [drive.DriveApi.driveAppdataScope],
      );
    } on Object {
      _credentials = null;
    }
  }

  Future<void> _save() async {
    final file = await _file;
    final credentials = _credentials;
    if (credentials == null) {
      if (file.existsSync()) await file.delete();
      return;
    }
    await file.writeAsString(
      jsonEncode({
        'accessToken': {
          'type': credentials.accessToken.type,
          'data': credentials.accessToken.data,
          'expiry': credentials.accessToken.expiry.toIso8601String(),
        },
        'refreshToken': credentials.refreshToken,
      }),
    );
  }

  @override
  Future<bool> signIn() async {
    if (!configured) return false;
    final client = await auth_io.clientViaUserConsent(
      _id,
      [drive.DriveApi.driveAppdataScope],
      (url) {
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      },
    );
    _credentials = client.credentials;
    _loaded = true;
    await _save();
    client.close();
    return true;
  }

  @override
  Future<void> signOut() async {
    _credentials = null;
    _loaded = true;
    await _save();
  }

  @override
  Future<http.Client?> client() async {
    if (!configured) return null;
    await _load();
    var credentials = _credentials;
    if (credentials == null) return null;
    if (credentials.accessToken.hasExpired) {
      if (credentials.refreshToken == null) {
        _credentials = null;
        await _save();
        return null;
      }
      try {
        credentials = await gapis.refreshCredentials(
          _id,
          credentials,
          http.Client(),
        );
      } on Object {
        return null;
      }
      _credentials = credentials;
      await _save();
    }
    return gapis.authenticatedClient(http.Client(), credentials);
  }
}
