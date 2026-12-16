/// Google sign-in for Drive backup (google_sign_in). Android signs in with
/// the phone's Google account and the web client id as the server id; the
/// iPhone uses its own iOS client (Google's iOS SDK refuses a web id).
library;

import 'dart:io' show Platform;

import 'package:google_sign_in/google_sign_in.dart';

import 'drive_transport.dart';

class GoogleDriveAuth implements DriveAuth {
  GoogleSignInAccount? _account;
  Future<void>? _init;

  @override
  bool get available => Platform.isAndroid || Platform.isIOS;

  Future<void> _ready() => _init ??= GoogleSignIn.instance.initialize(
    clientId: Platform.isIOS ? kDriveIosClientId : null,
    serverClientId: Platform.isAndroid ? kDriveWebClientId : null,
  );

  @override
  Future<String?> restore() async {
    await _ready();
    _account = await GoogleSignIn.instance.attemptLightweightAuthentication();
    return _account?.email;
  }

  @override
  Future<String> signIn() async {
    await _ready();
    final a = await GoogleSignIn.instance.authenticate(scopeHint: kDriveScopes);
    _account = a;
    // Ask for Drive now, while the person is looking at the sign-in.
    await a.authorizationClient.authorizeScopes(kDriveScopes);
    return a.email;
  }

  @override
  Future<void> signOut() async {
    await _ready();
    _account = null;
    await GoogleSignIn.instance.disconnect();
  }

  @override
  Future<Map<String, String>> headers() async {
    await _ready();
    final a = _account ??= await GoogleSignIn.instance
        .attemptLightweightAuthentication();
    if (a == null) throw Exception('Not signed in to Google Drive');
    final h = await a.authorizationClient.authorizationHeaders(
      kDriveScopes,
      promptIfNecessary: true,
    );
    if (h == null) throw Exception('Google Drive access was not allowed');
    return h;
  }
}
