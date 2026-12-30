import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../config/master_config.dart';
import '../services/call_service.dart';
import '../services/master_api_service.dart';
import '../utils/storage_quota_guard.dart';
import 'permission_provider.dart';
import 'user_appearance_provider.dart';

class MasterAuthState {
  final bool isLoading;
  final bool isAuthenticated;
  final bool mfaRequired;
  final String? mfaToken;
  final String? token;
  final Map<String, dynamic>? user;
  final Set<String> permissions;
  final Set<String> deniedPermissions;
  final bool isCompanyOwner;
  final String? error;

  const MasterAuthState({
    this.isLoading = false,
    this.isAuthenticated = false,
    this.mfaRequired = false,
    this.mfaToken,
    this.token,
    this.user,
    this.permissions = const {},
    this.deniedPermissions = const {},
    this.isCompanyOwner = false,
    this.error,
  });

  bool hasPermission(String key) {
    return PlatformRbacHelper.hasPermission(
      key,
      permissions: permissions,
      denied: deniedPermissions,
      isOwner: isCompanyOwner,
    );
  }

  String get fullName => (user?['full_name'] ?? 'SHAMIIT Owner').toString();
  String get email => (user?['email'] ?? '').toString();
  String get designation =>
      (user?['designation'] ?? (isCompanyOwner ? 'Company Owner' : 'Company Staff'))
          .toString();
}

class MasterAuthNotifier extends StateNotifier<MasterAuthState> {
  final Ref? _ref;
  MasterAuthNotifier([this._ref]) : super(const MasterAuthState());
  bool _isLoggingOut = false;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(MasterConfig.tokenKey);
    if (token == null || token.isEmpty) return;
    try {
      final res = await MasterApiService().get('/api/auth/me');
      final u = Map<String, dynamic>.from(res['data'] as Map);
      final perms = (u['permissions'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toSet();
      final denied = (u['denied_permissions'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toSet();
      state = MasterAuthState(
        isAuthenticated: true,
        token: token,
        user: u,
        permissions: perms,
        deniedPermissions: denied,
        isCompanyOwner: u['is_company_owner'] == true || u['is_platform_owner'] == true,
      );
      _ref?.read(permissionProvider.notifier).applyPlatformIdentity(u);
      await _ref?.read(userAppearanceProvider.notifier).syncFromProfile(u);
      final callUid = (u['id'] ?? u['user_id'] ?? u['userId'] ?? '').toString().trim();
      if (callUid.isNotEmpty) {
        CallService.instance.initialize(callUid, AppConfig.baseUrl);
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final isUnauthorized = msg.contains('401') ||
          msg.contains('unauthorized') ||
          msg.contains('not authenticated') ||
          msg.contains('session expired') ||
          msg.contains('revoked') ||
          msg.contains('invalid token');
      if (isUnauthorized) {
        await prefs.remove(MasterConfig.tokenKey);
        await prefs.remove(MasterConfig.userKey);
        state = const MasterAuthState();
      } else {
        // Keep session token on transient offline/timeout/5xx errors so users aren't falsely logged out
        state = MasterAuthState(
          token: token,
          error: 'Could not reach server. Please retry.',
        );
      }
    }
  }

  Future<bool> login(String email, String password) async {
    state = const MasterAuthState(isLoading: true);
    try {
      final res = await MasterApiService().post('/api/auth/login', {
        'email': email.trim(),
        'password': password,
      });
      final data = Map<String, dynamic>.from(res['data'] as Map);
      if (data['mfa_required'] == true) {
        state = MasterAuthState(
          mfaRequired: true,
          mfaToken: data['mfa_token']?.toString(),
        );
        return false;
      }
      await _persistLogin(data);
      return true;
    } catch (e) {
      state = MasterAuthState(error: e.toString());
      return false;
    }
  }

  Future<bool> verifyMfa(String code) async {
    final mfaToken = state.mfaToken;
    if (mfaToken == null) return false;
    state = MasterAuthState(isLoading: true, mfaRequired: true, mfaToken: mfaToken);
    try {
      final res = await MasterApiService().post('/api/auth/mfa-verify', {
        'mfa_token': mfaToken,
        'code': code.trim(),
      });
      final data = Map<String, dynamic>.from(res['data'] as Map);
      await _persistLogin(data);
      return true;
    } catch (e) {
      state = MasterAuthState(
        mfaRequired: true,
        mfaToken: mfaToken,
        error: e.toString(),
      );
      return false;
    }
  }

  void cancelMfa() => state = const MasterAuthState();

  Future<String?> sendLoginOtp(String email) async {
    try {
      final res = await MasterApiService().post('/api/auth/send-login-otp', {
        'identifier': email.trim(),
      });
      if (res['success'] == true) {
        return null;
      }
      return (res['detail'] ?? 'Failed to send login OTP').toString();
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<bool> loginWithGoogleToken(
    String accessToken, {
    bool isTicket = false,
  }) async {
    state = const MasterAuthState(isLoading: true);
    try {
      final res = await MasterApiService().post('/api/auth/oauth/google/exchange', {
        if (isTicket) 'oauth_ticket': accessToken.trim() else 'access_token': accessToken.trim(),
      });
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (res['mfa_required'] == true || data['mfa_required'] == true) {
        state = MasterAuthState(
          mfaRequired: true,
          mfaToken: (res['mfa_token'] ?? data['mfa_token'])?.toString(),
        );
        return false;
      }
      await _persistLogin(data);
      return true;
    } catch (e) {
      state = MasterAuthState(error: e.toString().replaceFirst('Exception: ', ''));
      return false;
    }
  }

  Future<bool> loginWithOtp(String email, String otp) async {
    state = const MasterAuthState(isLoading: true);
    try {
      final res = await MasterApiService().post('/api/auth/verify-login-otp', {
        'identifier': email.trim(),
        'otp': otp.trim(),
      });
      final data = Map<String, dynamic>.from(res['data'] as Map);
      if (data['mfa_required'] == true) {
        state = MasterAuthState(
          mfaRequired: true,
          mfaToken: data['mfa_token']?.toString(),
        );
        return false;
      }
      await _persistLogin(data);
      return true;
    } catch (e) {
      state = MasterAuthState(error: e.toString());
      return false;
    }
  }

  Future<void> _persistLogin(Map<String, dynamic> data) async {
    final token = data['token']?.toString() ?? '';
    final user = Map<String, dynamic>.from(data['user'] as Map? ?? {});
    final perms = (data['permissions'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toSet();
    final denied = ((data['denied_permissions'] ?? user['denied_permissions']) as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toSet();
    final prefs = await SharedPreferences.getInstance();
    await StorageQuotaGuard.flushOldStorageOnLogin(prefs);
    await StorageQuotaGuard.safeSetString(prefs, MasterConfig.tokenKey, token);
    await StorageQuotaGuard.safeSetString(
      prefs,
      MasterConfig.userKey,
      StorageQuotaGuard.encodeUserCompact(user),
    );
    state = MasterAuthState(
      isAuthenticated: true,
      token: token,
      user: user,
      permissions: perms,
      deniedPermissions: denied,
      isCompanyOwner: data['is_company_owner'] == true || data['is_platform_owner'] == true,
    );
    _ref?.read(permissionProvider.notifier).applyPlatformIdentity(user);
    await _ref?.read(userAppearanceProvider.notifier).syncFromProfile(user);
    final callUid = (user['id'] ?? user['user_id'] ?? user['userId'] ?? '').toString().trim();
    if (callUid.isNotEmpty) {
      CallService.instance.initialize(callUid, AppConfig.baseUrl);
    }
  }

  void updateUserLocal(Map<String, dynamic> patch) {
    if (state.user == null) return;
    final next = {...state.user!, ...patch};
    state = MasterAuthState(
      isAuthenticated: state.isAuthenticated,
      token: state.token,
      user: next,
      permissions: state.permissions,
      isCompanyOwner: state.isCompanyOwner,
    );
    _ref?.read(userAppearanceProvider.notifier).syncFromProfile(patch);
  }

  Future<void> logout({bool notifyServer = true}) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existingToken = prefs.getString(MasterConfig.tokenKey);
      final shouldNotifyServer =
          notifyServer && state.isAuthenticated && existingToken != null && existingToken.isNotEmpty;
      if (shouldNotifyServer) {
        try {
          await MasterApiService().post('/api/auth/logout', {});
        } catch (_) {}
      }
      await StorageQuotaGuard.flushOldStorageOnLogin(prefs);
      _ref?.read(permissionProvider.notifier).clear();
      await _ref?.read(userAppearanceProvider.notifier).resetSessionPreferences();
      CallService.instance.dispose();
      state = const MasterAuthState();
    } finally {
      _isLoggingOut = false;
    }
  }
}

final masterAuthProvider =
    StateNotifierProvider<MasterAuthNotifier, MasterAuthState>(
  (ref) => MasterAuthNotifier(ref),
);

class MasterAppearanceState {
  final ThemeMode themeMode;
  final Color primaryColor;
  const MasterAppearanceState({
    this.themeMode = ThemeMode.light,
    this.primaryColor = const Color(0xFF10B981),
  });
}

class MasterAppearanceNotifier extends StateNotifier<MasterAppearanceState> {
  MasterAppearanceNotifier() : super(const MasterAppearanceState());

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final t = prefs.getString(MasterConfig.themeModeKey) ?? 'Light';
    final hex = prefs.getString(MasterConfig.accentHexKey) ?? '#10B981';
    state = MasterAppearanceState(
      themeMode: t.toLowerCase() == 'dark' ? ThemeMode.dark : ThemeMode.light,
      primaryColor: _parseHex(hex),
    );
  }

  Future<void> setAppearance({String? theme, String? colorHex}) async {
    final prefs = await SharedPreferences.getInstance();
    var mode = state.themeMode;
    var color = state.primaryColor;
    if (theme != null) {
      await prefs.setString(MasterConfig.themeModeKey, theme);
      mode = theme.toLowerCase() == 'dark' ? ThemeMode.dark : ThemeMode.light;
    }
    if (colorHex != null) {
      await prefs.setString(MasterConfig.accentHexKey, colorHex);
      color = _parseHex(colorHex);
    }
    state = MasterAppearanceState(themeMode: mode, primaryColor: color);
  }

  static Color _parseHex(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return const Color(0xFF10B981);
  }
}

final masterAppearanceProvider =
    StateNotifierProvider<MasterAppearanceNotifier, MasterAppearanceState>(
  (_) => MasterAppearanceNotifier(),
);
