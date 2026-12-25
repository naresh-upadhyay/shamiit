import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';
import '../core/platform_bridge.dart';
import '../models/dashboard_model.dart';
import '../models/notification_model.dart';
import '../models/transaction_model.dart';
import '../models/settings_model.dart';
import 'mobile_lookup_service.dart';
import '../models/analytics_model.dart';
import 'secure_token_store.dart';
import 'websocket_service.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  String _baseUrl = AppConstants.defaultLocalServerUrl;
  String _instituteId = '';
  String _institutionName = '';
  String _orgType = '';
  String _parentOrgName = '';
  String _deviceId = '';
  String _deviceToken = '';
  String _authToken = '';
  List<Map<String, dynamic>> _memberships = [];
  bool _isEmulator = false;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    // Determine if hardware is Android emulator or real phone
    _isEmulator = await PlatformBridge.isDeviceEmulator();
    AppConstants.isEmulator = _isEmulator;

    // Retrieve or auto-generate unique hardware-based device ID
    var storedDeviceId = prefs.getString(AppConstants.prefsDeviceIdKey);
    if (storedDeviceId == null ||
        storedDeviceId.isEmpty ||
        storedDeviceId == 'PB-AND-001') {
      storedDeviceId = await PlatformBridge.getUniqueDeviceId();
      await prefs.setString(AppConstants.prefsDeviceIdKey, storedDeviceId);
    }
    _deviceId = storedDeviceId;

    // Load user/organization identity from preferences
    _instituteId = prefs.getString(AppConstants.prefsOrgIdKey) ??
        prefs.getString(AppConstants.prefsInstituteIdKey) ??
        '';
    _institutionName = prefs.getString(AppConstants.prefsOrgNameKey) ??
        prefs.getString(AppConstants.prefsInstitutionKey) ??
        '';
    _orgType = prefs.getString(AppConstants.prefsOrgTypeKey) ?? '';
    _parentOrgName = prefs.getString(AppConstants.prefsParentOrgNameKey) ?? '';
    _deviceToken = await SecureTokenStore.readToken(AppConstants.prefsDeviceTokenKey, prefs);
    _authToken = await SecureTokenStore.readToken(AppConstants.prefsUserTokenKey, prefs);
    final memRaw = prefs.getString(AppConstants.prefsMembershipsKey);
    if (memRaw != null && memRaw.isNotEmpty) {
      try {
        _memberships = (json.decode(memRaw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {}
    }

    // Strict Persistent Server URL resolution with safe legacy host migration:
    final savedUrl = prefs.getString(AppConstants.prefsServerUrlKey);
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      final cleanSaved = savedUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final lowerSaved = cleanSaved.toLowerCase();
      if (lowerSaved.contains('eduapi.shamiit.com') ||
          lowerSaved.contains('erp.edushamiit.in')) {
        _baseUrl = AppConstants.livePaymentBridgeUrl;
        await prefs.setString(AppConstants.prefsServerUrlKey, _baseUrl);
      } else {
        _baseUrl = cleanSaved;
      }
    } else {
      // Only set initial default if no URL has ever been stored
      String defaultUrl;
      if (kIsWeb) {
        final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
        defaultUrl = 'http://$host:9080/api/v1/payment-bridge';
      } else if (_isEmulator) {
        defaultUrl = 'http://10.0.2.2:9080/api/v1/payment-bridge';
      } else {
        defaultUrl = AppConstants.livePaymentBridgeUrl;
      }
      _baseUrl = defaultUrl;
      await prefs.setString(AppConstants.prefsServerUrlKey, defaultUrl);
    }

    await PlatformBridge.setServerUrl(_baseUrl);
    final apiOrigin = Uri.tryParse(_baseUrl)?.origin ?? _baseUrl;
    if (apiOrigin.isNotEmpty) {
      MobileLookupService.instance.preload(
        apiOrigin,
        const ['LOGICAL_OPERATOR', 'PARSER_MATCH_FIELD', 'PARSER_MATCH_OPERATOR'],
      );
    }
    await PlatformBridge.saveCredentials(
      authToken: _authToken,
      deviceToken: _deviceToken,
      deviceId: _deviceId,
      orgId: _instituteId,
      instituteId: _instituteId,
    );

    // If already logged in, automatically ensure device is registered with backend
    if (_authToken.isNotEmpty && _instituteId.isNotEmpty) {
      registerDeviceWithBackend().catchError((e) {
        debugPrint(
            '[ApiService] Auto device registration failed on startup: $e');
        return false;
      });
    }
  }

  Future<void> setServerUrl(String newUrl) async {
    final clean = newUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) return;
    final parsed = Uri.tryParse(clean);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      throw ArgumentError('Invalid server URL');
    }
    final isLocalHost = parsed.host == 'localhost' || parsed.host == '127.0.0.1' || parsed.host == '10.0.2.2';
    if (parsed.scheme.toLowerCase() != 'https' && !(isLocalHost && parsed.scheme.toLowerCase() == 'http')) {
      throw ArgumentError('Server URL must use HTTPS (HTTP allowed only for localhost/10.0.2.2)');
    }
    _baseUrl = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefsServerUrlKey, _baseUrl);
    await PlatformBridge.setServerUrl(_baseUrl);
    final apiOrigin = Uri.tryParse(_baseUrl)?.origin ?? _baseUrl;
    if (apiOrigin.isNotEmpty) {
      MobileLookupService.instance.preload(
        apiOrigin,
        const ['LOGICAL_OPERATOR', 'PARSER_MATCH_FIELD', 'PARSER_MATCH_OPERATOR'],
      );
    }
    WebSocketService().connect();
    debugPrint('[ApiService] Authoritative Server URL updated to: $_baseUrl');
  }

  void updateConfig({
    String? baseUrl,
    String? instituteId,
    String? institutionName,
    String? deviceId,
    String? authToken,
  }) {
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      setServerUrl(baseUrl);
    }
    if (instituteId != null) _instituteId = instituteId;
    if (institutionName != null) _institutionName = institutionName;
    if (deviceId != null) _deviceId = deviceId;
    if (authToken != null) _authToken = authToken;
  }

  String get baseUrl => _baseUrl;
  String get displayServerHost {
    try {
      final u = Uri.parse(_baseUrl);
      return '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}';
    } catch (_) {
      return _baseUrl;
    }
  }
  String get instituteId => _instituteId;
  String get orgId => _instituteId;
  String get institutionName => _institutionName;
  String get orgType => _orgType;
  String get parentOrgName => _parentOrgName;
  List<Map<String, dynamic>> get memberships => _memberships;
  List<Map<String, dynamic>> get uniqueMemberships {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final m in _memberships) {
      final oid = '${m['org_id'] ?? ''}';
      if (oid.isNotEmpty && seen.add(oid)) out.add(m);
    }
    return out;
  }
  String get deviceId => _deviceId;
  String get deviceToken => _deviceToken;
  String get authToken => _authToken;
  bool get isEmulator => _isEmulator;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_instituteId.isNotEmpty) 'X-Org-ID': _instituteId,
        if (_instituteId.isNotEmpty) 'X-Institute-ID': _instituteId,
        if (_deviceId.isNotEmpty) 'X-Device-ID': _deviceId,
        if (_deviceToken.isNotEmpty) 'X-Device-Token': _deviceToken,
        if (_authToken.isNotEmpty) 'Authorization': 'Bearer $_authToken',
      };

  Map<String, String> get _bearerOnlyHeaders => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_instituteId.isNotEmpty) 'X-Org-ID': _instituteId,
        if (_instituteId.isNotEmpty) 'X-Institute-ID': _instituteId,
        if (_deviceId.isNotEmpty) 'X-Device-ID': _deviceId,
        if (_authToken.isNotEmpty) 'Authorization': 'Bearer $_authToken',
      };

  bool _isRecoveringAuth = false;

  Future<bool> recoverDeviceAuth() async {
    if (_isRecoveringAuth || _authToken.isEmpty) return false;
    _isRecoveringAuth = true;
    try {
      final ok = await registerDeviceWithBackend();
      if (ok) WebSocketService().connect();
      return ok;
    } finally {
      _isRecoveringAuth = false;
    }
  }

  List<String> _getCandidateUrls(String pathAndQuery) {
    final cleanPath =
        pathAndQuery.startsWith('/') ? pathAndQuery : '/$pathAndQuery';

    // Authoritative: User's explicitly configured URL must be used directly!
    if (_baseUrl.isNotEmpty) {
      return ['$_baseUrl$cleanPath'];
    }

    final list = <String>[];
    if (kIsWeb) {
      final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
      final u1 = 'http://$host:9080/api/v1/payment-bridge$cleanPath';
      final u2 = 'http://localhost:9080/api/v1/payment-bridge$cleanPath';
      final u3 = 'http://127.0.0.1:9080/api/v1/payment-bridge$cleanPath';
      list.addAll([u1, u2, u3]);
    } else if (_isEmulator) {
      final u1 = 'http://10.0.2.2:9080/api/v1/payment-bridge$cleanPath';
      final u2 = 'http://127.0.0.1:9080/api/v1/payment-bridge$cleanPath';
      final u3 = '${AppConstants.livePaymentBridgeUrl}$cleanPath';
      list.addAll([u1, u2, u3]);
    } else {
      final liveUrl = '${AppConstants.livePaymentBridgeUrl}$cleanPath';
      list.add(liveUrl);
    }

    return list.toSet().toList();
  }

  void _onSuccessUrl(String usedUrl) {
    debugPrint('[ApiService] Request succeeded via: $usedUrl');
  }

  Future<http.Response> _getWithFallback(String pathAndQuery,
      {Duration timeout = const Duration(seconds: 12), bool allowAuthRetry = true}) async {
    final candidates = _getCandidateUrls(pathAndQuery);
    dynamic lastError;
    http.Response? lastResponse;
    for (final url in candidates) {
      try {
        final res =
            await http.get(Uri.parse(url), headers: _headers).timeout(timeout);
        if (res.statusCode == 401 && allowAuthRetry && _authToken.isNotEmpty) {
          if (await recoverDeviceAuth()) {
            return await _getWithFallback(pathAndQuery, timeout: timeout, allowAuthRetry: false);
          }
        }
        if (res.statusCode >= 200 && res.statusCode < 400) {
          _onSuccessUrl(url);
          return res;
        }
        lastResponse = res;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Network connection failed');
  }

  Future<http.Response> _postWithFallback(String pathAndQuery,
      {Object? body, Duration timeout = const Duration(seconds: 12), bool allowAuthRetry = true, bool bearerOnly = false}) async {
    final candidates = _getCandidateUrls(pathAndQuery);
    dynamic lastError;
    http.Response? lastResponse;
    final hdrs = bearerOnly ? _bearerOnlyHeaders : _headers;
    for (final url in candidates) {
      try {
        final res = await http
            .post(Uri.parse(url), headers: hdrs, body: body)
            .timeout(timeout);
        if (res.statusCode == 401 && allowAuthRetry && !bearerOnly && _authToken.isNotEmpty && !pathAndQuery.contains('/devices/register')) {
          if (await recoverDeviceAuth()) {
            return await _postWithFallback(pathAndQuery, body: body, timeout: timeout, allowAuthRetry: false);
          }
        }
        if (res.statusCode >= 200 && res.statusCode < 400) {
          _onSuccessUrl(url);
          return res;
        }
        lastResponse = res;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Network connection failed');
  }

  Future<http.Response> _putWithFallback(String pathAndQuery,
      {Object? body, Duration timeout = const Duration(seconds: 12), bool allowAuthRetry = true}) async {
    final candidates = _getCandidateUrls(pathAndQuery);
    dynamic lastError;
    http.Response? lastResponse;
    for (final url in candidates) {
      try {
        final res = await http
            .put(Uri.parse(url), headers: _headers, body: body)
            .timeout(timeout);
        if (res.statusCode == 401 && allowAuthRetry && _authToken.isNotEmpty) {
          if (await recoverDeviceAuth()) {
            return await _putWithFallback(pathAndQuery, body: body, timeout: timeout, allowAuthRetry: false);
          }
        }
        if (res.statusCode >= 200 && res.statusCode < 400) {
          _onSuccessUrl(url);
          return res;
        }
        lastResponse = res;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Network connection failed');
  }

  Future<http.Response> _deleteWithFallback(String pathAndQuery,
      {Duration timeout = const Duration(seconds: 12), bool allowAuthRetry = true}) async {
    final candidates = _getCandidateUrls(pathAndQuery);
    dynamic lastError;
    http.Response? lastResponse;
    for (final url in candidates) {
      try {
        final res = await http
            .delete(Uri.parse(url), headers: _headers)
            .timeout(timeout);
        if (res.statusCode == 401 && allowAuthRetry && _authToken.isNotEmpty) {
          if (await recoverDeviceAuth()) {
            return await _deleteWithFallback(pathAndQuery, timeout: timeout, allowAuthRetry: false);
          }
        }
        if (res.statusCode >= 200 && res.statusCode < 400) {
          _onSuccessUrl(url);
          return res;
        }
        lastResponse = res;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Network connection failed');
  }

  // =========================================================================
  // AUTHENTICATION & LOGIN FLOWS
  // =========================================================================

  List<String> _getAuthCandidateUrls(String path) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final list = <String>[];

    // Derive primary Central Identity endpoint directly from configured _baseUrl
    try {
      final uri = Uri.parse(_baseUrl);
      final hostBase =
          '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
      list.add('$hostBase/api/identity$cleanPath');
    } catch (_) {}

    if (kIsWeb) {
      final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
      final u1 = 'http://$host:9080/api/identity$cleanPath';
      final u2 = 'http://localhost:9080/api/identity$cleanPath';
      final u3 = 'http://127.0.0.1:9080/api/identity$cleanPath';
      if (!list.contains(u1)) list.add(u1);
      if (!list.contains(u2)) list.add(u2);
      if (!list.contains(u3)) list.add(u3);
    } else if (_isEmulator || AppConstants.isEmulator) {
      final u1 = 'http://10.0.2.2:9080/api/identity$cleanPath';
      final u2 = 'http://127.0.0.1:9080/api/identity$cleanPath';
      final u3 = '${AppConstants.liveServerBaseUrl}/api/identity$cleanPath';
      if (!list.contains(u1)) list.add(u1);
      if (!list.contains(u2)) list.add(u2);
      if (!list.contains(u3)) list.add(u3);
    } else {
      final live = '${AppConstants.liveServerBaseUrl}/api/identity$cleanPath';
      if (!list.contains(live)) list.add(live);
    }
    return list.toSet().toList();
  }

  Future<Map<String, dynamic>> resolveContext({String? email, String? host, String? orgId}) async {
    for (final url in _getAuthCandidateUrls('/resolve-context')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
              body: json.encode({
                if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
                if (host != null && host.trim().isNotEmpty) 'host': host.trim(),
                if (orgId != null && orgId.trim().isNotEmpty) 'org_id': orgId.trim(),
                'app_code': 'shamiit_payment_bridge',
              }),
            )
            .timeout(const Duration(seconds: 6));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          return {'success': true, 'data': data['data']};
        }
      } catch (_) {}
    }
    return {'success': false};
  }

  /// Executes Password-based login against SHAMIIT Central Identity /api/identity/login
  Future<Map<String, dynamic>> loginWithPassword({
    required String email,
    required String password,
    String? orgId,
    String? totpCode,
  }) async {
    final urlCandidates = _getAuthCandidateUrls('/login');

    dynamic lastError;
    for (final url in urlCandidates) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json'
              },
              body: json.encode({
                'email': email.trim(),
                'password': password,
                'app_code': 'shamiit_payment_bridge',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
                if (totpCode != null && totpCode.isNotEmpty) 'totp_code': totpCode,
              }),
            )
            .timeout(const Duration(seconds: 8));

        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          if (data['mfa_required'] == true || data['data']?['mfa_required'] == true) {
            return {
              'success': false,
              'mfa_required': true,
              'mfa_token': data['mfa_token'] ?? data['data']?['mfa_token'],
              'detail': 'Multi-factor authenticator code required.',
            };
          }
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        } else {
          return {
            'success': false,
            'detail': data['detail'] ?? 'Invalid email or password',
          };
        }
      } catch (e) {
        lastError = e;
      }
    }
    return {
      'success': false,
      'detail': 'Connection error: ${lastError ?? 'Server unreachable'}'
    };
  }

  /// Resolves active Google OAuth configuration from central server Vault.
  Future<Map<String, dynamic>> getOAuthProviders() async {
    for (final url in _getAuthCandidateUrls('/login')) {
      final origin = url.replaceFirst('/api/identity/login', '');
      try {
        final res = await http
            .get(Uri.parse('$origin/api/auth/oauth/providers'),
                headers: {'Accept': 'application/json'})
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = json.decode(res.body);
          if (data is Map && data['success'] == true) {
            return {
              'success': true,
              'origin': origin,
              'data': Map<String, dynamic>.from(data['data'] as Map? ?? {}),
            };
          }
        }
      } catch (_) {}
    }
    return {'success': false};
  }

  /// Exchanges a Google OAuth ticket / token against SHAMIIT Central Identity.
  Future<Map<String, dynamic>> loginWithGoogleToken(
    String token, {
    bool isTicket = true,
    String? orgId,
    String? codeVerifier,
  }) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/oauth/google/exchange')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: json.encode({
                if (isTicket) 'oauth_ticket': token.trim() else 'access_token': token.trim(),
                if (codeVerifier != null && codeVerifier.isNotEmpty) 'code_verifier': codeVerifier,
                'app_code': 'shamiit_payment_bridge',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
              }),
            )
            .timeout(const Duration(seconds: 10));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          if (data['mfa_required'] == true || data['data']?['mfa_required'] == true) {
            return {
              'success': false,
              'mfa_required': true,
              'mfa_token': data['mfa_token'] ?? data['data']?['mfa_token'],
              'detail': 'Multi-factor authenticator code required.',
            };
          }
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        }
        return {
          'success': false,
          'detail': data['detail'] ?? 'Google sign-in failed.',
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {
      'success': false,
      'detail': 'Connection error: ${lastError ?? 'Server unreachable'}',
    };
  }

  /// Completes TOTP / backup code 2FA verification for Central Identity login.
  Future<Map<String, dynamic>> verifyMfa({
    required String mfaToken,
    required String code,
  }) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/mfa/verify')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: json.encode({
                'mfa_token': mfaToken.trim(),
                'code': code.trim(),
                'totp_code': code.trim(),
                'app_code': 'shamiit_payment_bridge',
              }),
            )
            .timeout(const Duration(seconds: 10));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        }
        return {
          'success': false,
          'detail': data['detail'] ?? 'Invalid or expired 2FA code.',
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {
      'success': false,
      'detail': 'Connection error: ${lastError ?? 'Server unreachable'}',
    };
  }

  /// Sends one-time passcode to email via Central Identity
  Future<Map<String, dynamic>> sendLoginOtp(String email) async {
    final urlCandidates = _getAuthCandidateUrls('/otp/send');
    dynamic lastError;
    for (final url in urlCandidates) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'identifier': email.trim(),
                'purpose': 'login',
              }),
            )
            .timeout(const Duration(seconds: 8));

        final data = json.decode(res.body);
        return {
          'success': res.statusCode == 200 && data['success'] == true,
          'detail': data['detail'] ??
              data['message'] ??
              (data['success'] == true
                  ? 'OTP sent successfully'
                  : 'Failed to send OTP'),
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: $lastError'};
  }

  /// Verifies OTP code and returns authenticated Central Identity session
  Future<Map<String, dynamic>> verifyLoginOtp({
    required String email,
    required String otp,
    String? orgId,
  }) async {
    final urlCandidates = _getAuthCandidateUrls('/otp/verify');
    dynamic lastError;
    for (final url in urlCandidates) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'identifier': email.trim(),
                'otp': otp.trim(),
                'purpose': 'login',
                'app_code': 'shamiit_payment_bridge',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
              }),
            )
            .timeout(const Duration(seconds: 8));

        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        } else {
          return {
            'success': false,
            'detail': data['detail'] ?? 'Invalid or expired OTP',
          };
        }
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: $lastError'};
  }

  /// Sends password reset OTP via Central Identity
  Future<Map<String, dynamic>> sendForgotPasswordOtp(String email) async {
    final urlCandidates = _getAuthCandidateUrls('/otp/send');
    dynamic lastError;
    for (final url in urlCandidates) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'identifier': email.trim(),
                'purpose': 'password_reset',
              }),
            )
            .timeout(const Duration(seconds: 8));

        final data = json.decode(res.body);
        return {
          'success': res.statusCode == 200 && data['success'] == true,
          'detail': data['detail'] ?? data['message'] ?? 'OTP dispatch initiated',
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Network error: $lastError'};
  }

  /// Resets password with verified OTP via Central Identity
  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    final urlCandidates = _getAuthCandidateUrls('/password/reset');
    dynamic lastError;
    for (final url in urlCandidates) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'identifier': email.trim(),
                'otp': otp.trim(),
                'new_password': newPassword,
              }),
            )
            .timeout(const Duration(seconds: 8));

        final data = json.decode(res.body);
        return {
          'success': res.statusCode == 200 && data['success'] == true,
          'detail': data['detail'] ?? data['message'] ?? 'Password reset successfully',
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Network error: $lastError'};
  }

  Future<Map<String, dynamic>> switchOrganization(String targetOrgId) async {
    for (final url in _getAuthCandidateUrls('/switch-org')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: _bearerOnlyHeaders,
              body: json.encode({
                'org_id': targetOrgId,
                'app_code': 'shamiit_payment_bridge',
              }),
            )
            .timeout(const Duration(seconds: 12));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          WebSocketService().disconnect();
          _deviceToken = '';
          await _processLoginSuccess(data);
          WebSocketService().connect();
          return {'success': true, 'data': data['data']};
        }
        return {'success': false, 'detail': data['detail'] ?? 'Failed to switch organization'};
      } catch (_) {}
    }
    return {'success': false, 'detail': 'Server unreachable'};
  }

  Future<void> _processLoginSuccess(Map<String, dynamic> responseData) async {
    final prefs = await SharedPreferences.getInstance();
    final data = responseData['data'] as Map<String, dynamic>;
    final token = (data['token'] ?? data['access_token'] ?? '').toString();
    final user = (data['user'] as Map?)?.cast<String, dynamic>() ?? {};
    final orgMap = (data['organization'] as Map?)?.cast<String, dynamic>() ?? {};
    final parentMap = (data['parent_organization'] as Map?)?.cast<String, dynamic>();

    final orgId = (orgMap['id'] ??
            orgMap['org_id'] ??
            user['org_id'] ??
            user['institute_id'] ??
            responseData['institute_id'] ??
            '')
        .toString();
    final userEmail = (user['email'] ?? '').toString();
    final userName = (user['full_name'] ?? 'Authorized User').toString();
    final userRole = (user['role'] ?? 'admin').toString();
    final userPhoto =
        (user['avatar_url'] ?? user['photo_url'] ?? user['profile_photo'] ?? '')
            .toString();
    final orgType = (orgMap['org_type'] ?? user['org_type'] ?? '').toString();
    final parentOrgName = (parentMap?['name'] ?? user['parent_org_name'] ?? '').toString();

    _memberships = ((data['memberships'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    // Cache token and org identity first so subsequent requests are authenticated
    _authToken = token;
    _deviceToken = '';
    _instituteId = orgId;
    _orgType = orgType;
    _parentOrgName = parentOrgName;

    var institutionName = (orgMap['name'] ??
            user['org_name'] ??
            user['institute_name'] ??
            responseData['institute_name'] ??
            data['institute_name'] ??
            '')
        .toString();
    if (institutionName.isEmpty && orgId.isNotEmpty) {
      institutionName = await _fetchInstituteName(orgId) ?? 'SHAMIIT Cloud';
    } else if (institutionName.isEmpty) {
      institutionName = 'SHAMIIT Cloud';
    }

    _institutionName = institutionName;

    await SecureTokenStore.writeToken(AppConstants.prefsUserTokenKey, token, prefs);
    await SecureTokenStore.deleteToken(AppConstants.prefsDeviceTokenKey, prefs);
    await prefs.setString(AppConstants.prefsOrgIdKey, orgId);
    await prefs.setString(AppConstants.prefsInstituteIdKey, orgId);
    await prefs.setString(AppConstants.prefsOrgNameKey, institutionName);
    await prefs.setString(AppConstants.prefsInstitutionKey, institutionName);
    await prefs.setString(AppConstants.prefsOrgTypeKey, orgType);
    await prefs.setString(AppConstants.prefsParentOrgNameKey, parentOrgName);
    await prefs.setString(AppConstants.prefsMembershipsKey, json.encode(_memberships));
    await prefs.setString(AppConstants.prefsUserEmailKey, userEmail);
    await prefs.setString(AppConstants.prefsUserNameKey, userName);
    await prefs.setString(AppConstants.prefsUserRoleKey, userRole);
    await prefs.setString(AppConstants.prefsUserPhotoKey, userPhoto);
    await prefs.setBool(AppConstants.prefsIsLoggedInKey, true);

    await PlatformBridge.saveCredentials(
      authToken: token,
      deviceToken: '',
      deviceId: _deviceId,
      orgId: orgId,
      instituteId: orgId,
    );

    // Register this device automatically with the authenticated organization
    await registerDeviceWithBackend();
  }

  Future<String?> _fetchInstituteName(String instituteId) async {
    try {
      final sRes = await _getWithFallback('/org-info?org_id=$instituteId');
      if (sRes.statusCode == 200) {
        final d = json.decode(sRes.body);
        final name = (d['org_name'] ?? d['institute_name'])?.toString();
        if (name != null && name.isNotEmpty && !name.contains('Greenwood')) {
          return name;
        }
      }
      final res = await _getWithFallback('/devices/me?device_id=$_deviceId');
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        final name = (d['org_name'] ?? d['institute_name'])?.toString();
        if (name != null && name.isNotEmpty && !name.contains('Greenwood')) {
          return name;
        }
      }
    } catch (_) {}
    return 'SHAMIIT Cloud';
  }

  Future<bool> registerDeviceWithBackend() async {
    if (_deviceId.isEmpty || _instituteId.isEmpty) return false;
    try {
      final diag = await PlatformBridge.getDiagnostics();
      final body = json.encode({
        'device_id': _deviceId,
        'org_id': _instituteId,
        'institute_id': _instituteId,
        'device_name': 'SHAMIIT Terminal (${_deviceId.length >= 6 ? _deviceId.substring(0, 6) : _deviceId})',
        'model': diag['device_model'] ?? 'Android Terminal',
        'android_version': diag['android_version'] ?? 'Android',
        'app_version': diag['app_version'] ?? '1.0.0',
      });
      final res = await _postWithFallback('/devices/register', body: body, allowAuthRetry: false, bearerOnly: true);
      if (res.statusCode == 200) {
        try {
          final parsed = json.decode(res.body);
          final tok = (parsed['device_token'] ?? parsed['api_key'] ?? parsed['secret_token'])?.toString() ?? '';
          if (tok.isNotEmpty) {
            _deviceToken = tok;
            final prefs = await SharedPreferences.getInstance();
            await SecureTokenStore.writeToken(AppConstants.prefsDeviceTokenKey, tok, prefs);
            await PlatformBridge.saveCredentials(
              authToken: _authToken,
              deviceToken: tok,
              deviceId: _deviceId,
              orgId: _instituteId,
              instituteId: _instituteId,
            );
          }
        } catch (_) {}
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[ApiService] registerDevice error: $e');
      return false;
    }
  }

  Future<void> logout() async {
    for (final url in _getAuthCandidateUrls('/logout')) {
      try {
        await http.post(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 3));
        break;
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    _authToken = '';
    _deviceToken = '';
    _instituteId = '';
    _institutionName = '';
    _orgType = '';
    _parentOrgName = '';
    _memberships = [];
    await SecureTokenStore.deleteToken(AppConstants.prefsUserTokenKey, prefs);
    await SecureTokenStore.deleteToken(AppConstants.prefsDeviceTokenKey, prefs);
    await prefs.remove(AppConstants.prefsOrgIdKey);
    await prefs.remove(AppConstants.prefsOrgNameKey);
    await prefs.remove(AppConstants.prefsOrgTypeKey);
    await prefs.remove(AppConstants.prefsParentOrgNameKey);
    await prefs.remove(AppConstants.prefsMembershipsKey);
    await prefs.remove(AppConstants.prefsInstituteIdKey);
    await prefs.remove(AppConstants.prefsInstitutionKey);
    await prefs.remove(AppConstants.prefsUserEmailKey);
    await prefs.remove(AppConstants.prefsUserNameKey);
    await prefs.remove(AppConstants.prefsUserRoleKey);
    await prefs.remove(AppConstants.prefsUserPhotoKey);
    await prefs.setBool(AppConstants.prefsIsLoggedInKey, false);
    await PlatformBridge.clearCredentials();
    WebSocketService().disconnect();
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool(AppConstants.prefsIsLoggedInKey) ?? false;
    final token = await SecureTokenStore.readToken(AppConstants.prefsUserTokenKey, prefs);
    return loggedIn && token.isNotEmpty;
  }

  // =========================================================================
  // PAYMENT BRIDGE BUSINESS ENDPOINTS
  // =========================================================================

  Future<DashboardData> getDashboardData() async {
    try {
      final res = await _getWithFallback('/dashboard');
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        return DashboardData.fromJson(data);
      } else {
        throw Exception('Failed to load dashboard data: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] getDashboardData network error: $e');
      throw Exception('Network error: Could not reach the server.');
    }
  }

  Future<Map<String, String>> getUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    var photo = prefs.getString(AppConstants.prefsUserPhotoKey) ?? '';
    var email = prefs.getString(AppConstants.prefsUserEmailKey) ?? '';
    var name = prefs.getString(AppConstants.prefsUserNameKey) ?? 'Naresh King';
    var role =
        prefs.getString(AppConstants.prefsUserRoleKey) ?? 'Enterprise Admin';
    var institution = prefs.getString(AppConstants.prefsInstitutionKey) ??
        'Shami Innovation & Technologies LLP';

    // If photo is empty, or email is empty, query the /user-profile endpoint
    if (photo.isEmpty || email.isEmpty) {
      try {
        final res = await _getWithFallback('/user-profile',
            timeout: const Duration(seconds: 3));
        if (res.statusCode == 200) {
          final data = json.decode(res.body);
          if (data['photo_url'] != null &&
              data['photo_url'].toString().isNotEmpty) {
            photo = data['photo_url'].toString();
            await prefs.setString(AppConstants.prefsUserPhotoKey, photo);
          }
          if (data['email'] != null &&
              data['email'].toString().isNotEmpty &&
              email.isEmpty) {
            email = data['email'].toString();
            await prefs.setString(AppConstants.prefsUserEmailKey, email);
          }
          if (data['name'] != null && data['name'].toString().isNotEmpty) {
            name = data['name'].toString();
            await prefs.setString(AppConstants.prefsUserNameKey, name);
          }
          if (data['role'] != null && data['role'].toString().isNotEmpty) {
            role = data['role'].toString();
            await prefs.setString(AppConstants.prefsUserRoleKey, role);
          }
          if (data['institution'] != null &&
              data['institution'].toString().isNotEmpty) {
            institution = data['institution'].toString();
            await prefs.setString(
                AppConstants.prefsInstitutionKey, institution);
          }
        }
      } catch (_) {}
    }

    return {
      'name': name,
      'email': email.isNotEmpty ? email : 'admin@shamiit.com',
      'role': role,
      'institution': institution,
      'photo_url': photo,
    };
  }

  Future<MatchedPaymentsAnalytics> getMatchedPaymentsAnalytics({
    String timeframe = 'today',
    String? startDate,
    String? endDate,
  }) async {
    try {
      String path = '/analytics/matched-payments?timeframe=$timeframe';
      if (startDate != null && startDate.isNotEmpty) {
        path += '&start_date=$startDate';
      }
      if (endDate != null && endDate.isNotEmpty) {
        path += '&end_date=$endDate';
      }
      final res = await _getWithFallback(path);
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        return MatchedPaymentsAnalytics.fromJson(data);
      }
      return MatchedPaymentsAnalytics.empty(timeframe);
    } catch (e) {
      debugPrint('[ApiService] getMatchedPaymentsAnalytics error: $e');
      return MatchedPaymentsAnalytics.empty(timeframe);
    }
  }

  Future<NotificationsResult> getNotificationsWithSummary(
      {String status = 'All'}) async {
    try {
      final cleanStatus = status.split(' ').first;
      final res = await _getWithFallback(
          '/notifications?status=$cleanStatus&limit=100');
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final List<dynamic> items = data['items'] ?? [];
        final parsedItems =
            items.map((e) => PaymentNotificationItem.fromJson(e)).toList();
        final summary = data['summary'] as Map<String, dynamic>? ?? {};
        return NotificationsResult(
          items: parsedItems,
          allCount: (summary['all'] as num?)?.toInt() ?? parsedItems.length,
          matchedCount: (summary['matched'] as num?)?.toInt() ??
              parsedItems.where((i) => i.isMatched).length,
          unmatchedCount: (summary['unmatched'] as num?)?.toInt() ??
              parsedItems.where((i) => i.isUnmatched).length,
          ignoredCount: (summary['ignored'] as num?)?.toInt() ??
              parsedItems.where((i) => i.isIgnored).length,
        );
      } else {
        throw Exception('Failed to load notifications: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] getNotifications network error: $e');
      // If server is unreachable or wrong URL configured, rethrow so the UI can display
      // the unreachable state honestly rather than showing stale/mismatched data.
      throw Exception('Could not reach configured server: $e');
    }
  }

  Future<List<PaymentNotificationItem>> getNotifications(
      {String status = 'All'}) async {
    final res = await getNotificationsWithSummary(status: status);
    return res.items;
  }

  Future<Map<String, int>> getTransactionsSummary() async {
    try {
      final res = await _getWithFallback('/transactions/summary');
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        return {
          'successful': data['successful'] ?? 0,
          'pending': data['pending'] ?? 0,
          'unmatched': data['unmatched'] ?? 0,
          'refunds': data['refunds'] ?? 0,
        };
      } else {
        throw Exception(
            'Failed to load transaction summary: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] getTransactionsSummary network error: $e');
      throw Exception('Network error: Could not reach the server.');
    }
  }

  Future<List<TransactionItem>> getTransactions(
      {String status = 'All', String? search}) async {
    try {
      var path = '/transactions?status=$status&limit=100';
      if (search != null && search.isNotEmpty) {
        path += '&search=${Uri.encodeComponent(search)}';
      }
      final res = await _getWithFallback(path);
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final List<dynamic> items = data['items'] ?? [];
        return items.map((e) => TransactionItem.fromJson(e)).toList();
      } else {
        throw Exception('Failed to load transactions: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] getTransactions network error: $e');
      throw Exception('Network error: Could not reach the server.');
    }
  }

  Future<TransactionItem?> getTransactionDetails(String id) async {
    try {
      final res = await _getWithFallback('/transactions/$id');
      if (res.statusCode == 200) {
        return TransactionItem.fromJson(json.decode(res.body));
      } else {
        throw Exception(
            'Failed to load transaction details: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] getTransactionDetails network error: $e');
      throw Exception('Network error: Could not reach the server.');
    }
  }

  Future<BridgeSettings> getSettings() async {
    try {
      final res = await _getWithFallback('/settings');
      if (res.statusCode == 200) {
        return BridgeSettings.fromJson(json.decode(res.body));
      }
    } catch (e) {
      debugPrint('[ApiService] getSettings network fallback: $e');
    }
    return BridgeSettings();
  }

  Future<bool> updateSettings(BridgeSettings settings) async {
    try {
      final res = await _putWithFallback(
        '/settings',
        body: json.encode(settings.toJson()),
      );
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[ApiService] updateSettings error: $e');
      return false;
    }
  }

  Future<List<MonitoredAppItem>> getMonitoredApps() async {
    try {
      final res = await _getWithFallback('/monitored-apps');
      if (res.statusCode == 200) {
        final dynamic decoded = json.decode(res.body);
        final dynamic rawList = decoded is List
            ? decoded
            : (decoded is Map
                ? (decoded['data'] ??
                    decoded['monitored_apps'] ??
                    decoded['items'])
                : null);
        if (rawList is List && rawList.isNotEmpty) {
          return rawList
              .whereType<Map>()
              .map((e) => MonitoredAppItem.fromJson(
                  Map<String, dynamic>.from(e)))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[ApiService] getMonitoredApps network fallback: $e');
    }
    return [
      MonitoredAppItem(
          id: '1',
          name: 'PhonePe',
          packageName: 'com.phonepe.app',
          isEnabled: true),
      MonitoredAppItem(
          id: '2',
          name: 'Google Pay',
          packageName: 'com.google.android.apps.nbu.paisa.user',
          isEnabled: true),
      MonitoredAppItem(
          id: '3',
          name: 'Paytm',
          packageName: 'net.one97.paytm',
          isEnabled: true),
      MonitoredAppItem(
          id: '4',
          name: 'BHIM UPI',
          packageName: 'in.org.npci.upiapp',
          isEnabled: true),
    ];
  }

  Future<bool> addMonitoredApp(String name, String packageName,
      {String? iconName}) async {
    try {
      final body = json.encode({
        'app_name': name.trim(),
        'package_name': packageName.trim(),
        'is_enabled': true,
        'icon_name': iconName ?? 'payment',
        'device_id': _deviceId.isNotEmpty ? _deviceId : null,
      });
      final res = await _postWithFallback('/monitored-apps', body: body);
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (e) {
      debugPrint('[ApiService] addMonitoredApp error: $e');
      return false;
    }
  }

  Future<bool> deleteMonitoredApp(String appId) async {
    try {
      final res = await _deleteWithFallback('/monitored-apps/$appId');
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[ApiService] deleteMonitoredApp error: $e');
      return false;
    }
  }

  Future<bool> sendHeartbeat() async {
    try {
      final diag = await PlatformBridge.getDiagnostics();
      final body = json.encode({
        'device_id': _deviceId,
        'listener_active': diag['listener_service_running'] ?? true,
        'notification_access_granted':
            diag['notification_access_granted'] ?? true,
        'battery_level': diag['battery_level'] ?? 100,
        'pending_queue_count': diag['pending_queue_count'] ?? 0,
        'memory_usage_mb': 64,
      });
      final res = await _postWithFallback('/devices/heartbeat', body: body);
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[ApiService] sendHeartbeat error: $e');
      return false;
    }
  }

  Future<bool> toggleMonitoredApp(String appId, bool isEnabled) async {
    try {
      final res = await _putWithFallback(
          '/monitored-apps/$appId?is_enabled=$isEnabled');
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[ApiService] toggleMonitoredApp error: $e');
      return false;
    }
  }

  Future<bool> testConnection({String? targetUrl}) async {
    final target = (targetUrl != null && targetUrl.trim().isNotEmpty)
        ? targetUrl.trim().replaceAll(RegExp(r'/+$'), '')
        : _baseUrl;
    if (target.isEmpty) return false;

    final cleanTarget = target.replaceAll(RegExp(r'/+$'), '');
    final url = cleanTarget.endsWith('/sync/test')
        ? cleanTarget
        : '$cleanTarget/sync/test';

    try {
      final res = await http.post(
        Uri.parse(url),
        headers: _headers,
      ).timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 400;
    } catch (e) {
      debugPrint('[ApiService] testConnection directly failed for $url: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> syncNow() async {
    try {
      final res = await _postWithFallback('/sync');
      if (res.statusCode == 200) {
        return json.decode(res.body);
      }
      return {
        'success': false,
        'synced_count': 0,
        'error': 'Server returned HTTP ${res.statusCode}',
      };
    } catch (e) {
      debugPrint('[ApiService] syncNow error: $e');
      return {'success': false, 'synced_count': 0, 'error': e.toString()};
    }
  }

  Future<bool> triggerSync() async {
    final res = await syncNow();
    return res['success'] == true;
  }

  Future<List<Map<String, dynamic>>> getCustomParsers() async {
    try {
      final res = await _getWithFallback('/custom-parsers');
      if (res.statusCode == 200) {
        final List<dynamic> data = json.decode(res.body);
        return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (e) {
      debugPrint('[ApiService] getCustomParsers error: $e');
    }
    return [];
  }

  Future<bool> saveCustomParser({
    required String packageName,
    String? appName,
    String? rulesJson,
    String? amountRegex,
    String? senderRegex,
    String? referenceRegex,
    String? bankRegex,
    String? titleMatchMode,
    String? titleMatchValue,
    String? requiredKeywords,
    String? ignoreKeywords,
    bool? caseSensitive,
    bool isActive = true,
  }) async {
    try {
      final body = json.encode({
        'package_name': packageName.trim(),
        'app_name': appName?.trim() ?? 'Custom App',
        'rules_json': rulesJson,
        'title_match_mode': titleMatchMode ?? 'ANY',
        'title_match_value': titleMatchValue?.trim(),
        'required_keywords': requiredKeywords?.trim(),
        'ignore_keywords': ignoreKeywords?.trim(),
        'case_sensitive': caseSensitive ?? false,
        'amount_regex': amountRegex?.trim(),
        'sender_regex': senderRegex?.trim(),
        'reference_regex': referenceRegex?.trim(),
        'bank_regex': bankRegex?.trim(),
        'is_active': isActive,
      });
      final res = await _postWithFallback('/custom-parsers', body: body);
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (e) {
      debugPrint('[ApiService] saveCustomParser error: $e');
      return false;
    }
  }

  Future<bool> deleteCustomParser(String packageName) async {
    try {
      final res = await _deleteWithFallback('/custom-parsers/$packageName');
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[ApiService] deleteCustomParser error: $e');
      return false;
    }
  }
}
