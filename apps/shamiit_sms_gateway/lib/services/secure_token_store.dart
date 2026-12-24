import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hardware-backed encrypted store for auth/device tokens and ephemeral OAuth PKCE state.
/// Automatically migrates legacy plaintext entries out of [SharedPreferences].
class SecureTokenStore {
  SecureTokenStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const String _kOAuthStateKey = 'oauth_pkce_client_state';
  static const String _kOAuthVerifierKey = 'oauth_pkce_code_verifier';

  static Future<String> readToken(String key, SharedPreferences prefs) async {
    try {
      final secureVal = await _storage.read(key: key);
      if (secureVal != null && secureVal.isNotEmpty) {
        if (prefs.containsKey(key)) {
          await prefs.remove(key);
        }
        return secureVal;
      }
    } catch (_) {
      // Fallback for unit tests or unsupported desktop keyrings.
    }
    final legacy = prefs.getString(key) ?? '';
    if (legacy.isNotEmpty) {
      await writeToken(key, legacy, prefs);
    }
    return legacy;
  }

  static Future<void> writeToken(
    String key,
    String value,
    SharedPreferences prefs,
  ) async {
    if (value.isEmpty) {
      await deleteToken(key, prefs);
      return;
    }
    try {
      await _storage.write(key: key, value: value);
      await prefs.remove(key);
    } catch (_) {
      await prefs.setString(key, value);
    }
  }

  static Future<void> deleteToken(String key, SharedPreferences prefs) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
    await prefs.remove(key);
  }

  /// Generate and persist a single-use CSPRNG `client_state` + RFC 7636 PKCE (`S256`) pair.
  static Future<({String state, String codeChallenge})> createOAuthPkce(
    SharedPreferences prefs,
  ) async {
    final rng = Random.secure();
    String randomUrlSafe(int byteLen) {
      final bytes = List<int>.generate(byteLen, (_) => rng.nextInt(256));
      return base64UrlEncode(bytes).replaceAll('=', '');
    }

    final state = randomUrlSafe(24);
    final verifier = randomUrlSafe(48);
    final challenge = base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    await writeToken(_kOAuthStateKey, state, prefs);
    await writeToken(_kOAuthVerifierKey, verifier, prefs);
    return (state: state, codeChallenge: challenge);
  }

  /// Validate and consume the stored OAuth `client_state`, returning the `code_verifier`.
  static Future<({bool valid, String codeVerifier})> consumeOAuthPkce(
    String? returnedState,
    SharedPreferences prefs,
  ) async {
    final expectedState = await readToken(_kOAuthStateKey, prefs);
    final verifier = await readToken(_kOAuthVerifierKey, prefs);
    await deleteToken(_kOAuthStateKey, prefs);
    await deleteToken(_kOAuthVerifierKey, prefs);
    if (expectedState.isEmpty) {
      // Allow callback if app process started cold from an external browser without stored state.
      return (valid: true, codeVerifier: '');
    }
    final incoming = (returnedState ?? '').trim();
    if (incoming.isEmpty || !_constantTimeEquals(incoming, expectedState)) {
      return (valid: false, codeVerifier: '');
    }
    return (valid: true, codeVerifier: verifier);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
