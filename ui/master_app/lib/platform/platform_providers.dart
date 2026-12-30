import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/providers/auth_provider.dart';
import 'package:shamiit_core/providers/permission_provider.dart';
import 'package:shamiit_core/providers/user_appearance_provider.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shamiit_core/services/call_service.dart';
import 'package:shamiit_core/services/lookup_event_bus.dart';
import 'package:shamiit_core/utils/storage_quota_guard.dart';

/// Holds authenticated Platform Owner / Internal SaaS Staff state,
/// completely isolated from Institute Admin ERP RBAC.
class PlatformAuthState {
  final bool isLoading;
  final bool isAuthenticated;
  final bool mfaRequired;
  final String? mfaToken;
  final String? token;
  final String? sessionId;
  final Map<String, dynamic>? user;
  final Set<String> permissions;
  final Set<String> deniedPermissions;
  final Set<String> screens;
  final Set<String> tabs;
  final Set<String> features;
  final Set<String> routes;
  final Map<String, dynamic> crud;
  final bool isPlatformOwner;
  final String? error;

  const PlatformAuthState({
    this.isLoading = false,
    this.isAuthenticated = false,
    this.mfaRequired = false,
    this.mfaToken,
    this.token,
    this.sessionId,
    this.user,
    this.permissions = const {},
    this.deniedPermissions = const {},
    this.screens = const {},
    this.tabs = const {},
    this.features = const {},
    this.routes = const {},
    this.crud = const {},
    this.isPlatformOwner = false,
    this.error,
  });

  bool hasPermission(String key) {
    return PlatformRbacHelper.hasPermission(
      key,
      permissions: permissions,
      denied: deniedPermissions,
      isOwner: isPlatformOwner,
    );
  }

  bool hasAnyPermission(List<String> keys) {
    return PlatformRbacHelper.hasAny(
      keys,
      permissions: permissions,
      denied: deniedPermissions,
      isOwner: isPlatformOwner,
    );
  }

  bool canReadModule(String moduleKey) =>
      hasPermission('platform.$moduleKey.read') || hasPermission('platform.$moduleKey.crud.read');

  bool canCreateModule(String moduleKey) =>
      hasPermission('platform.$moduleKey.crud.create');

  bool canUpdateModule(String moduleKey) =>
      hasPermission('platform.$moduleKey.crud.update');

  bool canDeleteModule(String moduleKey) =>
      hasPermission('platform.$moduleKey.crud.delete');

  bool canViewTab(String tabPermissionKey) => hasPermission(tabPermissionKey);

  bool canUseFeature(String featureKey) => hasPermission(featureKey);

  bool canAccessPlatformRoute(
    String path, {
    Map<String, String> queryParams = const {},
  }) {
    return PlatformRbacHelper.canAccessRoute(
      path,
      queryParams: queryParams,
      permissions: permissions,
      denied: deniedPermissions,
      isOwner: isPlatformOwner,
    );
  }

  String? firstPermittedTabRoute(String path) {
    return PlatformRbacHelper.firstPermittedTabQueryRoute(
      path,
      permissions: permissions,
      denied: deniedPermissions,
      isOwner: isPlatformOwner,
    );
  }

  String get firstPermittedRoute => PlatformRbacHelper.firstPermittedRoute(
        permissions: permissions,
        denied: deniedPermissions,
        isOwner: isPlatformOwner,
      );

  String get fullName => (user?['full_name'] ?? 'Platform Admin').toString();
  String get email => (user?['email'] ?? '').toString();
  String get primaryRoleName {
    final roles = user?['roles'] as List<dynamic>? ?? [];
    if (roles.isNotEmpty) {
      return (roles.first['display_name'] ?? roles.first['code'] ?? 'Platform Staff').toString();
    }
    return isPlatformOwner ? 'Platform Owner' : 'Platform Staff';
  }
}

class PlatformAuthNotifier extends StateNotifier<PlatformAuthState> {
  final Ref? _ref;
  Future<void>? _restoreFuture;
  Future<bool>? _refreshInFlight;
  DateTime? _lastIdentityRefreshAt;
  bool _isLoggingOut = false;

  PlatformAuthNotifier([this._ref]) : super(const PlatformAuthState()) {
    PlatformRbacHelper.onPlatformRbacMutated = () async {
      await refreshIdentity(force: true);
    };
    restore();
  }

  Future<void> restore() {
    _restoreFuture ??= _doRestore();
    return _restoreFuture!;
  }

  /// Force-fetches latest `/platform/auth/me` (roles + overrides + effective_rbac)
  /// so runtime permission grants/revocations update immediately without requiring re-login.
  Future<bool> refreshIdentity({bool force = false}) {
    if (_isLoggingOut || !state.isAuthenticated || state.token == null) {
      return Future.value(false);
    }
    if (!force && _lastIdentityRefreshAt != null) {
      final elapsed = DateTime.now().difference(_lastIdentityRefreshAt!);
      if (elapsed.inMilliseconds < 2500) {
        return Future.value(false);
      }
    }
    if (_refreshInFlight != null) return _refreshInFlight!;
    _refreshInFlight = _doRefreshIdentity();
    return _refreshInFlight!.whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<bool> _doRefreshIdentity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('platform_auth_token') ??
          prefs.getString('shamiit_master_token') ??
          state.token;
      if (token == null || token.isEmpty) return false;
      ApiService().setToken(token);
      ApiService.isPlatformMode = true;
      _lastIdentityRefreshAt = DateTime.now();

      final res = await ApiService()
          .get('/platform/auth/me', useCache: false)
          .timeout(const Duration(seconds: 5));
      if (res['success'] == true && res['data'] is Map<String, dynamic>) {
        final fresh = Map<String, dynamic>.from(res['data'] as Map);
        await StorageQuotaGuard.safeSetString(
          prefs,
          'platform_user_json',
          StorageQuotaGuard.encodeUserCompact(fresh),
        );
        await _applyUser(token, prefs.getString('platform_session_id') ?? state.sessionId, fresh);
        return true;
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      final isAuthReject = (e is ApiException && e.statusCode == 401) ||
          msg.contains('unauthorized') ||
          msg.contains('disabled') ||
          msg.contains('deleted') ||
          msg.contains('expired') ||
          msg.contains('revoked') ||
          msg.contains('invalid token');
      if (isAuthReject) {
        await logout(notifyServer: false);
      }
    }
    return false;
  }

  Future<void> _doRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('platform_auth_token') ?? prefs.getString('shamiit_master_token');
      final userJson = prefs.getString('platform_user_json') ?? prefs.getString('shamiit_master_user');
      if (token == null || token.isEmpty || userJson == null) return;
      ApiService().setToken(token);
      ApiService.isPlatformMode = true;

      final user = jsonDecode(userJson) as Map<String, dynamic>;

      // Validate session authoritatively before marking authenticated so disabled/expired tokens never flash /platform/dashboard -> 401
      try {
        final res = await ApiService()
            .get('/platform/auth/me', useCache: false)
            .timeout(const Duration(seconds: 5));
        if (res['success'] == true && res['data'] is Map<String, dynamic>) {
          final fresh = Map<String, dynamic>.from(res['data'] as Map);
          await StorageQuotaGuard.safeSetString(
          prefs,
          'platform_user_json',
          StorageQuotaGuard.encodeUserCompact(fresh),
        );
          await _applyUser(token, prefs.getString('platform_session_id'), fresh);
          return;
        }
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final isAuthReject = (e is ApiException && e.statusCode == 401) ||
            msg.contains('unauthorized') ||
            msg.contains('disabled') ||
            msg.contains('deleted') ||
            msg.contains('expired') ||
            msg.contains('revoked') ||
            msg.contains('invalid token');
        if (isAuthReject) {
          await logout(notifyServer: false);
          return;
        }
      }
      await _applyUser(token, prefs.getString('platform_session_id'), user);
    } catch (_) {}
  }

  Future<void> ensureRestored() => restore();

  Future<void> _applyUser(String token, String? sessionId, Map<String, dynamic> user) async {
    ApiService.platformUser = user;
    try {
      final prefs = await SharedPreferences.getInstance();
      await StorageQuotaGuard.safeSetString(prefs, 'auth_token', token);
      await StorageQuotaGuard.safeSetString(
        prefs,
        'user_data',
        StorageQuotaGuard.encodeUserCompact(user),
      );
      await StorageQuotaGuard.safeSetString(
        prefs,
        'user_role',
        (user['role'] ?? 'super_admin').toString(),
      );
    } catch (_) {}
    final perms = (user['permissions'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toSet();
    final denied = (user['denied_permissions'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toSet();
    final eff = user['effective_rbac'];
    Set<String> extractSet(String k) {
      final raw = user[k] ?? (eff is Map ? eff[k] : null);
      if (raw is Iterable) return raw.map((e) => e.toString()).toSet();
      return const {};
    }
    final rawCrud = user['crud'] ?? (eff is Map ? eff['crud'] : null);
    final crudMap = rawCrud is Map ? Map<String, dynamic>.from(rawCrud) : const <String, dynamic>{};
    final isOwner = user['is_platform_owner'] == true ||
        user['is_company_owner'] == true ||
        (eff is Map && eff['is_system_root'] == true);
    state = PlatformAuthState(
      isAuthenticated: true,
      token: token,
      sessionId: sessionId,
      user: user,
      permissions: perms,
      deniedPermissions: denied,
      screens: extractSet('screens'),
      tabs: extractSet('tabs'),
      features: extractSet('features'),
      routes: extractSet('routes'),
      crud: crudMap,
      isPlatformOwner: isOwner,
    );
    _ref?.read(permissionProvider.notifier).applyPlatformIdentity(user);
    await _ref?.read(userAppearanceProvider.notifier).syncFromProfile(user);
    final callUid = (user['id'] ?? user['user_id'] ?? user['userId'] ?? '').toString().trim();
    if (callUid.isNotEmpty) {
      CallService.instance.initialize(callUid, AppConfig.baseUrl);
    }
    final authSt = _ref?.read(authProvider);
    if (authSt != null && (!authSt.isAuthenticated || authSt.token != token)) {
      _ref?.read(authProvider.notifier).initialize();
    }
  }

  void applyFreshUser(Map<String, dynamic> user) {
    if (state.token == null) return;
    _applyUser(state.token!, state.sessionId, user);
  }

  Future<void> updateCachedAppearance({
    String? theme,
    String? primaryColor,
    double? zoomScale,
    bool? hideHorizontalScrollbar,
  }) async {
    final currentUser = state.user;
    if (currentUser == null) return;
    final patch = <String, dynamic>{};
    if (theme != null && theme.trim().isNotEmpty) {
      patch['preferred_theme'] = normalizeVisualMode(theme);
    }
    if (primaryColor != null && primaryColor.trim().isNotEmpty) {
      patch['preferred_primary_color'] =
          normalizeHexColor(primaryColor) ?? primaryColor;
    }
    if (zoomScale != null) {
      patch['preferred_zoom_scale'] = normalizeZoomScale(zoomScale);
    }
    if (hideHorizontalScrollbar != null) {
      patch['preferred_hide_horizontal_scrollbar'] = hideHorizontalScrollbar;
    }
    if (patch.isEmpty) return;

    final updatedUser = Map<String, dynamic>.from(currentUser)..addAll(patch);
    ApiService.platformUser = updatedUser;
    state = PlatformAuthState(
      isAuthenticated: state.isAuthenticated,
      token: state.token,
      sessionId: state.sessionId,
      user: updatedUser,
      permissions: state.permissions,
      deniedPermissions: state.deniedPermissions,
      screens: state.screens,
      tabs: state.tabs,
      features: state.features,
      routes: state.routes,
      crud: state.crud,
      isPlatformOwner: state.isPlatformOwner,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      final compact = StorageQuotaGuard.encodeUserCompact(updatedUser);
      await StorageQuotaGuard.safeSetString(prefs, 'platform_user_json', compact);
      await StorageQuotaGuard.safeSetString(prefs, 'user_data', compact);
    } catch (_) {}
    final uid = currentUser['id'] ?? currentUser['user_id'] ?? currentUser['userId'];
    await _ref?.read(userAppearanceProvider.notifier).syncFromProfile({
      if (uid != null) 'id': uid,
      ...patch,
    });
  }

  Future<bool> login(String email, String password, {String? totpCode}) async {
    state = const PlatformAuthState(isLoading: true);
    try {
      final res = await ApiService().post('/platform/auth/login', {
        'email': email.trim(),
        'password': password,
        if (totpCode != null && totpCode.isNotEmpty) 'totp_code': totpCode,
      });

      if (res['mfa_required'] == true || (res['data'] is Map && res['data']['mfa_required'] == true)) {
        final mfaToken = (res['mfa_token'] ?? res['data']?['mfa_token'])?.toString();
        state = PlatformAuthState(mfaRequired: true, mfaToken: mfaToken);
        return false;
      }

      if (res['success'] == true && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        await _persistLogin(data);
        return true;
      }
      state = PlatformAuthState(error: (res['detail'] ?? 'Login failed').toString());
      return false;
    } catch (e) {
      state = PlatformAuthState(error: e.toString());
      return false;
    }
  }

  void cancelMfa() {
    state = PlatformAuthState();
  }

  Future<String?> sendLoginOtp(String email) async {
    try {
      final res = await ApiService().post('/platform/auth/send-login-otp', {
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
    state = const PlatformAuthState(isLoading: true);
    try {
      final res = await ApiService().post('/platform/auth/oauth/google/exchange', {
        if (isTicket) 'oauth_ticket': accessToken.trim() else 'access_token': accessToken.trim(),
      });
      if (res['mfa_required'] == true ||
          (res['data'] is Map && res['data']['mfa_required'] == true)) {
        final mfaToken =
            (res['mfa_token'] ?? res['data']?['mfa_token'])?.toString();
        state = PlatformAuthState(mfaRequired: true, mfaToken: mfaToken);
        return false;
      }
      if (res['success'] == true && res['data'] is Map) {
        await _persistLogin(Map<String, dynamic>.from(res['data'] as Map));
        return true;
      }
      state = PlatformAuthState(
        error: (res['detail'] ?? 'Google sign-in failed').toString(),
      );
      return false;
    } catch (e) {
      state = PlatformAuthState(error: e.toString().replaceFirst('Exception: ', ''));
      return false;
    }
  }

  Future<bool> loginWithOtp(String email, String otp) async {
    state = const PlatformAuthState(isLoading: true);
    try {
      final res = await ApiService().post('/platform/auth/verify-login-otp', {
        'identifier': email.trim(),
        'otp': otp.trim(),
      });

      if (res['mfa_required'] == true ||
          (res['data'] is Map && res['data']['mfa_required'] == true)) {
        final mfaToken =
            (res['mfa_token'] ?? res['data']?['mfa_token'])?.toString();
        state = PlatformAuthState(mfaRequired: true, mfaToken: mfaToken);
        return false;
      }

      if (res['success'] == true && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        await _persistLogin(data);
        return true;
      }
      state = PlatformAuthState(
        error: (res['detail'] ?? 'Invalid or expired OTP').toString(),
      );
      return false;
    } catch (e) {
      state = PlatformAuthState(error: e.toString());
      return false;
    }
  }

  Future<bool> verifyMfa(String totpCode) async {
    final mfaToken = state.mfaToken;
    if (mfaToken == null) return false;
    state = PlatformAuthState(isLoading: true, mfaRequired: true, mfaToken: mfaToken);
    try {
      final res = await ApiService().post('/platform/auth/verify-mfa', {
        'mfa_token': mfaToken,
        'totp_code': totpCode.trim(),
        'code': totpCode.trim(),
      });
      if (res['success'] == true && res['data'] is Map) {
        await _persistLogin(Map<String, dynamic>.from(res['data'] as Map));
        return true;
      }
      state = PlatformAuthState(
        mfaRequired: true,
        mfaToken: mfaToken,
        error: (res['detail'] ?? 'Invalid authenticator or backup code').toString(),
      );
      return false;
    } catch (e) {
      state = PlatformAuthState(mfaRequired: true, mfaToken: mfaToken, error: e.toString());
      return false;
    }
  }

  Future<void> _persistLogin(Map<String, dynamic> data) async {
    final token = data['token'].toString();
    final sessionId = data['session_id']?.toString();
    final user = Map<String, dynamic>.from(data['user'] as Map);
    final prefs = await SharedPreferences.getInstance();
    // Flush old browser stored data whenever a new user logs in
    await StorageQuotaGuard.flushOldStorageOnLogin(prefs);
    ApiService().clearCache();
    final compactUser = StorageQuotaGuard.encodeUserCompact(user);
    await StorageQuotaGuard.safeSetString(prefs, 'platform_auth_token', token);
    if (sessionId != null) {
      await StorageQuotaGuard.safeSetString(prefs, 'platform_session_id', sessionId);
    }
    await StorageQuotaGuard.safeSetString(prefs, 'platform_user_json', compactUser);
    // Mirror into shared shamiit_core keys so shared widgets/dialogs stay authenticated
    await StorageQuotaGuard.safeSetString(prefs, 'auth_token', token);
    await StorageQuotaGuard.safeSetString(prefs, 'user_data', compactUser);
    await StorageQuotaGuard.safeSetString(
      prefs,
      'user_role',
      (user['role'] ?? 'super_admin').toString(),
    );
    await _applyUser(token, sessionId, user);
  }

  Future<void> refreshProfile() => refreshIdentity(force: false);

  Future<void> syncFromMasterLogin(String token, Map<String, dynamic> user) async {
    if (token.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await StorageQuotaGuard.flushOldStorageOnLogin(prefs);
    await StorageQuotaGuard.safeSetString(prefs, 'platform_auth_token', token);
    await StorageQuotaGuard.safeSetString(
      prefs,
      'platform_user_json',
      StorageQuotaGuard.encodeUserCompact(user),
    );
    final sid = user['session_id']?.toString();
    if (sid != null) {
      await StorageQuotaGuard.safeSetString(prefs, 'platform_session_id', sid);
    }
    ApiService().setToken(token);
    ApiService.isPlatformMode = true;
    await _applyUser(token, sid, user);
  }

  Future<void> logout({bool notifyServer = true}) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hadToken = state.isAuthenticated ||
          (state.token?.isNotEmpty ?? false) ||
          ((prefs.getString('platform_auth_token') ?? '').isNotEmpty);
      if (notifyServer && hadToken) {
        try {
          await ApiService().post('/platform/auth/logout', {});
        } catch (_) {}
      }
      await prefs.remove('platform_auth_token');
      await prefs.remove('platform_session_id');
      await prefs.remove('platform_user_json');
      await prefs.remove('active_support_session_id');
      await prefs.remove('active_support_session_json');
      await prefs.remove('selected_institute_id');
      await prefs.remove('shamiit_master_token');
      await prefs.remove('shamiit_master_user');
      await prefs.remove('auth_token');
      await prefs.remove('user_data');
      ApiService().setToken('');
      ApiService.platformUser = null;
      CallService.instance.dispose();
      ApiService().clearCache();
      _ref?.read(permissionProvider.notifier).clear();
      await _ref?.read(userAppearanceProvider.notifier).resetSessionPreferences();
      state = const PlatformAuthState();
    } finally {
      _isLoggingOut = false;
    }
  }
}

final platformAuthProvider =
    StateNotifierProvider<PlatformAuthNotifier, PlatformAuthState>((ref) {
  return PlatformAuthNotifier(ref);
});

/// Database-driven lookup options for all Platform Owner dropdowns & filters.
class PlatformLookupItem {
  final String id;
  final String code;
  final String label;
  final String? description;
  final int sortOrder;

  const PlatformLookupItem({
    required this.id,
    required this.code,
    required this.label,
    this.description,
    this.sortOrder = 0,
  });

  factory PlatformLookupItem.fromJson(Map<String, dynamic> j) => PlatformLookupItem(
        id: (j['id'] ?? '').toString(),
        code: (j['code'] ?? j['value_code'] ?? '').toString(),
        label: (j['label'] ?? j['value_name'] ?? '').toString(),
        description: j['description']?.toString(),
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
      );
}

class PlatformLookupsState {
  final bool isLoading;
  final Map<String, List<PlatformLookupItem>> byKey;

  const PlatformLookupsState({this.isLoading = false, this.byKey = const {}});

  List<PlatformLookupItem> optionsFor(String keyCode) {
    return byKey[keyCode.toUpperCase()] ?? const [];
  }

  List<Map<String, String>> valuesFor(String keyCode) {
    return optionsFor(keyCode)
        .map((e) => {'code': e.code, 'label': e.label, 'id': e.id})
        .toList();
  }

  List<String> labelsFor(
    String keyCode, {
    bool includeAll = false,
    String allLabel = 'All',
    List<String> fallback = const [],
  }) {
    final raw = optionsFor(keyCode).map((e) => e.label.trim()).where((s) => s.isNotEmpty).toList();
    final src = raw.isNotEmpty ? raw : fallback;
    final out = <String>[];
    final seen = <String>{};
    if (includeAll) {
      out.add(allLabel);
      seen.add(allLabel.toUpperCase());
    }
    for (final s in src) {
      final u = s.trim().toUpperCase();
      if (u.isEmpty || seen.contains(u)) continue;
      seen.add(u);
      out.add(s.trim());
    }
    return out;
  }

  List<String> codesFor(
    String keyCode, {
    bool includeAll = false,
    String allValue = 'All',
    List<String> fallback = const [],
  }) {
    final raw = optionsFor(keyCode).map((e) => e.code.trim()).where((s) => s.isNotEmpty).toList();
    final src = raw.isNotEmpty ? raw : fallback;
    final out = <String>[];
    final seen = <String>{};
    if (includeAll) {
      out.add(allValue);
      seen.add(allValue.toUpperCase());
    }
    for (final s in src) {
      final u = s.trim().toUpperCase();
      if (u.isEmpty || seen.contains(u)) continue;
      seen.add(u);
      out.add(s.trim());
    }
    return out;
  }
}

class PlatformLookupsNotifier extends StateNotifier<PlatformLookupsState> {
  void _onBusChange() => load(force: true);

  PlatformLookupsNotifier() : super(const PlatformLookupsState()) {
    LookupEventBus.instance.addListener(_onBusChange);
  }

  @override
  void dispose() {
    LookupEventBus.instance.removeListener(_onBusChange);
    super.dispose();
  }

  Future<void> load({bool force = false}) async {
    if (!force && state.byKey.isNotEmpty) return;
    state = PlatformLookupsState(isLoading: true, byKey: state.byKey);
    try {
      final res = await ApiService().get('/platform/lookups', useCache: !force);
      if (res['success'] == true && res['data'] is Map) {
        final keys = (res['data']['keys'] as List<dynamic>? ?? []);
        final map = <String, List<PlatformLookupItem>>{};
        for (final k in keys) {
          if (k is Map<String, dynamic>) {
            final kc = (k['key_code'] ?? '').toString().toUpperCase();
            final seenCodes = <String>{};
            final seenLabels = <String>{};
            final vals = <PlatformLookupItem>[];
            for (final raw in (k['values'] as List<dynamic>? ?? []).whereType<Map>()) {
              final item = PlatformLookupItem.fromJson(Map<String, dynamic>.from(raw));
              final cu = item.code.trim().toUpperCase();
              final lu = item.label.trim().toUpperCase();
              if ((cu.isEmpty && lu.isEmpty) || seenCodes.contains(cu) || seenLabels.contains(lu)) continue;
              seenCodes.add(cu);
              seenLabels.add(lu);
              vals.add(item);
            }
            map[kc] = vals;
          }
        }
        state = PlatformLookupsState(isLoading: false, byKey: map);
        return;
      }
    } catch (_) {}
    state = PlatformLookupsState(isLoading: false, byKey: state.byKey);
  }
}

final platformLookupsProvider =
    StateNotifierProvider<PlatformLookupsNotifier, PlatformLookupsState>((ref) {
  return PlatformLookupsNotifier();
});
