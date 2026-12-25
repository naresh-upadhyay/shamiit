import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';
import '../core/platform_bridge.dart';
import '../models/sms_models.dart';
import 'secure_token_store.dart';
import 'websocket_service.dart';
import 'mobile_lookup_service.dart';

enum GatewayConnectionState { online, offline, connecting, authError }

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  String _baseUrl = AppConstants.liveSmsApiBaseUrl;
  String _instituteId = '';
  String _institutionName = '';
  String _orgType = '';
  String _parentOrgName = '';
  String _deviceId = '';
  String _authToken = '';
  String _deviceToken = '';
  List<Map<String, dynamic>> _memberships = [];
  bool _isEmulator = false;

  GatewayConnectionState connectionState = GatewayConnectionState.connecting;
  DateTime? lastSuccessfulSync;
  DateTime? lastSuccessfulRequest;
  int? lastApiLatencyMs;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isEmulator = await PlatformBridge.isEmulator();
    AppConstants.isEmulator = _isEmulator;

    var storedDeviceId = prefs.getString(AppConstants.prefsDeviceIdKey);
    if (storedDeviceId == null || storedDeviceId.isEmpty) {
      storedDeviceId = await PlatformBridge.getUniqueDeviceId();
      await prefs.setString(AppConstants.prefsDeviceIdKey, storedDeviceId);
    }
    _deviceId = storedDeviceId;

    _instituteId = prefs.getString(AppConstants.prefsOrgIdKey) ??
        prefs.getString(AppConstants.prefsInstituteIdKey) ??
        '';
    _institutionName = prefs.getString(AppConstants.prefsOrgNameKey) ??
        prefs.getString(AppConstants.prefsInstitutionKey) ??
        '';
    _orgType = prefs.getString(AppConstants.prefsOrgTypeKey) ?? '';
    _parentOrgName = prefs.getString(AppConstants.prefsParentOrgNameKey) ?? '';
    _authToken = await SecureTokenStore.readToken(AppConstants.prefsUserTokenKey, prefs);
    _deviceToken = await SecureTokenStore.readToken(AppConstants.prefsDeviceTokenKey, prefs);
    final memRaw = prefs.getString(AppConstants.prefsMembershipsKey);
    if (memRaw != null && memRaw.isNotEmpty) {
      try {
        _memberships = (json.decode(memRaw) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {}
    }

    final savedUrl = prefs.getString(AppConstants.prefsServerUrlKey);
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      final lower = savedUrl.toLowerCase();
      if (lower.contains('sms.shamiit.com') ||
          lower.contains('eduapi.shamiit.com') ||
          lower.contains('erp.edushamiit.in')) {
        // Migrate deprecated placeholder/legacy host from older installs to live shamiit.com
        _baseUrl = AppConstants.liveSmsApiBaseUrl;
        await prefs.setString(AppConstants.prefsServerUrlKey, _baseUrl);
        await PlatformBridge.saveLocalSettings({'server_url': _baseUrl});
      } else {
        _baseUrl = _normalizeApiBase(savedUrl);
      }
    } else {
      _baseUrl = AppConstants.getDefaultApiUrl();
      await prefs.setString(AppConstants.prefsServerUrlKey, _baseUrl);
      await PlatformBridge.saveLocalSettings({'server_url': _baseUrl});
    }

    await PlatformBridge.saveCredentials(
      authToken: _authToken,
      deviceToken: _deviceToken,
      deviceId: _deviceId,
      orgId: _instituteId,
      instituteId: _instituteId,
    );

    if (_authToken.isNotEmpty) {
      registerDeviceWithBackend().catchError((_) => false);
    }
    final apiOrigin = Uri.tryParse(_baseUrl)?.origin ?? _baseUrl;
    if (apiOrigin.isNotEmpty) {
      MobileLookupService.instance.preload(
        apiOrigin,
        const ['SMS_PRIORITY', 'SMS_DIRECTION'],
      );
    }
  }

  String _normalizeApiBase(String raw) {
    final clean = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.endsWith('/api/v1')) return clean;
    if (clean.endsWith('/api')) return '${clean}v1'.replaceFirst('/apiv1', '/api/v1');
    return '$clean/api/v1';
  }

  String get displayServerHost {
    try {
      final u = Uri.parse(_baseUrl);
      return '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}';
    } catch (_) {
      return _baseUrl;
    }
  }

  String get baseUrl => _baseUrl;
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
  String get authToken => _authToken;
  String get deviceToken => _deviceToken;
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
  String? lastAuthErrorDetail;

  Future<bool> recoverDeviceAuth() async {
    if (_isRecoveringAuth || _authToken.isEmpty) return false;
    _isRecoveringAuth = true;
    try {
      final ok = await registerDeviceWithBackend();
      if (ok) {
        lastAuthErrorDetail = null;
        connectionState = GatewayConnectionState.online;
        WebSocketService().connect();
      }
      return ok;
    } finally {
      _isRecoveringAuth = false;
    }
  }

  Future<void> setServerUrl(String newUrl) async {
    if (newUrl.trim().isEmpty) return;
    final normalized = _normalizeApiBase(newUrl);
    final parsed = Uri.tryParse(normalized);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      throw ArgumentError('Invalid server URL');
    }
    final isLocalHost = parsed.host == 'localhost' || parsed.host == '127.0.0.1' || parsed.host == '10.0.2.2';
    if (parsed.scheme.toLowerCase() != 'https' && !(isLocalHost && parsed.scheme.toLowerCase() == 'http')) {
      throw ArgumentError('Server URL must use HTTPS (HTTP allowed only for localhost/10.0.2.2)');
    }
    _baseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefsServerUrlKey, _baseUrl);
    await PlatformBridge.saveLocalSettings({'server_url': _baseUrl});
    WebSocketService().connect();
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Object? body,
    Duration timeout = const Duration(seconds: 12),
    bool allowAuthRetry = true,
    bool bearerOnly = false,
  }) async {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final url = '$_baseUrl$cleanPath';
    final sw = Stopwatch()..start();
    final hdrs = bearerOnly ? _bearerOnlyHeaders : _headers;
    try {
      late http.Response res;
      final uri = Uri.parse(url);
      switch (method) {
        case 'GET':
          res = await http.get(uri, headers: hdrs).timeout(timeout);
          break;
        case 'POST':
          res = await http.post(uri, headers: hdrs, body: body).timeout(timeout);
          break;
        case 'PUT':
          res = await http.put(uri, headers: hdrs, body: body).timeout(timeout);
          break;
        case 'DELETE':
          res = await http.delete(uri, headers: hdrs).timeout(timeout);
          break;
        default:
          throw UnsupportedError(method);
      }
      sw.stop();
      lastApiLatencyMs = sw.elapsedMilliseconds;
      lastSuccessfulRequest = DateTime.now();

      // Auto-recover stale/invalid device token once using Bearer JWT
      if (allowAuthRetry &&
          !bearerOnly &&
          res.statusCode == 401 &&
          _authToken.isNotEmpty &&
          cleanPath != '/device/register') {
        final recovered = await recoverDeviceAuth();
        if (recovered) {
          return await _request(method, path, body: body, timeout: timeout, allowAuthRetry: false);
        }
      }

      if (res.statusCode == 401 || res.statusCode == 403) {
        connectionState = GatewayConnectionState.authError;
        try {
          final parsed = json.decode(res.body);
          if (parsed is Map && parsed['detail'] != null) {
            lastAuthErrorDetail = parsed['detail'].toString();
          }
        } catch (_) {
          lastAuthErrorDetail = 'HTTP ${res.statusCode} authentication error';
        }
      } else if (res.statusCode < 500) {
        connectionState = GatewayConnectionState.online;
        lastAuthErrorDetail = null;
      }
      return res;
    } catch (e) {
      connectionState = GatewayConnectionState.offline;
      rethrow;
    }
  }

  // =========================================================================
  // CENTRAL IDENTITY AUTHENTICATION FLOWS (/api/identity/*)
  // =========================================================================
  List<String> _getAuthCandidateUrls(String path) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final list = <String>[];
    try {
      final uri = Uri.parse(_baseUrl);
      final hostBase = '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
      list.add('$hostBase/api/identity$cleanPath');
    } catch (_) {}

    if (kIsWeb) {
      list.add('http://127.0.0.1:9080/api/identity$cleanPath');
      list.add('http://localhost:9080/api/identity$cleanPath');
    } else if (_isEmulator || AppConstants.isEmulator) {
      list.add('http://10.0.2.2:9080/api/identity$cleanPath');
      list.add('http://127.0.0.1:9080/api/identity$cleanPath');
      list.add('${AppConstants.liveServerBaseUrl}/api/identity$cleanPath');
    } else {
      list.add('${AppConstants.liveServerBaseUrl}/api/identity$cleanPath');
    }
    return list.toSet().toList();
  }

  Future<Map<String, dynamic>> loginWithPassword({
    required String email,
    required String password,
    String? orgId,
    String? totpCode,
  }) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/login')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
              body: json.encode({
                'email': email.trim(),
                'password': password,
                'app_code': 'shamiit_sms_gateway',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
                if (totpCode != null && totpCode.isNotEmpty) 'totp_code': totpCode,
              }),
            )
            .timeout(const Duration(seconds: 15));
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
        return {'success': false, 'detail': data['detail'] ?? 'Invalid email or password'};
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: ${lastError ?? 'Server unreachable'}'};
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
                'app_code': 'shamiit_sms_gateway',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
              }),
            )
            .timeout(const Duration(seconds: 12));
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
        return {'success': false, 'detail': data['detail'] ?? 'Google sign-in failed.'};
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: ${lastError ?? 'Server unreachable'}'};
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
                'app_code': 'shamiit_sms_gateway',
              }),
            )
            .timeout(const Duration(seconds: 12));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        }
        return {'success': false, 'detail': data['detail'] ?? 'Invalid or expired 2FA code.'};
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: ${lastError ?? 'Server unreachable'}'};
  }

  Future<Map<String, dynamic>> sendLoginOtp(String email) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/otp/send')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({'identifier': email.trim(), 'purpose': 'login'}),
            )
            .timeout(const Duration(seconds: 15));
        final data = json.decode(res.body);
        return {
          'success': res.statusCode == 200 && data['success'] == true,
          'detail': data['detail'] ?? data['message'] ?? (data['success'] == true ? 'OTP sent successfully' : 'Failed to send OTP'),
        };
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: $lastError'};
  }

  Future<Map<String, dynamic>> verifyLoginOtp({required String email, required String otp, String? orgId}) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/otp/verify')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'identifier': email.trim(),
                'otp': otp.trim(),
                'purpose': 'login',
                'app_code': 'shamiit_sms_gateway',
                if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
              }),
            )
            .timeout(const Duration(seconds: 15));
        final data = json.decode(res.body);
        if (res.statusCode == 200 && data['success'] == true) {
          await _processLoginSuccess(data);
          return {'success': true, 'data': data['data']};
        }
        return {'success': false, 'detail': data['detail'] ?? 'Invalid or expired OTP'};
      } catch (e) {
        lastError = e;
      }
    }
    return {'success': false, 'detail': 'Connection error: $lastError'};
  }

  Future<Map<String, dynamic>> sendForgotPasswordOtp(String email) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/otp/send')) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: json.encode({'identifier': email.trim(), 'purpose': 'password_reset'}),
            )
            .timeout(const Duration(seconds: 15));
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

  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    dynamic lastError;
    for (final url in _getAuthCandidateUrls('/password/reset')) {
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
            .timeout(const Duration(seconds: 15));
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
                'app_code': 'shamiit_sms_gateway',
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

    final orgId = (orgMap['id'] ?? orgMap['org_id'] ?? user['org_id'] ?? user['institute_id'] ?? responseData['institute_id'] ?? _instituteId).toString();
    final userEmail = (user['email'] ?? '').toString();
    final userName = (user['full_name'] ?? 'Gateway Administrator').toString();
    final userRole = (user['role'] ?? 'admin').toString();
    final userPhoto = (user['avatar_url'] ?? user['photo_url'] ?? '').toString();
    final orgType = (orgMap['org_type'] ?? user['org_type'] ?? '').toString();
    final parentOrgName = (parentMap?['name'] ?? user['parent_org_name'] ?? '').toString();
    var institution = (orgMap['name'] ?? user['org_name'] ?? user['institute_name'] ?? responseData['institute_name'] ?? '').toString();
    if (institution.isEmpty) institution = 'SHAMIIT Cloud';

    _memberships = ((data['memberships'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    _authToken = token;
    _deviceToken = '';
    _instituteId = orgId;
    _institutionName = institution;
    _orgType = orgType;
    _parentOrgName = parentOrgName;
    lastAuthErrorDetail = null;

    await SecureTokenStore.writeToken(AppConstants.prefsUserTokenKey, token, prefs);
    await SecureTokenStore.deleteToken(AppConstants.prefsDeviceTokenKey, prefs);
    await prefs.setString(AppConstants.prefsOrgIdKey, orgId);
    await prefs.setString(AppConstants.prefsInstituteIdKey, orgId);
    await prefs.setString(AppConstants.prefsOrgNameKey, institution);
    await prefs.setString(AppConstants.prefsInstitutionKey, institution);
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

    await registerDeviceWithBackend();
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await SecureTokenStore.readToken(AppConstants.prefsUserTokenKey, prefs);
    return token.isNotEmpty && (prefs.getBool(AppConstants.prefsIsLoggedInKey) ?? false);
  }

  Future<Map<String, String>> getUserProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'name': prefs.getString(AppConstants.prefsUserNameKey) ?? 'Gateway Admin',
      'email': prefs.getString(AppConstants.prefsUserEmailKey) ?? '',
      'role': prefs.getString(AppConstants.prefsUserRoleKey) ?? 'Enterprise Admin',
      'institution': prefs.getString(AppConstants.prefsInstitutionKey) ?? _institutionName,
      'photo_url': prefs.getString(AppConstants.prefsUserPhotoKey) ?? '',
    };
  }

  Future<void> logout() async {
    for (final url in _getAuthCandidateUrls('/logout')) {
      try {
        await http.post(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 3));
        break;
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await SecureTokenStore.deleteToken(AppConstants.prefsUserTokenKey, prefs);
    await SecureTokenStore.deleteToken(AppConstants.prefsDeviceTokenKey, prefs);
    await prefs.remove(AppConstants.prefsOrgIdKey);
    await prefs.remove(AppConstants.prefsOrgNameKey);
    await prefs.remove(AppConstants.prefsOrgTypeKey);
    await prefs.remove(AppConstants.prefsParentOrgNameKey);
    await prefs.remove(AppConstants.prefsMembershipsKey);
    await prefs.remove(AppConstants.prefsInstituteIdKey);
    await prefs.remove(AppConstants.prefsInstitutionKey);
    await prefs.setBool(AppConstants.prefsIsLoggedInKey, false);
    _authToken = '';
    _deviceToken = '';
    _instituteId = '';
    _institutionName = '';
    _orgType = '';
    _parentOrgName = '';
    _memberships = [];
    await PlatformBridge.clearCredentials();
    WebSocketService().disconnect();
  }

  // =========================================================================
  // DEVICE REGISTRATION, SYNC & HEARTBEAT
  // =========================================================================
  Future<bool> registerDeviceWithBackend() async {
    if (_authToken.isEmpty) return false;
    try {
      final diag = await PlatformBridge.getDiagnostics();
      final res = await _request(
        'POST',
        '/device/register',
        allowAuthRetry: false,
        bearerOnly: true,
        body: json.encode({
          'device_id': _deviceId,
          'device_name': diag['device_model'] ?? 'Android Gateway',
          'model': diag['model'] ?? 'Android Device',
          'manufacturer': diag['manufacturer'] ?? '',
          'android_version': diag['android_version'] ?? 'Android',
          'app_version': AppConstants.appVersion,
          'org_id': _instituteId,
          'institute_id': _instituteId,
        }),
      );
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        final tok = d['device_token'] as String?;
        if (tok != null && tok.isNotEmpty) {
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
        connectionState = GatewayConnectionState.online;
        lastAuthErrorDetail = null;
        lastSuccessfulSync = DateTime.now();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> renewDeviceToken() async {
    final res = await _request('POST', '/device/token/renew?device_id=$_deviceId');
    final data = json.decode(res.body) as Map<String, dynamic>;
    if (res.statusCode == 200 && data['device_token'] != null) {
      _deviceToken = data['device_token'] as String;
      final prefs = await SharedPreferences.getInstance();
      await SecureTokenStore.writeToken(AppConstants.prefsDeviceTokenKey, _deviceToken, prefs);
      await PlatformBridge.saveCredentials(deviceToken: _deviceToken);
    }
    return data;
  }

  Future<bool> setEmergencyDisable(bool disabled) async {
    await PlatformBridge.saveLocalSettings({'emergency_disabled': disabled});
    try {
      final res = await _request('POST', '/device/emergency-disable?disabled=$disabled&device_id=$_deviceId');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> testConnection({String? targetUrl}) async {
    final target = (targetUrl != null && targetUrl.trim().isNotEmpty)
        ? _normalizeApiBase(targetUrl)
        : _baseUrl;
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(Uri.parse('$target/sms-gateway/health'), headers: _headers)
          .timeout(const Duration(seconds: 5));
      sw.stop();
      if (res.statusCode == 200) {
        lastApiLatencyMs = sw.elapsedMilliseconds;
        lastSuccessfulRequest = DateTime.now();
        connectionState = GatewayConnectionState.online;
        return true;
      }
      return false;
    } catch (_) {
      connectionState = GatewayConnectionState.offline;
      return false;
    }
  }

  Future<Map<String, dynamic>> syncNow() async {
    if (_deviceToken.isEmpty && _authToken.isNotEmpty) {
      await registerDeviceWithBackend();
    }
    final nativeSync = await PlatformBridge.syncNow();
    try {
      final sims = await PlatformBridge.discoverSims();
      final res = await _request(
        'POST',
        '/device/sync',
        body: json.encode({'device_id': _deviceId, 'sims': sims}),
      );
      if (res.statusCode == 200) {
        lastSuccessfulSync = DateTime.now();
        return {...nativeSync, ...json.decode(res.body), 'success': true};
      }
    } catch (_) {}
    return nativeSync;
  }

  // =========================================================================
  // SIM & DEVICE CONFIGURATION
  // =========================================================================
  Future<Map<String, dynamic>> getSimConfiguration() async {
    final localSims = await PlatformBridge.discoverSims();
    final localCfg = await PlatformBridge.getLocalSettings();
    try {
      final res = await _request('GET', '/sms/sim-configuration?device_id=$_deviceId');
      if (res.statusCode == 200) {
        final body = json.decode(res.body) as Map<String, dynamic>;
        final backendSims = (body['sims'] as List<dynamic>? ?? [])
            .map((e) => SimInfo.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList();
        final resolvedSims = localSims.isNotEmpty
            ? localSims.map((m) {
                final s = SimInfo.fromMap(m);
                if (s.phoneNumber == null || s.phoneNumber!.isEmpty) {
                  final match = backendSims.where((b) => b.subscriptionId == s.subscriptionId).firstOrNull;
                  if (match?.phoneNumber != null && match!.phoneNumber!.isNotEmpty) {
                    s.phoneNumber = match.phoneNumber;
                  }
                }
                return s;
              }).toList()
            : backendSims;
        return {
          'sims': resolvedSims,
          'configuration': body['configuration'] ?? localCfg,
        };
      }
    } catch (_) {}
    return {
      'sims': localSims.map(SimInfo.fromMap).toList(),
      'configuration': localCfg,
    };
  }

  Future<Map<String, dynamic>> saveSimConfiguration({
    required List<SimInfo> sims,
    required Map<String, dynamic> configuration,
  }) async {
    for (final s in sims) {
      await PlatformBridge.setSimUsageMode(s.subscriptionId, s.usageMode);
      if (s.phoneNumber != null && s.phoneNumber!.trim().isNotEmpty) {
        await PlatformBridge.setSimPhoneNumber(s.subscriptionId, s.phoneNumber!.trim());
      }
    }
    await PlatformBridge.saveLocalSettings(configuration);

    try {
      final res = await _request(
        'POST',
        '/device/sim-configuration',
        body: json.encode({
          'device_id': _deviceId,
          'sims': sims.map((e) => e.toMap()).toList(),
          ...configuration,
        }),
      );
      if (res.statusCode == 200) {
        lastSuccessfulSync = DateTime.now();
        return json.decode(res.body) as Map<String, dynamic>;
      }
      return {
        'success': false,
        'offline_saved': true,
        'status_code': res.statusCode,
        'error': 'Server rejected configuration (HTTP ${res.statusCode})',
        'conflicts': [],
      };
    } catch (e) {
      return {
        'success': false,
        'offline_saved': true,
        'error': e.toString(),
        'conflicts': [],
      };
    }
  }

  Future<Map<String, dynamic>> getDeviceConfiguration() async {
    final local = await PlatformBridge.getLocalSettings();
    try {
      final res = await _request('GET', '/device/configuration?device_id=$_deviceId');
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {'configuration': local};
  }

  Future<bool> updateDeviceConfiguration(Map<String, dynamic> cfg) async {
    await PlatformBridge.saveLocalSettings(cfg);
    try {
      final res = await _request(
        'PUT',
        '/device/configuration',
        body: json.encode({'device_id': _deviceId, ...cfg}),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // =========================================================================
  // SMS SENDING, HISTORY, DETAILS & STATISTICS
  // =========================================================================
  Future<Map<String, dynamic>> submitSms({
    required List<String> recipients,
    required String messageBody,
    int? subscriptionId,
    int? simSlot,
    String priority = 'NORMAL',
    String? scheduledAt,
    String? expiresAt,
    String? templateId,
    Map<String, dynamic>? templateVariables,
    String applicationSource = 'SMS Gateway App',
    String? referenceId,
    bool deliveryReportRequested = true,
  }) async {
    final isScheduled = scheduledAt != null && scheduledAt.trim().isNotEmpty;

    // Scheduled messages always use FastAPI as source of truth
    if (isScheduled) {
      final res = await _request(
        'POST',
        '/sms/send',
        body: json.encode({
          'recipients': recipients,
          'message_body': messageBody,
          'subscription_id': subscriptionId,
          'sim_slot': simSlot,
          'priority': priority,
          'scheduled_at': scheduledAt,
          'expires_at': expiresAt,
          'template_id': templateId,
          'template_variables': templateVariables,
          'application_source': applicationSource,
          'reference_id': referenceId,
          'delivery_report_requested': deliveryReportRequested,
          'device_id': _deviceId,
        }),
      );
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
      final err = json.decode(res.body);
      throw Exception(err['detail'] ?? 'Failed to schedule SMS');
    }

    // Immediate send: submit to FastAPI to get authoritative message UUIDs if online,
    // and dispatch directly via native Android SmsManager when on Android hardware.
    List<String>? clientUuids;
    if (PlatformBridge.isAndroid) {
      final results = <Map<String, dynamic>>[];
      for (final r in recipients) {
        final nativeRes = await PlatformBridge.sendNativeSms(
          recipient: r,
          messageBody: messageBody,
          subscriptionId: subscriptionId,
          deliveryReportRequested: deliveryReportRequested,
          applicationSource: applicationSource,
          referenceId: referenceId,
          priority: priority,
        );
        results.add(nativeRes);
      }
      clientUuids = results
          .map((e) => e['message_uuid']?.toString() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
      final anyOk = results.any((e) => e['success'] == true);
      final firstErr = results.firstWhere((e) => e['success'] != true, orElse: () => {})['error'];
      try {
        await _request(
          'POST',
          '/device/sync',
          body: json.encode({
            'device_id': _deviceId,
            'outbound_messages': results
                .asMap()
                .entries
                .map((entry) => {
                      'message_uuid': entry.value['message_uuid'],
                      'recipient_number': recipients[entry.key],
                      'message_body': messageBody,
                      'sending_subscription_id': entry.value['subscription_id'] ?? subscriptionId,
                      'sending_sim_slot': entry.value['sim_slot'] ?? simSlot,
                      'carrier_name': entry.value['carrier_name'],
                      'application_source': applicationSource,
                      'reference_id': referenceId,
                      'priority': priority,
                      'status': entry.value['status'] ?? 'SENDING',
                      'failure_reason': entry.value['error'],
                      'delivery_report_requested': deliveryReportRequested,
                    })
                .toList(),
          }),
        );
      } catch (_) {}

      return {
        'success': anyOk,
        'count': results.length,
        'status': anyOk ? 'SENDING' : 'FAILED',
        'message_uuids': clientUuids,
        if (!anyOk) 'error': firstErr ?? 'Failed to send SMS',
      };
    } else {
      final res = await _request(
        'POST',
        '/sms/send',
        body: json.encode({
          'recipients': recipients,
          'message_body': messageBody,
          'subscription_id': subscriptionId,
          'sim_slot': simSlot,
          'priority': priority,
          'expires_at': expiresAt,
          'template_id': templateId,
          'template_variables': templateVariables,
          'application_source': applicationSource,
          'reference_id': referenceId,
          'delivery_report_requested': deliveryReportRequested,
          'device_id': _deviceId,
        }),
      );
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
      final err = json.decode(res.body);
      throw Exception(err['detail'] ?? 'Failed to send SMS');
    }
  }

  Future<List<SmsMessageRecord>> getSmsHistory({
    String? status,
    String? direction,
    int? simSlot,
    String? application,
    String? search,
    String? startDate,
    String? endDate,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      final params = <String, String>{
        'limit': limit.toString(),
        'offset': offset.toString(),
        if (status != null && status != 'ALL') 'status': status,
        if (direction != null && direction != 'ALL') 'direction': direction,
        if (simSlot != null) 'sim_slot': simSlot.toString(),
        if (application != null && application != 'ALL') 'application': application,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (startDate != null) 'start_date': startDate,
        if (endDate != null) 'end_date': endDate,
      };
      final q = Uri(queryParameters: params).query;
      final res = await _request('GET', '/sms/history?$q');
      if (res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        final items = data['items'] as List<dynamic>? ?? [];
        final remoteList = items
            .map((e) => SmsMessageRecord.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList();

        // Merge any unsynced offline local messages that match active filters
        if (PlatformBridge.isAndroid) {
          final localUnsynced = await PlatformBridge.getLocalMessages(
            status: status,
            direction: direction,
            simSlot: simSlot,
            search: search,
            limit: 50,
            offset: 0,
          );
          final seen = remoteList.map((m) => m.messageUuid).toSet();
          final merged = <SmsMessageRecord>[
            ...localUnsynced
                .map(SmsMessageRecord.fromMap)
                .where((m) => m.syncStatus == 'PENDING' && !seen.contains(m.messageUuid)),
            ...remoteList,
          ];
          return merged;
        }
        return remoteList;
      }
    } catch (_) {}

    final local = await PlatformBridge.getLocalMessages(
      status: status,
      direction: direction,
      simSlot: simSlot,
      search: search,
      limit: limit,
      offset: offset,
    );
    return local.map(SmsMessageRecord.fromMap).toList();
  }

  Future<Map<String, dynamic>> getMessageDetails(String messageUuid) async {
    try {
      final res = await _request('GET', '/sms/messages/$messageUuid');
      if (res.statusCode == 200) {
        return json.decode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    final local = await PlatformBridge.getLocalMessages(search: messageUuid, limit: 1);
    if (local.isNotEmpty) {
      return {'message': local.first, 'events': []};
    }
    throw Exception('Message details not found');
  }

  Future<SmsStatistics> getSmsStatistics({String timeframe = '24h'}) async {
    try {
      final res = await _request('GET', '/sms/statistics?timeframe=$timeframe&device_id=$_deviceId');
      if (res.statusCode == 200) {
        return SmsStatistics.fromMap(json.decode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {}

    final localStats = await PlatformBridge.getLocalStats();
    final localEvents = await PlatformBridge.getLocalEvents(limit: 20);
    return SmsStatistics.fromMap({
      ...localStats,
      'recent_events': localEvents,
    });
  }

  // =========================================================================
  // AUTOMATION RULES & TEMPLATES
  // =========================================================================
  Future<List<AutomationRule>> getAutomationRules() async {
    final res = await _request('GET', '/automation/rules');
    if (res.statusCode == 200) {
      final data = json.decode(res.body) as Map<String, dynamic>;
      final items = data['items'] as List<dynamic>? ?? [];
      return items.map((e) => AutomationRule.fromMap(Map<String, dynamic>.from(e as Map))).toList();
    }
    throw Exception('Failed to load automation rules');
  }

  Future<void> saveAutomationRule({
    String? id,
    required Map<String, dynamic> payload,
  }) async {
    final res = id == null
        ? await _request('POST', '/automation/rules', body: json.encode(payload))
        : await _request('PUT', '/automation/rules/$id', body: json.encode(payload));
    if (res.statusCode >= 400) {
      final err = json.decode(res.body);
      throw Exception(err['detail'] ?? 'Failed to save automation rule');
    }
  }

  Future<void> deleteAutomationRule(String id) async {
    final res = await _request('DELETE', '/automation/rules/$id');
    if (res.statusCode >= 400) throw Exception('Failed to delete rule');
  }

  Future<void> duplicateAutomationRule(String id) async {
    final res = await _request('POST', '/automation/rules/$id/duplicate');
    if (res.statusCode >= 400) throw Exception('Failed to duplicate rule');
  }

  Future<Map<String, dynamic>> testAutomationRule(
    String id, {
    String? recipientNumber,
    Map<String, dynamic>? variables,
  }) async {
    final res = await _request(
      'POST',
      '/automation/rules/$id/test',
      body: json.encode({
        'recipient_number': recipientNumber,
        'variables': variables ?? {},
      }),
    );
    final data = json.decode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) throw Exception(data['detail'] ?? 'Rule test failed');
    return data;
  }

  Future<List<Map<String, dynamic>>> getRuleExecutions(String id) async {
    final res = await _request('GET', '/automation/rules/$id/executions');
    if (res.statusCode == 200) {
      final data = json.decode(res.body) as Map<String, dynamic>;
      return (data['items'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    return [];
  }

  Future<List<MessageTemplate>> getTemplates() async {
    final res = await _request('GET', '/templates');
    if (res.statusCode == 200) {
      final data = json.decode(res.body) as Map<String, dynamic>;
      final items = data['items'] as List<dynamic>? ?? [];
      return items.map((e) => MessageTemplate.fromMap(Map<String, dynamic>.from(e as Map))).toList();
    }
    throw Exception('Failed to load templates');
  }

  Future<void> saveTemplate({String? id, required Map<String, dynamic> payload}) async {
    final res = id == null
        ? await _request('POST', '/templates', body: json.encode(payload))
        : await _request('PUT', '/templates/$id', body: json.encode(payload));
    if (res.statusCode >= 400) {
      final err = json.decode(res.body);
      throw Exception(err['detail'] ?? 'Failed to save template');
    }
  }

  Future<void> deleteTemplate(String id) async {
    final res = await _request('DELETE', '/templates/$id');
    if (res.statusCode >= 400) throw Exception('Failed to delete template');
  }
}
