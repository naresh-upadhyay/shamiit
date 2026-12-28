import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting, debugPrint;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../config/app_config_host.dart';

/// Resolves and holds the active custom-domain tenant binding for the current host.
/// When running on a registered institute custom domain (e.g. `portal.institute.edu`),
/// `isTenantDomain` is true and all auth/session checks strictly bind logins to
/// [instituteId], blocking cross-tenant sessions and platform admin access.
class TenantDomainService {
  TenantDomainService._();
  static final TenantDomainService instance = TenantDomainService._();

  bool _initialized = false;
  bool _testHostForced = false;
  bool isTenantDomain = false;
  bool isPlatformHost = false;
  String activeHost = '';
  String? instituteId;
  String? instituteName;
  String? logoUrl;
  String? portalType;
  Map<String, dynamic> branding = const {};
  Map<String, dynamic>? systemConfig;

  bool get isInitialized => _initialized;

  /// Headers attached to HTTP calls so backend tenant lock can inspect the
  /// frontend domain consistently even across dev/proxy topologies.
  Map<String, String> get tenantHeaders {
    if (activeHost.isEmpty) return const {};
    if (!_testHostForced && AppConfig.isWebLocalHost(activeHost)) {
      return const {};
    }
    return {'X-Tenant-Host': activeHost};
  }

  /// Checks whether an authenticated user's [userInstituteId] is allowed on the
  /// current host. Always true on platform/localhost hosts; requires exact match
  /// on custom institute domains.
  bool matchesInstituteId(String? userInstituteId) {
    if (!isTenantDomain || instituteId == null || instituteId!.isEmpty) {
      return true;
    }
    final normalizedUserInstitute = (userInstituteId ?? '').trim().toLowerCase();
    return normalizedUserInstitute.isNotEmpty &&
        normalizedUserInstitute == instituteId!.trim().toLowerCase();
  }

  static const _kKnownPlatformHosts = {
    'shamiit.com',
    'www.shamiit.com',
    'master.shamiit.com',
  };

  /// Resolves tenant metadata from `/api/public/tenant-by-host`.
  /// Never throws — falls back gracefully so offline/dev launches still boot.
  /// Known root platform domains resolve immediately in 0ms; custom domains use
  /// cached tenant metadata with background refresh so pages boot instantaneously.
  Future<void> initialize({
    String? hostOverride,
    bool forceRefresh = false,
  }) async {
    if (_initialized && !forceRefresh && hostOverride == null) return;

    final rawHost = hostOverride ?? (kIsWeb ? getWebHostname() : '');
    activeHost = rawHost.trim().toLowerCase();
    _testHostForced = hostOverride != null && hostOverride.trim().isNotEmpty;

    if (activeHost.isEmpty) {
      isTenantDomain = false;
      isPlatformHost = false;
      instituteId = null;
      instituteName = null;
      logoUrl = null;
      portalType = null;
      branding = const {};
      systemConfig = null;
      _initialized = true;
      return;
    }

    if (!_testHostForced &&
        !forceRefresh &&
        (_kKnownPlatformHosts.contains(activeHost) ||
            AppConfig.isWebLocalHost(activeHost))) {
      isTenantDomain = false;
      isPlatformHost = true;
      instituteId = null;
      instituteName = null;
      logoUrl = null;
      portalType = null;
      branding = const {};
      systemConfig = null;
      _initialized = true;
      return;
    }

    final cacheKey = 'tenant_domain_cache_v1:$activeHost';
    if (!forceRefresh && !_testHostForced) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is Map<String, dynamic>) {
            applyResolution(decoded);
            _initialized = true;
            unawaited(_fetchAndCacheTenant(cacheKey));
            return;
          }
        }
      } catch (_) {}
    }

    await _fetchAndCacheTenant(cacheKey);
  }

  Future<void> _fetchAndCacheTenant(String cacheKey) async {
    try {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/public/tenant-by-host')
          .replace(queryParameters: {'host': activeHost});
      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 2));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['success'] == true && decoded['data'] is Map) {
          final data = Map<String, dynamic>.from(decoded['data'] as Map);
          applyResolution(data);
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(cacheKey, jsonEncode(data));
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[TenantDomainService] Domain lookup failed (fail-closed): $e');
      if (!_initialized) {
        // Fail closed on network/timeout errors for custom hosts until resolved successfully
        isTenantDomain = true;
        isPlatformHost = false;
        instituteId = null;
      }
    } finally {
      _initialized = true;
    }
  }

  void applyResolution(Map<String, dynamic> data) {
    final rawInstituteId = data['institute_id']?.toString().trim() ?? '';
    isTenantDomain = data['is_tenant_domain'] == true && rawInstituteId.isNotEmpty;
    isPlatformHost = data['is_platform_host'] == true;
    instituteId = rawInstituteId.isNotEmpty ? rawInstituteId : null;
    final rawName = data['institute_name']?.toString().trim() ?? '';
    instituteName = rawName.isNotEmpty ? rawName : null;
    final rawLogo = data['logo_url']?.toString().trim() ?? '';
    logoUrl = rawLogo.isNotEmpty ? rawLogo : null;
    final rawPortal = data['portal_type']?.toString().trim() ?? '';
    portalType = rawPortal.isNotEmpty ? rawPortal : null;
    branding = data['branding'] is Map
        ? Map<String, dynamic>.from(data['branding'] as Map)
        : const {};
    systemConfig = data['system_config'] is Map
        ? Map<String, dynamic>.from(data['system_config'] as Map)
        : null;
    if (data['host'] != null && data['host'].toString().trim().isNotEmpty) {
      activeHost = data['host'].toString().trim().toLowerCase();
    }
  }

  @visibleForTesting
  void configureForTest({
    required String host,
    bool isTenantDomain = false,
    bool isPlatformHost = false,
    String? instituteId,
    String? instituteName,
    String? logoUrl,
    String? portalType,
    Map<String, dynamic> branding = const {},
  }) {
    _initialized = true;
    _testHostForced = true;
    activeHost = host.trim().toLowerCase();
    this.isTenantDomain = isTenantDomain;
    this.isPlatformHost = isPlatformHost;
    this.instituteId = instituteId;
    this.instituteName = instituteName;
    this.logoUrl = logoUrl;
    this.portalType = portalType;
    this.branding = branding;
  }

  @visibleForTesting
  void resetForTest() {
    _initialized = false;
    _testHostForced = false;
    isTenantDomain = false;
    isPlatformHost = false;
    activeHost = '';
    instituteId = null;
    instituteName = null;
    logoUrl = null;
    portalType = null;
    branding = const {};
    systemConfig = null;
  }
}
