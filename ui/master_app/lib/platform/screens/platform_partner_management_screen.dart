import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';
import '../../screens/public/partner_onboarding/partner_onboarding_state.dart';

/// Integrated Master Admin Partner Management Hub (`/platform/partners/hub`).
class PlatformPartnerManagementScreen extends ConsumerStatefulWidget {
  final int initialTab;
  final String? initialAppId;
  final String? initialKycId;
  final String? initialLoanId;

  const PlatformPartnerManagementScreen({
    super.key,
    this.initialTab = 0,
    this.initialAppId,
    this.initialKycId,
    this.initialLoanId,
  });

  @override
  ConsumerState<PlatformPartnerManagementScreen> createState() =>
      _PlatformPartnerManagementScreenState();
}

class _PlatformPartnerManagementScreenState
    extends ConsumerState<PlatformPartnerManagementScreen>
    with SingleTickerProviderStateMixin {
  static const _hubRoute = '/platform/partners/hub';
  static final _uuidKeyRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static const _protectedConfigKeys = <String>{
    'activation_prerequisites',
    'financial_criteria',
    'financial_ranges',
    'loan_terms',
    'gateway_settings',
    'onboarding_steps',
  };

  late final TabController _tabCtrl;
  bool _loading = true;
  bool _hasLoadedOnce = false;
  bool _exportingCsv = false;
  bool _retryingOutbox = false;

  // Per-section error tracking so one endpoint failure never blocks the other 9 tabs
  final Map<String, String?> _sectionErrors = {};

  // Data stores
  Map<String, dynamic> _dash = {};
  List<Map<String, dynamic>> _apps = [];
  int _appsTotal = 0;
  int _appsPage = 1;
  static const int _appsPageSize = 50;

  List<Map<String, dynamic>> _kycRows = [];
  List<Map<String, dynamic>> _loans = [];
  List<Map<String, dynamic>> _zones = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _outbox = [];
  Map<String, Map<String, dynamic>> _settingsMap = {};
  List<Map<String, dynamic>> _settingsRows = [];
  List<Map<String, dynamic>> _auditLogs = [];

  // Application filters
  final _appSearch = TextEditingController();
  String _appRegFilter = 'all';
  String _appFundFilter = 'all';
  String _appStatusFilter = 'all';

  // KYC filters
  final _kycSearch = TextEditingController();
  String _kycStatusFilter = 'all';

  // Loan filters
  final _loanSearch = TextEditingController();
  String _loanStatusFilter = 'all';

  // Activation filter
  String _activationFilter = 'pending'; // pending | active | all

  // Settings controllers
  final _vpaCtrl = TextEditingController(text: 'edushamiit.partner@upi');
  final _gstCtrl = TextEditingController(text: '18');
  final _slaCtrl = TextEditingController(text: '3');
  final _supportPhoneCtrl = TextEditingController(text: '+91 95484 50539');
  final _supportEmailCtrl = TextEditingController(text: 'info@shamiit.com');
  bool _savingSettings = false;

  static const _tabs = [
    (Icons.dashboard_rounded, 'Dashboard'),
    (Icons.assignment_ind_rounded, 'Applications'),
    (Icons.verified_user_rounded, 'KYC Verification'),
    (Icons.request_quote_rounded, 'Loan Reviews'),
    (Icons.map_rounded, 'Zone Management'),
    (Icons.bolt_rounded, 'Activation'),
    (Icons.tune_rounded, 'Settings'),
    (Icons.history_rounded, 'Audit & Reports'),
  ];

  static const _partnerTabKeys = [
    'platform.partners_hub.tab.dashboard.view',
    'platform.partners_hub.tab.applications.view',
    'platform.partners_hub.tab.kyc.view',
    'platform.partners_hub.tab.loans.view',
    'platform.partners_hub.tab.zones.view',
    'platform.partners_hub.tab.activation.view',
    'platform.partners_hub.tab.settings.view',
    'platform.partners_hub.tab.audit_reports.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewPartnerTab(int idx) {
    if (idx < 0 || idx >= _partnerTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_partnerTabKeys[idx]);
  }

  List<int> _visiblePartnerTabs() => [
        for (int i = 0; i < _partnerTabKeys.length; i++)
          if (_canViewPartnerTab(i)) i,
      ];

  int _resolvePartnerTab(int preferred) {
    final clamped = preferred.clamp(0, _tabs.length - 1);
    if (_canViewPartnerTab(clamped)) return clamped;
    final visible = _visiblePartnerTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreatePartner =>
      ref.read(platformAuthProvider).canCreateModule('partners_hub');
  bool get _canUpdatePartner =>
      ref.read(platformAuthProvider).canUpdateModule('partners_hub');
  bool get _canDeletePartner =>
      ref.read(platformAuthProvider).canDeleteModule('partners_hub');

  @override
  void initState() {
    super.initState();
    final idx = _resolvePartnerTab(widget.initialTab);
    _tabCtrl = TabController(length: _tabs.length, vsync: this, initialIndex: idx);
    _tabCtrl.addListener(_onTabChanged);
    if (idx != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl(_hubRoute, idx);
        final router = GoRouter.maybeOf(context);
        final target = '$_hubRoute?tab=$idx';
        if (router != null &&
            GoRouterState.of(context).uri.toString() != target) {
          router.go(target);
        }
      });
    }
    _tabSyncSub = listenTabSyncForPath(_hubRoute, (tab) {
      if (!mounted) return;
      final target = _resolvePartnerTab(tab);
      if (_tabCtrl.index != target) {
        _tabCtrl.animateTo(target);
        setState(() {});
      }
    });
    _loadAll();
  }

  void _onTabChanged() {
    if (!mounted || _tabCtrl.indexIsChanging) return;
    final idx = _tabCtrl.index;
    syncAdminTabUrl(_hubRoute, idx);
    final router = GoRouter.maybeOf(context);
    final target = '$_hubRoute?tab=$idx';
    if (router != null && GoRouterState.of(context).uri.toString() != target) {
      router.go(target);
    }
    setState(() {});
  }

  String _resolveKycSearchHint(Map<String, dynamic> k) =>
      '${k['application_code'] ?? k['applicant_name'] ?? k['pan_masked'] ?? ''}';

  String _resolveAppSearchHint(Map<String, dynamic> a) =>
      '${a['application_code'] ?? a['organization_name'] ?? a['applicant_name'] ?? ''}';

  String _resolveLoanSearchHint(Map<String, dynamic> l) =>
      '${l['loan_code'] ?? l['application_code'] ?? l['applicant_name'] ?? ''}';

  void _applyInitialFocusFilters({
    String? appId,
    String? kycId,
    String? loanId,
  }) {
    final targetApp = (appId ?? widget.initialAppId ?? '').trim();
    if (targetApp.isNotEmpty) {
      final m = _apps.where((a) => '${a['id'] ?? ''}' == targetApp).firstOrNull;
      if (m != null) {
        final hint = _resolveAppSearchHint(m).trim();
        if (hint.isNotEmpty) _appSearch.text = hint;
      }
    }
    final targetKyc = (kycId ?? widget.initialKycId ?? '').trim();
    if (targetKyc.isNotEmpty) {
      final m =
          _kycRows.where((k) => '${k['id'] ?? ''}' == targetKyc).firstOrNull;
      if (m != null) {
        final hint = _resolveKycSearchHint(m).trim();
        if (hint.isNotEmpty) _kycSearch.text = hint;
      }
    }
    final targetLoan = (loanId ?? widget.initialLoanId ?? '').trim();
    if (targetLoan.isNotEmpty) {
      final m =
          _loans.where((l) => '${l['id'] ?? ''}' == targetLoan).firstOrNull;
      if (m != null) {
        final hint = _resolveLoanSearchHint(m).trim();
        if (hint.isNotEmpty) _loanSearch.text = hint;
      }
    }
  }

  @override
  void didUpdateWidget(covariant PlatformPartnerManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      final idx = _resolvePartnerTab(widget.initialTab);
      if (_tabCtrl.index != idx) {
        _tabCtrl.animateTo(idx);
      }
    }
    if (widget.initialAppId != oldWidget.initialAppId ||
        widget.initialKycId != oldWidget.initialKycId ||
        widget.initialLoanId != oldWidget.initialLoanId) {
      _applyInitialFocusFilters(
        appId: widget.initialAppId,
        kycId: widget.initialKycId,
        loanId: widget.initialLoanId,
      );
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabCtrl.removeListener(_onTabChanged);
    _tabCtrl.dispose();
    _appSearch.dispose();
    _kycSearch.dispose();
    _loanSearch.dispose();
    _vpaCtrl.dispose();
    _gstCtrl.dispose();
    _slaCtrl.dispose();
    _supportPhoneCtrl.dispose();
    _supportEmailCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _castList(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Map<String, dynamic> _castMap(dynamic raw) {
    if (raw is! Map) return {};
    return Map<String, dynamic>.from(raw);
  }

  void _applyApplicationsData(dynamic raw) {
    if (raw is Map) {
      final m = _castMap(raw);
      _apps = _castList(m['items'] ?? m['rows']);
      _appsTotal = (m['total'] as num?)?.toInt() ?? _apps.length;
    } else if (raw is List) {
      _apps = _castList(raw);
      _appsTotal = _apps.length;
    }
  }

  void _applySettingsData(dynamic raw) {
    final map = <String, Map<String, dynamic>>{};
    final rows = <Map<String, dynamic>>[];

    bool isEmptyUuidJunk(String key, Map<String, dynamic> val) {
      return _uuidKeyRegex.hasMatch(key) && val.isEmpty;
    }

    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final row = Map<String, dynamic>.from(item);
        final key = '${row['config_key'] ?? ''}'.trim();
        final rawVal = row['config_value'];
        final val = rawVal is Map
            ? Map<String, dynamic>.from(rawVal)
            : <String, dynamic>{if (rawVal != null) 'value': rawVal};
        if (key.isEmpty || isEmptyUuidJunk(key, val)) continue;
        rows.add(row);
        map[key] = val;
      }
    } else if (raw is Map) {
      for (final entry in raw.entries) {
        final key = '${entry.key}'.trim();
        final val = entry.value is Map
            ? Map<String, dynamic>.from(entry.value as Map)
            : <String, dynamic>{if (entry.value != null) 'value': entry.value};
        if (key.isEmpty || isEmptyUuidJunk(key, val)) continue;
        map[key] = val;
        rows.add({'config_key': key, 'config_value': val});
      }
    }

    _settingsMap = map;
    _settingsRows = rows;

    final prereq = map['activation_prerequisites'] ?? const <String, dynamic>{};
    _vpaCtrl.text = '${prereq['upi_vpa'] ?? 'edushamiit.partner@upi'}';
    _gstCtrl.text = '${prereq['gst_rate_pct'] ?? 18}';
    _slaCtrl.text = '${prereq['loan_review_sla_days'] ?? 3}';
    _supportPhoneCtrl.text = '${prereq['support_phone'] ?? '+91 95484 50539'}';
    _supportEmailCtrl.text = '${prereq['support_email'] ?? 'info@shamiit.com'}';
  }

  Future<dynamic> _safeGet(
    String sectionKey,
    String endpoint, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final res = await ApiService().get(endpoint, query: query, useCache: false);
      _sectionErrors[sectionKey] = null;
      return res['data'];
    } catch (e) {
      _sectionErrors[sectionKey] = e.toString();
      return null;
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _sectionErrors.clear();
    });

    await SystemLookupService.instance
        .ensureLoaded(platformMode: true)
        .catchError((_) {});

    // Single round-trip consolidated fetch first (avoids 10-way connection burst).
    bool usedHubOverview = false;
    try {
      final hubRes = await ApiService().get(
        '/v1/admin/partners/hub-overview',
        useCache: false,
      );
      if (!mounted) return;
      final d = hubRes['data'];
      if (hubRes['success'] == true && d is Map) {
        final data = Map<String, dynamic>.from(d);
        _dash = _castMap(data['dashboard']);
        _applyApplicationsData(data['applications']);
        _kycRows = _castList(data['kyc']);
        _loans = _castList(data['loans']);
        _zones = _castList(data['zones']);
        final pRaw = data['plans'];
        _plans = pRaw is Map ? _castList(pRaw['plans']) : _castList(pRaw);
        _outbox = _castList(data['outbox']);
        _applySettingsData(data['settings']);
        _auditLogs = _castList(data['audit_logs']);
        usedHubOverview = true;
      }
    } catch (_) {
      // Fallback gracefully to per-endpoint requests if hub-overview is unavailable.
    }

    if (!usedHubOverview) {
      final results = await Future.wait([
        _safeGet('dashboard', '/v1/admin/partners/dashboard'),
        _safeGet('applications', '/v1/admin/partners/applications', query: {
          if (_appSearch.text.trim().isNotEmpty) 'search': _appSearch.text.trim(),
          if (_appRegFilter != 'all') 'registration_type': _appRegFilter,
          if (_appFundFilter != 'all') 'funding_type': _appFundFilter,
          if (_appStatusFilter != 'all') 'status': _appStatusFilter,
          'page': _appsPage,
          'page_size': _appsPageSize,
        }),
        _safeGet('kyc', '/v1/admin/partners/kyc'),
        _safeGet('loans', '/v1/admin/partners/loans'),
        _safeGet('zones', '/v1/admin/partners/zones'),
        _safeGet('outbox', '/v1/admin/partners/provisioning-outbox'),
        _safeGet('settings', '/v1/admin/partners/settings'),
        _safeGet('audit', '/v1/admin/partners/audit-logs'),
      ]);
      if (!mounted) return;
      if (results[0] != null) _dash = _castMap(results[0]);
      if (results[1] != null) _applyApplicationsData(results[1]);
      if (results[2] != null) _kycRows = _castList(results[2]);
      if (results[3] != null) _loans = _castList(results[3]);
      if (results[4] != null) _zones = _castList(results[4]);
      if (results[5] != null) _outbox = _castList(results[5]);
      if (results[6] != null) _applySettingsData(results[6]);
      if (results[7] != null) _auditLogs = _castList(results[7]);
    }

    if (mounted) {
      _applyInitialFocusFilters();
      setState(() {
        _loading = false;
        _hasLoadedOnce = true;
      });
    }
  }

  Future<void> _reloadApps({int? page}) async {
    final targetPage = page ?? _appsPage;
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/applications',
        query: {
          if (_appSearch.text.trim().isNotEmpty) 'search': _appSearch.text.trim(),
          if (_appRegFilter != 'all') 'registration_type': _appRegFilter,
          if (_appFundFilter != 'all') 'funding_type': _appFundFilter,
          if (_appStatusFilter != 'all') 'status': _appStatusFilter,
          'page': targetPage,
          'page_size': _appsPageSize,
        },
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _appsPage = targetPage;
        _sectionErrors['applications'] = null;
        _applyApplicationsData(res['data']);
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _reloadKyc() async {
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/kyc',
        query: {
          if (_kycStatusFilter != 'all') 'status': _kycStatusFilter,
          if (_kycSearch.text.trim().isNotEmpty) 'search': _kycSearch.text.trim(),
        },
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _sectionErrors['kyc'] = null;
        _kycRows = _castList(res['data']);
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _reloadLoans() async {
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/loans',
        query: {
          if (_loanStatusFilter != 'all') 'status': _loanStatusFilter,
          if (_loanSearch.text.trim().isNotEmpty) 'search': _loanSearch.text.trim(),
        },
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _sectionErrors['loans'] = null;
        _loans = _castList(res['data']);
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _reloadOutbox() async {
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/provisioning-outbox',
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _sectionErrors['outbox'] = null;
        _outbox = _castList(res['data']);
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Widget _sectionBanner(String sectionKey, VoidCallback onRetry) {
    final err = _sectionErrors[sectionKey];
    if (err == null || err.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: cs.error, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              err,
              style: TextStyle(color: cs.onErrorContainer, fontSize: 12.5),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }

  Color _statusColor(String status) {
    final s = status.toUpperCase();
    if (s.contains('ACTIVE') ||
        s == 'APPROVED' ||
        s == 'VERIFIED' ||
        s == 'SUCCESSFUL' ||
        s == 'COMPLETED' ||
        s == 'AVAILABLE') {
      return const Color(0xFF10B981);
    }
    if (s.contains('REJECT') ||
        s.contains('FAIL') ||
        s.contains('DEAD') ||
        s.contains('BLOCK') ||
        s.contains('REFUND')) {
      return const Color(0xFFEF4444);
    }
    if (s.contains('REQUIRED') ||
        s.contains('UNDER_REVIEW') ||
        s.contains('PENDING') ||
        s.contains('RESERVED')) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFF6366F1);
  }

  Widget _statusChip(String status) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        status.replaceAll('_', ' '),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  int? _tabCountBadge(int tabIndex) {
    final kpis = _castMap(_dash['kpis']);
    switch (tabIndex) {
      case 1:
        return (kpis['pending_applications'] as num?)?.toInt();
      case 2:
        return (kpis['under_kyc_verification'] as num?)?.toInt();
      case 3:
        return (kpis['pending_loan_applications'] as num?)?.toInt();
      case 5:
        return _apps.where((a) {
          final st = '${a['status'] ?? ''}'.toUpperCase();
          return st != 'DRAFT' && st != 'ACTIVE';
        }).length;
      default:
        return null;
    }
  }

  Widget _responsiveKpiWrap(List<Widget> cards) {
    return LayoutBuilder(
      builder: (ctx, c) {
        final w = c.maxWidth;
        final cols = w >= 1200 ? 4 : (w >= 760 ? 2 : 1);
        final cardW = cols == 1 ? w : (w - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: cards.map((card) => SizedBox(width: cardW, child: card)).toList(),
        );
      },
    );
  }

  Widget _miniActionButton({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool filled = false,
    Color? color,
  }) {
    if (filled) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        style: FilledButton.styleFrom(
          backgroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 14, color: color),
      label: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
      ),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        side: color != null ? BorderSide(color: color.withValues(alpha: 0.45)) : null,
      ),
    );
  }

  Widget _boolBadge(bool ok, String label) {
    final c = ok ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.schedule_rounded, size: 11, color: c),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(platformAuthProvider);
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isCompactViewport = size.width < 900 || size.height < 760;
    final pad = size.width < 700 ? 12.0 : 20.0;

    final header = PlatformPageHeader(
      eyebrow: 'B2B Channel Governance',
      title: 'EduSHAMIIT Partner Management Hub',
      subtitle:
          'Applications, KYC review, financing approvals, territories, plans, billing reconciliation & audit logs.',
      icon: Icons.hub_rounded,
      isLoading: _loading,
      onRefresh: _loadAll,
      actions: [
        if (ref.read(platformAuthProvider).canReadModule('institutes'))
          PlatformPageHeader.secondaryButton(
            context: context,
            onPressed: () => context.go('/platform/institutes'),
            icon: Icons.apartment_rounded,
            label: 'Partner Directory',
          ),
        if (ref.read(platformAuthProvider).canReadModule('subscriptions'))
          PlatformPageHeader.secondaryButton(
            context: context,
            onPressed: () => context.go('/platform/subscriptions/plans'),
            icon: Icons.workspace_premium_rounded,
            label: 'Plans, Coupons & Billing',
          ),
        PlatformPageHeader.primaryButton(
          onPressed: _loading ? null : _loadAll,
          icon: Icons.refresh_rounded,
          label: 'Refresh Hub',
        ),
      ],
    );

    final visibleTabs = _visiblePartnerTabs();
    if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabCtrl.index)) {
      final fallback = visibleTabs.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tabCtrl.index != fallback) {
          _tabCtrl.animateTo(fallback);
          setState(() {});
        }
      });
    }

    final tabBarBox = Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF141B2D) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : cs.outlineVariant.withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.22 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: PlatformTabBar(
        controller: _tabCtrl,
        visibleIndices: visibleTabs,
        onTap: (_) => setState(() {}),
        tabs: [
          for (var i = 0; i < _tabs.length; i++)
            PlatformTabItem(
              () {
                final badge = _tabCountBadge(i);
                return badge != null && badge > 0
                    ? '${_tabs[i].$2} ($badge)'
                    : _tabs[i].$2;
              }(),
              icon: _tabs[i].$1,
            ),
        ],
      ),
    );

    final bodyContent = (_loading && !_hasLoadedOnce)
        ? const Center(child: CircularProgressIndicator())
        : TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            controller: _tabCtrl,
            children: [
              _buildDashboardTab(cs),
              _buildApplicationsTab(cs),
              _buildKycTab(cs),
              _buildLoansTab(cs),
              _buildZonesTab(cs),
              _buildActivationTab(cs),
              _buildSettingsTab(cs),
              _buildAuditReportsTab(cs),
            ],
          );

    if (isCompactViewport) {
      final minBodyH = math.max(540.0, size.height - pad * 2 - 200);
      return SingleChildScrollView(
        padding: EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 12),
            tabBarBox,
            if (_loading && _hasLoadedOnce)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            const SizedBox(height: 12),
            SizedBox(height: minBodyH, child: bodyContent),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 12),
          tabBarBox,
          if (_loading && _hasLoadedOnce)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          const SizedBox(height: 12),
          Expanded(child: bodyContent),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Tab 0 — Dashboard KPIs & Charts
  // -------------------------------------------------------------------------
  Widget _buildDashboardTab(ColorScheme cs) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final kpis = _castMap(_dash['kpis']);
    final trend = _castList(_dash['trends'] ?? _dash['daily_trend']);
    final planDist = _castList(_dash['plan_distribution']);
    final geoDist =
        _castList(_dash['geographic_distribution'] ?? _dash['geo_distribution']);

    final totalApps = (_appsTotal > 0 ? _appsTotal : _apps.length);
    final totalPlanCount = planDist.fold<num>(0, (s, e) => s + ((e['count'] as num?) ?? 0));
    final totalGeoCount = geoDist.fold<num>(0, (s, e) => s + ((e['count'] as num?) ?? 0));

    final metricCards = [
      ('Total Partners', '${kpis['total_partners'] ?? 0}', 'Active + onboarded network', Icons.groups_rounded, const Color(0xFF6366F1), 5, null),
      ('Active Partners', '${kpis['active_partners'] ?? 0}', 'Live licensed tenants', Icons.verified_rounded, const Color(0xFF10B981), 5, null),
      ('Partner Revenue', PartnerOnboardingSession.formatInr((kpis['total_partner_revenue'] as num?) ?? 0), 'Verified collections →', Icons.currency_rupee_rounded, const Color(0xFF8B5CF6), null, '/platform/billing?subtab=2'),
      ('Zone Occupancy', '${kpis['zones_assigned'] ?? 0} / ${kpis['total_zones'] ?? 0}', 'Territories allocated', Icons.map_outlined, const Color(0xFF0EA5E9), 4, null),
      ('Pending Applications', '${kpis['pending_applications'] ?? 0}', 'In onboarding funnel', Icons.pending_actions_rounded, const Color(0xFF7C3AED), 1, null),
      ('Under KYC Review', '${kpis['under_kyc_verification'] ?? 0}', 'Docs & PAN verification', Icons.badge_outlined, const Color(0xFF14B8A6), 2, null),
      ('Pending Loans', '${kpis['pending_loan_applications'] ?? 0}', 'Financing desk queue', Icons.account_balance_rounded, const Color(0xFFF59E0B), 3, null),
      ('Approved Loans', '${kpis['approved_loans'] ?? 0}', 'Sanctioned cases', Icons.check_circle_outline, const Color(0xFF22C55E), 3, null),
      ('Pending Payments', '${kpis['pending_payments'] ?? 0}', 'Reconcile in Billing →', Icons.hourglass_top_rounded, const Color(0xFF06B6D4), null, '/platform/billing?subtab=2'),
      ('Provisioning Failures', '${kpis['provisioning_failures'] ?? 0}', 'Outbox retries needed', Icons.sync_problem_rounded, const Color(0xFFF97316), 5, null),
      ('Suspended Partners', '${kpis['suspended_partners'] ?? 0}', 'Restricted accounts', Icons.pause_circle_outline, const Color(0xFFEF4444), null, null),
      ('Rejected Apps', '${kpis['rejected_applications'] ?? 0}', 'Closed applications', Icons.cancel_outlined, const Color(0xFF64748B), 1, null),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionBanner('dashboard', _loadAll),
          _responsiveKpiWrap([
            for (final m in metricCards)
              InkWell(
                onTap: m.$7 != null
                    ? () => context.go(m.$7!)
                    : (m.$6 == null ? null : () => _tabCtrl.animateTo(m.$6!)),
                borderRadius: BorderRadius.circular(14),
                child: PlatformKpiCard(
                  label: m.$1,
                  value: m.$2,
                  sublabel: m.$3,
                  icon: m.$4,
                  color: m.$5,
                ),
              ),
          ]),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, c) {
              final isWide = c.maxWidth >= 980;
              final chartCard = PlatformSectionCard(
                title: '14-Day Applications & Activations Trend',
                subtitle: 'Daily onboarding intake vs activated partner tenants',
                trailing: [
                  _legendDot(cs.primary, 'Applications'),
                  _legendDot(const Color(0xFF10B981), 'Activations'),
                ],
                child: SizedBox(
                  height: 230,
                  child: trend.isEmpty
                      ? const Center(child: Text('No trend data recorded yet.'))
                      : BarChart(
                          BarChartData(
                            gridData: const FlGridData(show: true),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (v, _) {
                                    final i = v.toInt();
                                    if (i < 0 || i >= trend.length) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text('${trend[i]['day'] ?? ''}',
                                          style: const TextStyle(fontSize: 10)),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: [
                              for (var i = 0; i < trend.length; i++)
                                BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: ((trend[i]['applications'] as num?) ?? 0).toDouble(),
                                      color: cs.primary,
                                      width: 10,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    BarChartRodData(
                                      toY: ((trend[i]['activations'] as num?) ?? 0).toDouble(),
                                      color: const Color(0xFF10B981),
                                      width: 10,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                ),
              );

              final breakdownCard = PlatformSectionCard(
                title: 'Plan & Territory Pipeline Breakdown',
                subtitle: '$totalApps tracked application(s) across ${geoDist.length} region(s)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Plan Distribution',
                        style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 8),
                    if (planDist.isEmpty)
                      const Text('No plan selections recorded yet.')
                    else
                      for (final p in planDist) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text('${p['plan_code'] ?? 'unselected'}',
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                            ),
                            Text(
                              '${p['count'] ?? 0} (${PartnerOnboardingSession.formatInr((p['pipeline_value'] as num?) ?? 0)})',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: totalPlanCount > 0
                                ? (((p['count'] as num?) ?? 0) / totalPlanCount).clamp(0.0, 1.0)
                                : 0,
                            minHeight: 6,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    const Divider(height: 20),
                    Text('Geographic Distribution',
                        style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 8),
                    if (geoDist.isEmpty)
                      const Text('No regional distribution recorded yet.')
                    else
                      for (final g in geoDist.take(6))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text('${g['region'] ?? 'Unassigned'}',
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                              ),
                              SizedBox(
                                width: 90,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: totalGeoCount > 0
                                        ? (((g['count'] as num?) ?? 0) / totalGeoCount).clamp(0.0, 1.0)
                                        : 0,
                                    minHeight: 6,
                                    color: const Color(0xFF0EA5E9),
                                    backgroundColor: dark ? Colors.white10 : const Color(0xFFE2E8F0),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('${g['count'] ?? 0}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                            ],
                          ),
                        ),
                  ],
                ),
              );

              if (!isWide) {
                return Column(
                  children: [
                    chartCard,
                    const SizedBox(height: 14),
                    breakdownCard,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: chartCard),
                  const SizedBox(width: 14),
                  Expanded(flex: 4, child: breakdownCard),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11.5)),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Tab 1 — Applications Queue + Detail Drawer + Review Dialog
  // -------------------------------------------------------------------------
  List<DropdownMenuItem<String>> _lookupMenuItems(
    String lookupKey,
    String allLabel,
    List<DropdownMenuItem<String>> fallback,
  ) {
    final opts = SystemLookupService.instance
        .cachedOptions(lookupKey, platformMode: true);
    if (opts.isEmpty) {
      return [DropdownMenuItem(value: 'all', child: Text(allLabel)), ...fallback];
    }
    return [
      DropdownMenuItem(value: 'all', child: Text(allLabel)),
      ...opts.map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))),
    ];
  }

  Widget _buildApplicationsTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionBanner('applications', () => _reloadApps()),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Partner Applications Pipeline ($_appsTotal)',
            items: _apps,
            loading: _loading && !_hasLoadedOnce,
            itemKey: (a) => '${a['id'] ?? a['application_code']}',
            onRefresh: () => _reloadApps(page: _appsPage),
            searchHint: 'Search code, applicant, email, zone...',
            searchMatcher: (a) =>
                '${a['application_code']} ${a['applicant_name']} ${a['email']} ${a['plan_code']} ${a['zone_summary']} ${a['status']}',
            extraCommandActions: [
              if (_canCreatePartner)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openAppUpsertDialog(),
                  icon: Icons.add_rounded,
                  label: 'New Application',
                ),
            ],
            extraCommandFilters: [
              SizedBox(
                width: 170,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: _appRegFilter,
                  compact: true,
                  hint: 'Registration Type',
                  items: _lookupMenuItems('PARTNER_REG_TYPE', 'All Types', const [
                    DropdownMenuItem(value: 'individual', child: Text('Individual')),
                    DropdownMenuItem(value: 'company', child: Text('Company / LLP')),
                    DropdownMenuItem(value: 'business', child: Text('Business')),
                  ]),
                  onChanged: (v) {
                    setState(() => _appRegFilter = v ?? 'all');
                    _reloadApps(page: 1);
                  },
                ),
              ),
              SizedBox(
                width: 170,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: _appFundFilter,
                  compact: true,
                  hint: 'Funding Type',
                  items: _lookupMenuItems('PARTNER_FUNDING_TYPE', 'All Funding', const [
                    DropdownMenuItem(value: 'self_funded', child: Text('Self-Funded')),
                    DropdownMenuItem(value: 'loan', child: Text('Financing / Loan')),
                  ]),
                  onChanged: (v) {
                    setState(() => _appFundFilter = v ?? 'all');
                    _reloadApps(page: 1);
                  },
                ),
              ),
              SizedBox(
                width: 190,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: _appStatusFilter,
                  compact: true,
                  hint: 'Application Status',
                  items: _lookupMenuItems(
                    'PARTNER_APPLICATION_STATUS',
                    'All Statuses',
                    const [
                      DropdownMenuItem(value: 'PENDING', child: Text('Pending')),
                      DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('Under Review')),
                      DropdownMenuItem(value: 'APPROVED', child: Text('Approved / Active')),
                      DropdownMenuItem(value: 'REJECTED', child: Text('Rejected')),
                      DropdownMenuItem(value: 'INCOMPLETE', child: Text('Incomplete Drafts')),
                    ],
                  ),
                  onChanged: (v) {
                    setState(() => _appStatusFilter = v ?? 'all');
                    _reloadApps(page: 1);
                  },
                ),
              ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Application & Applicant',
                width: 245,
                compare: (a, b) => '${a['application_code'] ?? ''}'.compareTo('${b['application_code'] ?? ''}'),
                cellBuilder: (a) {
                  final isHi = widget.initialAppId != null && widget.initialAppId == '${a['id'] ?? ''}';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${a['application_code'] ?? '-'} • ${a['applicant_name'] ?? '-'}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: isHi ? cs.primary : null,
                        ),
                      ),
                      Text(
                        '${a['email'] ?? '-'}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ],
                  );
                },
              ),
              CommonGridColumn(
                label: 'Type & Funding',
                width: 145,
                compare: (a, b) => '${a['funding_type'] ?? ''}'.compareTo('${b['funding_type'] ?? ''}'),
                cellBuilder: (a) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${a['registration_type'] ?? '-'}'.toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    Text('${a['funding_type'] ?? '-'}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Plan & Territory',
                width: 185,
                compare: (a, b) => '${a['plan_code'] ?? ''}'.compareTo('${b['plan_code'] ?? ''}'),
                cellBuilder: (a) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${a['plan_code'] ?? 'No Plan'}',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    Text('${a['zone_summary'] ?? 'No Zone'}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Checks',
                width: 225,
                cellBuilder: (a) => Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    _boolBadge(a['email_verified'] == true, 'Email'),
                    _boolBadge(a['phone_verified'] == true, 'Phone'),
                    _statusChip('KYC ${a['kyc_status'] ?? 'pending'}'),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Payable',
                width: 125,
                compare: (a, b) => ((a['total_payable'] as num?) ?? 0).compareTo((b['total_payable'] as num?) ?? 0),
                cellBuilder: (a) => Text(
                  PartnerOnboardingSession.formatInr((a['total_payable'] as num?) ?? 0),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              CommonGridColumn(
                label: 'Status',
                width: 155,
                compare: (a, b) => '${a['status'] ?? ''}'.compareTo('${b['status'] ?? ''}'),
                cellBuilder: (a) => _statusChip('${a['status'] ?? 'DRAFT'}'),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 390,
                resizable: false,
                cellBuilder: (a) => Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _miniActionButton(
                      label: 'Inspect',
                      icon: Icons.visibility_outlined,
                      onPressed: () => _openAppDetailDialog('${a['id'] ?? ''}'),
                    ),
                    if (_canUpdatePartner) ...[
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openAppUpsertDialog(existing: a),
                      ),
                      _miniActionButton(
                        label: 'Review / Notes',
                        icon: Icons.rate_review_outlined,
                        onPressed: () => _openAppReviewDialog(a),
                      ),
                    ],
                    if ('${a['partner_id'] ?? ''}'.isNotEmpty &&
                        ref.read(platformAuthProvider).canReadModule('institutes'))
                      _miniActionButton(
                        label: 'Open Partner',
                        icon: Icons.open_in_new_rounded,
                        filled: true,
                        onPressed: () => context.go('/platform/institutes/${a['partner_id']}'),
                      ),
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteApplication(a),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, a) => PlatformSectionCard(
              title: '${a['application_code']} • ${a['applicant_name']}',
              subtitle:
                  '${a['registration_type']} • ${a['funding_type']} • ${a['plan_code'] ?? 'No Plan'} • ${a['zone_summary'] ?? 'No Zone'}',
              trailing: [_statusChip('${a['status'] ?? 'DRAFT'}')],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${a['email'] ?? ''} • Payable: ${PartnerOnboardingSession.formatInr((a['total_payable'] as num?) ?? 0)}'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _miniActionButton(
                        label: 'Inspect',
                        icon: Icons.visibility_outlined,
                        onPressed: () => _openAppDetailDialog('${a['id'] ?? ''}'),
                      ),
                      if (_canUpdatePartner) ...[
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openAppUpsertDialog(existing: a),
                        ),
                        _miniActionButton(
                          label: 'Review / Notes',
                          icon: Icons.rate_review_outlined,
                          onPressed: () => _openAppReviewDialog(a),
                        ),
                      ],
                      if ('${a['partner_id'] ?? ''}'.isNotEmpty &&
                          ref.read(platformAuthProvider).canReadModule('institutes'))
                        _miniActionButton(
                          label: 'Open Partner',
                          icon: Icons.open_in_new_rounded,
                          filled: true,
                          onPressed: () => context.go('/platform/institutes/${a['partner_id']}'),
                        ),
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteApplication(a),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_appsTotal > _appsPageSize)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _appsPage > 1 ? () => _reloadApps(page: _appsPage - 1) : null,
                  child: const Text('Previous'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('Page $_appsPage'),
                ),
                OutlinedButton(
                  onPressed: (_appsPage * _appsPageSize) < _appsTotal
                      ? () => _reloadApps(page: _appsPage + 1)
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _openAppDetailDialog(String appId) async {
    if (appId.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _ApplicationDetailDialog(appId: appId),
    );
  }

  Future<void> _openAppReviewDialog(Map<String, dynamic> app) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ApplicationReviewDialog(app: app),
    );
    if (result == null) return;
    await _submitAppAction(
      '${app['id']}',
      result['action'] as String,
      result['public_comment'] as String,
      result['internal_notes'] as String,
      missing: result['missing'] as String?,
      reviewerId: result['reviewer_id'] as String?,
    );
  }

  Future<void> _submitAppAction(
    String appId,
    String action,
    String pubComment,
    String intNotes, {
    String? missing,
    String? reviewerId,
  }) async {
    try {
      await ApiService().post('/v1/admin/partners/applications/$appId/review', {
        'action': action,
        'public_comment': pubComment.trim(),
        'internal_notes': intNotes.trim(),
        if (reviewerId != null && reviewerId.trim().isNotEmpty)
          'reviewer_id': reviewerId.trim(),
        if (missing != null && missing.trim().isNotEmpty)
          'missing_items': [missing.trim()],
      });
      if (!mounted) return;
      showMasterToast(context, 'Application $action recorded.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 2 — KYC Verification
  // -------------------------------------------------------------------------
  Widget _buildKycTab(ColorScheme cs) {
    final verifiedCnt = _kycRows.where((k) => '${k['verification_status']}' == 'verified').length;
    final pendingCnt = _kycRows.where((k) => '${k['verification_status'] ?? 'pending'}' == 'pending').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionBanner('kyc', _reloadKyc),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'KYC Document Verification Queue (${_kycRows.length}) • $pendingCnt Pending • $verifiedCnt Verified',
            items: _kycRows,
            loading: _loading && !_hasLoadedOnce,
            itemKey: (k) => '${k['id'] ?? k['application_code']}',
            onRefresh: _reloadKyc,
            searchHint: 'Search code, applicant, PAN, GSTIN...',
            searchMatcher: (k) =>
                '${k['application_code']} ${k['applicant_name']} ${k['pan_masked']} ${k['gstin']} ${k['business_reg_number']} ${k['verification_status']}',
            extraCommandActions: [
              if (_canCreatePartner)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openKycUpsertDialog(),
                  icon: Icons.add_rounded,
                  label: 'Add KYC Record',
                ),
            ],
            extraCommandFilters: [
              SizedBox(
                width: 190,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: _kycStatusFilter,
                  compact: true,
                  hint: 'KYC Status',
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All KYC Statuses')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'verified', child: Text('Verified')),
                    DropdownMenuItem(value: 'resubmit_required', child: Text('Resubmit Required')),
                    DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                  ],
                  onChanged: (v) {
                    setState(() => _kycStatusFilter = v ?? 'all');
                    _reloadKyc();
                  },
                ),
              ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Application & Applicant',
                width: 240,
                compare: (a, b) => '${a['application_code'] ?? ''}'.compareTo('${b['application_code'] ?? ''}'),
                cellBuilder: (k) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${k['application_code']} • ${k['applicant_name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${k['registration_type'] ?? '-'}'.toUpperCase(),
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Tax & Identity Numbers',
                width: 230,
                cellBuilder: (k) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('PAN: ${k['pan_masked'] ?? 'N/A'} • Aadhaar: XXXX-${k['aadhaar_last4'] ?? '****'}',
                        style: GoogleFonts.jetBrainsMono(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    Text('GSTIN: ${k['gstin'] ?? 'N/A'} • Reg#: ${k['business_reg_number'] ?? 'N/A'}',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Verification Status',
                width: 155,
                compare: (a, b) => '${a['verification_status'] ?? ''}'.compareTo('${b['verification_status'] ?? ''}'),
                cellBuilder: (k) => _statusChip('${k['verification_status'] ?? 'pending'}'),
              ),
              CommonGridColumn(
                label: 'Reviewer Notes',
                width: 220,
                cellBuilder: (k) => Text(
                  '${k['public_notes'] ?? 'Awaiting verification'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 385,
                resizable: false,
                cellBuilder: (k) => Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _miniActionButton(
                      label: 'Docs',
                      icon: Icons.folder_open_rounded,
                      onPressed: () => _openAppDetailDialog('${k['application_id'] ?? ''}'),
                    ),
                    if (_canUpdatePartner) ...[
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openKycUpsertDialog(existing: k),
                      ),
                      _miniActionButton(
                        label: 'Decision / Notes',
                        icon: Icons.edit_note_rounded,
                        onPressed: () => _openKycDecisionDialog(k),
                      ),
                      _miniActionButton(
                        label: 'Approve KYC',
                        icon: Icons.verified_user_rounded,
                        filled: true,
                        color: const Color(0xFF10B981),
                        onPressed: () => _decideKyc('${k['id']}', 'approve'),
                      ),
                    ],
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteKyc(k),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, k) => PlatformSectionCard(
              title: '${k['application_code']} • ${k['applicant_name']}',
              subtitle: 'PAN: ${k['pan_masked'] ?? 'N/A'} • GSTIN: ${k['gstin'] ?? 'N/A'}',
              trailing: [_statusChip('${k['verification_status'] ?? 'pending'}')],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Notes: ${k['public_notes'] ?? 'None'}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _miniActionButton(
                        label: 'Docs',
                        icon: Icons.folder_open_rounded,
                        onPressed: () => _openAppDetailDialog('${k['application_id'] ?? ''}'),
                      ),
                      if (_canUpdatePartner) ...[
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openKycUpsertDialog(existing: k),
                        ),
                        _miniActionButton(
                          label: 'Decision / Notes',
                          icon: Icons.edit_note_rounded,
                          onPressed: () => _openKycDecisionDialog(k),
                        ),
                        _miniActionButton(
                          label: 'Approve KYC',
                          icon: Icons.verified_user_rounded,
                          filled: true,
                          color: const Color(0xFF10B981),
                          onPressed: () => _decideKyc('${k['id']}', 'approve'),
                        ),
                      ],
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteKyc(k),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openKycDecisionDialog(Map<String, dynamic> kyc) async {
    final res = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _KycDecisionDialog(kyc: kyc),
    );
    if (res == null) return;
    await _decideKyc(
      '${kyc['id']}',
      res['action']!,
      publicNotes: res['public_notes'],
      reviewerNotes: res['reviewer_notes'],
    );
  }

  Future<void> _decideKyc(
    String kycId,
    String action, {
    String? publicNotes,
    String? reviewerNotes,
  }) async {
    try {
      await ApiService().post('/v1/admin/partners/kyc/$kycId/decision', {
        'action': action,
        'public_notes': (publicNotes?.trim().isNotEmpty ?? false)
            ? publicNotes!.trim()
            : 'KYC updated ($action) by Admin',
        if (reviewerNotes != null && reviewerNotes.trim().isNotEmpty)
          'reviewer_notes': reviewerNotes.trim(),
      });
      if (!mounted) return;
      showMasterToast(context, 'KYC decision ($action) saved.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 3 — Loan Applications
  // -------------------------------------------------------------------------
  Widget _buildLoansTab(ColorScheme cs) {
    final totalFin = _loans.fold<double>(
      0,
      (s, l) => s + ((l['requested_financing_amount'] as num?) ?? 0).toDouble(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionBanner('loans', _reloadLoans),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Partner Financing & Loan Desk (${_loans.length}) • Requested: ${PartnerOnboardingSession.formatInr(totalFin)}',
            items: _loans,
            loading: _loading && !_hasLoadedOnce,
            itemKey: (l) => '${l['id'] ?? l['loan_reference']}',
            onRefresh: _reloadLoans,
            searchHint: 'Search loan ref, app code, applicant...',
            searchMatcher: (l) =>
                '${l['loan_reference']} ${l['application_code']} ${l['applicant_name']} ${l['plan_code']} ${l['zone_summary']} ${l['status']}',
            extraCommandActions: [
              if (_canCreatePartner)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openLoanUpsertDialog(),
                  icon: Icons.add_rounded,
                  label: 'Add Loan Entry',
                ),
            ],
            extraCommandFilters: [
              SizedBox(
                width: 195,
                child: AppSearchableDropdown<String>.fromMenuItems(
                  value: _loanStatusFilter,
                  compact: true,
                  hint: 'Loan Status',
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Loan Statuses')),
                    DropdownMenuItem(value: 'SUBMITTED', child: Text('Submitted')),
                    DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('Under Review')),
                    DropdownMenuItem(value: 'DOCUMENTS_REQUIRED', child: Text('Documents Required')),
                    DropdownMenuItem(value: 'APPROVED', child: Text('Approved')),
                    DropdownMenuItem(value: 'REJECTED', child: Text('Rejected')),
                  ],
                  onChanged: (v) {
                    setState(() => _loanStatusFilter = v ?? 'all');
                    _reloadLoans();
                  },
                ),
              ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Loan Ref & Applicant',
                width: 245,
                compare: (a, b) => '${a['loan_reference'] ?? ''}'.compareTo('${b['loan_reference'] ?? ''}'),
                cellBuilder: (l) {
                  final isHi = widget.initialLoanId != null &&
                      (widget.initialLoanId == '${l['id'] ?? ''}' ||
                          widget.initialLoanId == '${l['loan_reference'] ?? ''}');
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${l['loan_reference']} • ${l['applicant_name']}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isHi ? cs.primary : null,
                          )),
                      Text('App: ${l['application_code'] ?? '-'}',
                          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                    ],
                  );
                },
              ),
              CommonGridColumn(
                label: 'Plan & Territory',
                width: 195,
                cellBuilder: (l) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${l['plan_code'] ?? '-'}',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    Text('${l['zone_summary'] ?? '-'}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Financing',
                width: 140,
                compare: (a, b) => ((a['requested_financing_amount'] as num?) ?? 0)
                    .compareTo((b['requested_financing_amount'] as num?) ?? 0),
                cellBuilder: (l) => Text(
                  PartnerOnboardingSession.formatInr((l['requested_financing_amount'] as num?) ?? 0),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              CommonGridColumn(
                label: 'Income & Budget',
                width: 185,
                cellBuilder: (l) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Income: ${l['annual_income_or_turnover'] ?? 'N/A'}',
                        style: const TextStyle(fontSize: 12)),
                    Text('Budget: ${l['investment_budget'] ?? 'N/A'}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Status',
                width: 155,
                compare: (a, b) => '${a['status'] ?? ''}'.compareTo('${b['status'] ?? ''}'),
                cellBuilder: (l) => _statusChip('${l['status'] ?? 'SUBMITTED'}'),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 375,
                resizable: false,
                cellBuilder: (l) => Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _miniActionButton(
                      label: 'Inspect',
                      icon: Icons.visibility_outlined,
                      onPressed: () => _openAppDetailDialog('${l['application_id'] ?? ''}'),
                    ),
                    if (_canUpdatePartner) ...[
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openLoanUpsertDialog(existing: l),
                      ),
                      _miniActionButton(
                        label: 'Review',
                        icon: Icons.rate_review_outlined,
                        onPressed: () => _openLoanDecisionDialog(l),
                      ),
                      _miniActionButton(
                        label: 'Approve Loan',
                        icon: Icons.check_circle_outline_rounded,
                        filled: true,
                        color: const Color(0xFF10B981),
                        onPressed: () => _openLoanDecisionDialog(l, presetAction: 'approve'),
                      ),
                    ],
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteLoan(l),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, l) => PlatformSectionCard(
              title: '${l['loan_reference']} • ${l['applicant_name']}',
              subtitle: 'Plan: ${l['plan_code']} • Zone: ${l['zone_summary']}',
              trailing: [_statusChip('${l['status'] ?? 'SUBMITTED'}')],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Financing: ${PartnerOnboardingSession.formatInr((l['requested_financing_amount'] as num?) ?? 0)} • Budget: ${l['investment_budget'] ?? 'N/A'}'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _miniActionButton(
                        label: 'Inspect',
                        icon: Icons.visibility_outlined,
                        onPressed: () => _openAppDetailDialog('${l['application_id'] ?? ''}'),
                      ),
                      if (_canUpdatePartner) ...[
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openLoanUpsertDialog(existing: l),
                        ),
                        _miniActionButton(
                          label: 'Review',
                          icon: Icons.rate_review_outlined,
                          onPressed: () => _openLoanDecisionDialog(l),
                        ),
                        _miniActionButton(
                          label: 'Approve Loan',
                          icon: Icons.check_circle_outline_rounded,
                          filled: true,
                          color: const Color(0xFF10B981),
                          onPressed: () => _openLoanDecisionDialog(l, presetAction: 'approve'),
                        ),
                      ],
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteLoan(l),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openLoanDecisionDialog(
    Map<String, dynamic> loan, {
    String presetAction = 'under_review',
  }) async {
    final res = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _LoanDecisionDialog(loan: loan, initialAction: presetAction),
    );
    if (res == null) return;
    try {
      await ApiService().post('/v1/admin/partners/loans/${loan['id']}/decision', {
        'action': res['action'],
        if (res['finance_reviewer_id']?.trim().isNotEmpty ?? false)
          'finance_reviewer_id': res['finance_reviewer_id']!.trim(),
        'public_comment': res['public_comment']!.trim().isNotEmpty
            ? res['public_comment']!.trim()
            : 'Loan decision: ${res['action']}',
        if (res['internal_comment']?.trim().isNotEmpty ?? false)
          'internal_comment': res['internal_comment']!.trim(),
      });
      if (!mounted) return;
      showMasterToast(context, 'Loan updated (${res['action']}).');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 4 — Zone Management
  // -------------------------------------------------------------------------
  Widget _buildZonesTab(ColorScheme cs) {
    final availCount = _zones.where((z) => '${z['availability_status']}'.toLowerCase() == 'available').length;
    final assignedCount = _zones.where((z) => '${z['availability_status']}'.toLowerCase() == 'assigned').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionBanner('zones', _loadAll),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Partner Territories & Zones (${_zones.length}) • $availCount Available • $assignedCount Assigned',
            items: _zones,
            loading: _loading && !_hasLoadedOnce,
            itemKey: (z) => '${z['id'] ?? z['zone_code']}',
            onRefresh: _loadAll,
            searchHint: 'Search zone code, name, state, pincode...',
            searchMatcher: (z) =>
                '${z['zone_code']} ${z['zone_name']} ${z['country']} ${z['state']} ${z['city']} ${z['pincode']} ${z['assigned_partner_name']}',
            filters: [
              CommonGridFilter<Map<String, dynamic>>(
                label: 'Availability',
                options: const ['available', 'reserved', 'assigned', 'blocked'],
                filterFn: (z, opt) => '${z['availability_status'] ?? ''}'.toLowerCase() == opt,
              ),
              CommonGridFilter<Map<String, dynamic>>(
                label: 'Type',
                options: const ['domestic', 'international'],
                filterFn: (z, opt) => '${z['zone_type'] ?? ''}'.toLowerCase() == opt,
              ),
            ],
            extraCommandActions: [
              if (_canCreatePartner)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openZoneDialog(),
                  icon: Icons.add_location_alt_rounded,
                  label: 'Create / Edit Zone',
                ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Zone Code & Name',
                width: 230,
                compare: (a, b) => '${a['zone_code'] ?? ''}'.compareTo('${b['zone_code'] ?? ''}'),
                cellBuilder: (z) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${z['zone_code']} • ${z['zone_name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${z['zone_type'] ?? 'domestic'}'.toUpperCase(),
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Geography',
                width: 230,
                compare: (a, b) => '${a['state'] ?? ''}'.compareTo('${b['state'] ?? ''}'),
                cellBuilder: (z) => Text(
                  '${z['country'] ?? 'India'}, ${z['state'] ?? ''} ${z['city'] ?? ''} (${z['pincode'] ?? '-'})',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              CommonGridColumn(
                label: 'Radius',
                width: 95,
                compare: (a, b) => ((a['coverage_radius_km'] as num?) ?? 0).compareTo((b['coverage_radius_km'] as num?) ?? 0),
                cellBuilder: (z) => Text('${z['coverage_radius_km'] ?? 50} km',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              CommonGridColumn(
                label: 'Surcharge',
                width: 125,
                compare: (a, b) => ((a['zone_surcharge'] as num?) ?? 0).compareTo((b['zone_surcharge'] as num?) ?? 0),
                cellBuilder: (z) => Text(
                  PartnerOnboardingSession.formatInr((z['zone_surcharge'] as num?) ?? 0),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              CommonGridColumn(
                label: 'Availability',
                width: 135,
                compare: (a, b) => '${a['availability_status'] ?? ''}'.compareTo('${b['availability_status'] ?? ''}'),
                cellBuilder: (z) => _statusChip('${z['availability_status'] ?? 'available'}'),
              ),
              CommonGridColumn(
                label: 'Assigned Partner',
                width: 190,
                cellBuilder: (z) => Text(
                  '${z['assigned_partner_name'] ?? ''}'.trim().isEmpty
                      ? 'Unassigned'
                      : '${z['assigned_partner_name']}',
                  style: TextStyle(
                    fontSize: 12,
                    color: '${z['assigned_partner_name'] ?? ''}'.trim().isEmpty
                        ? cs.onSurfaceVariant
                        : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              CommonGridColumn(
                label: 'Action',
                width: 185,
                resizable: false,
                cellBuilder: (z) => Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openZoneDialog(existing: z),
                      ),
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteZone(z),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, z) => PlatformSectionCard(
              title: '${z['zone_code']} • ${z['zone_name']}',
              subtitle: '${z['country']}, ${z['state']} ${z['city'] ?? ''} (${z['pincode'] ?? '-'})',
              trailing: [_statusChip('${z['availability_status'] ?? 'available'}')],
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${PartnerOnboardingSession.formatInr((z['zone_surcharge'] as num?) ?? 0)} • ${z['coverage_radius_km'] ?? 50} km',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Wrap(
                    spacing: 6,
                    children: [
                      if (_canUpdatePartner)
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openZoneDialog(existing: z),
                        ),
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteZone(z),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openZoneDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ZoneUpsertDialog(existing: existing),
    );
    if (payload == null) return;
    try {
      await ApiService().post('/v1/admin/partners/zones', payload);
      if (!mounted) return;
      showMasterToast(context, 'Zone saved cleanly.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 5 — Partner Activation Console & Provisioning Outbox
  // -------------------------------------------------------------------------
  Widget _buildActivationTab(ColorScheme cs) {
    final ready = _apps.where((a) {
      final st = '${a['status'] ?? ''}';
      if (st == 'DRAFT') return false;
      if (_activationFilter == 'pending') return st != 'ACTIVE';
      if (_activationFilter == 'active') return st == 'ACTIVE';
      return true;
    }).toList();

    final awaitingCount = _apps.where((a) => '${a['status']}' != 'DRAFT' && '${a['status']}' != 'ACTIVE').length;
    final activeCount = _apps.where((a) => '${a['status']}' == 'ACTIVE').length;
    final failedOutbox = _outbox.where((o) {
      final st = '${o['status'] ?? ''}'.toLowerCase();
      return st.contains('fail') || st.contains('dead');
    }).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionBanner('outbox', _reloadOutbox),
          _responsiveKpiWrap([
            PlatformKpiCard(
              label: 'Awaiting Activation',
              value: '$awaitingCount',
              sublabel: 'Paid / approved pipeline',
              icon: Icons.bolt_rounded,
              color: const Color(0xFFF59E0B),
            ),
            PlatformKpiCard(
              label: 'Active Partners',
              value: '$activeCount',
              sublabel: 'Provisioned & live',
              icon: Icons.verified_rounded,
              color: const Color(0xFF10B981),
            ),
            PlatformKpiCard(
              label: 'Outbox Queue',
              value: '${_outbox.length}',
              sublabel: 'Provisioning dispatch tasks',
              icon: Icons.sync_rounded,
              color: cs.primary,
            ),
            PlatformKpiCard(
              label: 'Outbox Failures',
              value: '$failedOutbox',
              sublabel: failedOutbox == 0 ? 'All sync healthy' : 'Requires retry',
              icon: Icons.warning_amber_rounded,
              color: failedOutbox == 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
            ),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 360,
            child: CommonGrid<Map<String, dynamic>>(
              title: 'Partner Activation Pipeline (${ready.length})',
              items: ready,
              itemKey: (a) => '${a['id'] ?? a['application_code']}',
              onRefresh: _loadAll,
              searchHint: 'Search code, applicant, status...',
              searchMatcher: (a) => '${a['application_code']} ${a['applicant_name']} ${a['funding_type']} ${a['status']}',
              extraCommandFilters: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'pending', label: Text('Awaiting Activation')),
                    ButtonSegment(value: 'active', label: Text('Active Partners')),
                    ButtonSegment(value: 'all', label: Text('All Non-Draft')),
                  ],
                  selected: {_activationFilter},
                  onSelectionChanged: (s) => setState(() => _activationFilter = s.first),
                ),
              ],
              columns: [
                CommonGridColumn(
                  label: 'Application & Applicant',
                  width: 245,
                  compare: (a, b) => '${a['application_code'] ?? ''}'.compareTo('${b['application_code'] ?? ''}'),
                  cellBuilder: (a) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${a['application_code']} • ${a['applicant_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${a['email'] ?? '-'}',
                          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                CommonGridColumn(
                  label: 'Prerequisites',
                  width: 235,
                  cellBuilder: (a) => Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _boolBadge(a['email_verified'] == true, 'Email'),
                      _boolBadge(a['phone_verified'] == true, 'Mobile'),
                      _statusChip('KYC ${a['kyc_status'] ?? 'pending'}'),
                    ],
                  ),
                ),
                CommonGridColumn(
                  label: 'Funding & Plan',
                  width: 170,
                  cellBuilder: (a) => Text(
                    '${a['funding_type'] ?? '-'} • ${a['plan_code'] ?? '-'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                CommonGridColumn(
                  label: 'Status',
                  width: 170,
                  compare: (a, b) => '${a['status'] ?? ''}'.compareTo('${b['status'] ?? ''}'),
                  cellBuilder: (a) => _statusChip('${a['status'] ?? ''}'),
                ),
                CommonGridColumn(
                  label: 'Action',
                  width: 295,
                  resizable: false,
                  cellBuilder: (a) => Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if ('${a['status']}' == 'ACTIVE') ...[
                        if (ref.read(platformAuthProvider).canReadModule('institutes'))
                          _miniActionButton(
                            label: 'Manage Partner',
                            icon: Icons.open_in_new_rounded,
                            onPressed: () => context.go('/platform/institutes/${a['partner_id']}'),
                          ),
                      ] else if (_canUpdatePartner)
                        _miniActionButton(
                          label: 'Activate Now',
                          icon: Icons.bolt_rounded,
                          filled: true,
                          color: const Color(0xFF10B981),
                          onPressed: () async {
                            try {
                              await ApiService().post(
                                '/v1/admin/partners/activation/${a['id']}',
                                {},
                              );
                              if (!mounted) return;
                              showMasterToast(context, 'Partner activated idempotently.');
                              _loadAll();
                            } catch (e) {
                              if (mounted) showMasterToast(context, e.toString(), isError: true);
                            }
                          },
                        ),
                      if (_canUpdatePartner)
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openAppUpsertDialog(existing: a),
                        ),
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteApplication(a),
                        ),
                    ],
                  ),
                ),
              ],
              mobileCardBuilder: (ctx, a) => PlatformSectionCard(
                title: '${a['application_code']} • ${a['applicant_name']}',
                subtitle: 'KYC: ${a['kyc_status'] ?? 'pending'} • Funding: ${a['funding_type']}',
                trailing: [_statusChip('${a['status'] ?? ''}')],
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if ('${a['status']}' == 'ACTIVE') ...[
                      if (ref.read(platformAuthProvider).canReadModule('institutes'))
                        _miniActionButton(
                          label: 'Manage Partner',
                          icon: Icons.open_in_new_rounded,
                          onPressed: () => context.go('/platform/institutes/${a['partner_id']}'),
                        ),
                    ] else if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Activate Now',
                        icon: Icons.bolt_rounded,
                        filled: true,
                        color: const Color(0xFF10B981),
                        onPressed: () async {
                          try {
                            await ApiService().post('/v1/admin/partners/activation/${a['id']}', {});
                            if (!mounted) return;
                            showMasterToast(context, 'Partner activated idempotently.');
                            _loadAll();
                          } catch (e) {
                            if (mounted) showMasterToast(context, e.toString(), isError: true);
                          }
                        },
                      ),
                    if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openAppUpsertDialog(existing: a),
                      ),
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteApplication(a),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 340,
            child: CommonGrid<Map<String, dynamic>>(
              title: 'Provisioning Outbox Queue',
              items: _outbox,
              itemKey: (o) => '${o['id'] ?? '${o['task_type']}_${o['partner_id']}'}',
              onRefresh: _reloadOutbox,
              searchHint: 'Search task type, partner ID, error...',
              searchMatcher: (o) => '${o['task_type']} ${o['partner_id']} ${o['status']} ${o['last_error']}',
              extraCommandActions: [
                if (_canCreatePartner)
                  PlatformPageHeader.primaryButton(
                    onPressed: () => _openOutboxUpsertDialog(),
                    icon: Icons.add_rounded,
                    label: 'Queue Task',
                  ),
                if (_canUpdatePartner)
                  ElevatedButton.icon(
                    onPressed: _retryingOutbox
                        ? null
                        : () async {
                            setState(() => _retryingOutbox = true);
                            try {
                              final res = await ApiService().post(
                                '/v1/admin/partners/provisioning-outbox/retry',
                                {},
                              );
                              if (!mounted) return;
                              final processed = (res['data']?['processed'] ?? 0).toString();
                              showMasterToast(context, 'Provisioning outbox processed $processed item(s).');
                              await _reloadOutbox();
                            } catch (e) {
                              if (mounted) showMasterToast(context, e.toString(), isError: true);
                            } finally {
                              if (mounted) setState(() => _retryingOutbox = false);
                            }
                          },
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: Text(_retryingOutbox ? 'Retrying Outbox...' : 'Retry Provisioning Outbox'),
                  ),
              ],
              columns: [
                CommonGridColumn(
                  label: 'Task Type',
                  width: 210,
                  compare: (a, b) => '${a['task_type'] ?? ''}'.compareTo('${b['task_type'] ?? ''}'),
                  cellBuilder: (o) => Text('${o['task_type'] ?? 'sync'}',
                      style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12)),
                ),
                CommonGridColumn(
                  label: 'Partner ID',
                  width: 240,
                  cellBuilder: (o) => Text('${o['partner_id'] ?? '-'}',
                      style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: cs.onSurfaceVariant)),
                ),
                CommonGridColumn(
                  label: 'Attempts',
                  width: 95,
                  compare: (a, b) => ((a['attempts'] as num?) ?? 0).compareTo((b['attempts'] as num?) ?? 0),
                  cellBuilder: (o) => Text('${o['attempts'] ?? 0}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                CommonGridColumn(
                  label: 'Diagnostics',
                  width: 260,
                  cellBuilder: (o) => Text(
                    '${o['last_error'] ?? 'OK'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                CommonGridColumn(
                  label: 'Status',
                  width: 130,
                  cellBuilder: (o) => _statusChip('${o['status'] ?? 'pending'}'),
                ),
                CommonGridColumn(
                  label: 'Updated At',
                  width: 190,
                  cellBuilder: (o) => Text('${o['updated_at'] ?? o['created_at'] ?? '-'}',
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                ),
                CommonGridColumn(
                  label: 'Actions',
                  width: 185,
                  resizable: false,
                  cellBuilder: (o) => Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (_canUpdatePartner)
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openOutboxUpsertDialog(existing: o),
                        ),
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteOutbox(o),
                        ),
                    ],
                  ),
                ),
              ],
              mobileCardBuilder: (ctx, o) => PlatformSectionCard(
                title: '${o['task_type'] ?? 'sync'} • Partner ${o['partner_id'] ?? ''}',
                subtitle: 'Attempts: ${o['attempts'] ?? 0} • ${o['last_error'] ?? 'OK'}',
                trailing: [_statusChip('${o['status'] ?? 'pending'}')],
                child: Wrap(
                  spacing: 6,
                  children: [
                    if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openOutboxUpsertDialog(existing: o),
                      ),
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteOutbox(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Tab 8 — Partner Onboarding Settings
  // -------------------------------------------------------------------------
  Widget _buildSettingsTab(ColorScheme cs) {
    final prereq = _settingsMap['activation_prerequisites'] ?? const {};

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionBanner('settings', _loadAll),
          LayoutBuilder(
            builder: (ctx, c) {
              final wide = c.maxWidth >= 960;
              final formCard = PlatformSectionCard(
                title: 'Partner Activation Prerequisites & Payment Config',
                subtitle: 'Controls UPI checkout, GST invoicing, loan SLA, and Partner Support contact links',
                trailing: [
                  if (_canUpdatePartner)
                    ElevatedButton.icon(
                      onPressed: _savingSettings
                        ? null
                        : () async {
                            setState(() => _savingSettings = true);
                            try {
                              await ApiService().put(
                                '/v1/admin/partners/settings/activation_prerequisites',
                                {
                                  ...prereq,
                                  'upi_vpa': _vpaCtrl.text.trim(),
                                  'gst_rate_pct': double.tryParse(_gstCtrl.text.trim()) ?? 18,
                                  'loan_review_sla_days': int.tryParse(_slaCtrl.text.trim()) ?? 3,
                                  'support_phone': _supportPhoneCtrl.text.trim(),
                                  'support_email': _supportEmailCtrl.text.trim(),
                                },
                              );
                              if (!mounted) return;
                              showMasterToast(context, 'Settings saved.');
                              await _loadAll();
                            } catch (e) {
                              if (mounted) showMasterToast(context, e.toString(), isError: true);
                            } finally {
                              if (mounted) setState(() => _savingSettings = false);
                            }
                          },
                    icon: const Icon(Icons.save_rounded, size: 17),
                    label: Text(_savingSettings ? 'Saving...' : 'Save Onboarding Config'),
                  ),
                ],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _vpaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Merchant UPI VPA',
                        prefixIcon: Icon(Icons.qr_code_2_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _gstCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Default GST Rate (%)',
                              prefixIcon: Icon(Icons.percent_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _slaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Loan Review SLA (Days)',
                              prefixIcon: Icon(Icons.schedule_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _supportPhoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Partner Desk Support Phone',
                              prefixIcon: Icon(Icons.phone_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _supportEmailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Partner Desk Support Email',
                              prefixIcon: Icon(Icons.mail_outline_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              final summaryCard = PlatformSectionCard(
                title: 'Program Configuration Health',
                subtitle: 'Live settings applied across onboarding & portal emails',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _kvInfoRow('Active Config Keys', '${_settingsRows.length}'),
                    _kvInfoRow('Settlement VPA', _vpaCtrl.text.trim()),
                    _kvInfoRow('Partner Support Email', _supportEmailCtrl.text.trim()),
                    _kvInfoRow('Partner Support Phone', _supportPhoneCtrl.text.trim()),
                    _kvInfoRow('GST Tax Rate', '${_gstCtrl.text.trim()}%'),
                    _kvInfoRow('Loan SLA Target', '${_slaCtrl.text.trim()} day(s)'),
                  ],
                ),
              );

              if (!wide) {
                return Column(
                  children: [
                    formCard,
                    const SizedBox(height: 14),
                    summaryCard,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: formCard),
                  const SizedBox(width: 14),
                  Expanded(flex: 4, child: summaryCard),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 360,
            child: CommonGrid<Map<String, dynamic>>(
              title: 'All Stored Partner Configuration Keys (${_settingsRows.length})',
              items: _settingsRows,
              itemKey: (r) => '${r['config_key']}',
              onRefresh: _loadAll,
              searchHint: 'Search config key, description, JSON...',
              searchMatcher: (r) => '${r['config_key']} ${r['description']} ${jsonEncode(r['config_value'])}',
              columns: [
                CommonGridColumn(
                  label: 'Configuration Key',
                  width: 240,
                  compare: (a, b) => '${a['config_key'] ?? ''}'.compareTo('${b['config_key'] ?? ''}'),
                  cellBuilder: (r) {
                    final key = '${r['config_key'] ?? ''}';
                    final isCore = _protectedConfigKeys.contains(key);
                    return Row(
                      children: [
                        Icon(isCore ? Icons.lock_outline_rounded : Icons.tune_rounded,
                            size: 15, color: isCore ? cs.primary : cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            key,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                CommonGridColumn(
                  label: 'Description',
                  width: 240,
                  cellBuilder: (r) => Text(
                    '${r['description'] ?? 'Partner configuration object'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                CommonGridColumn(
                  label: 'JSON Value',
                  width: 310,
                  cellBuilder: (r) => Text(
                    jsonEncode(r['config_value']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
                CommonGridColumn(
                  label: 'Actions',
                  width: 205,
                  resizable: false,
                  cellBuilder: (r) {
                    final key = '${r['config_key'] ?? ''}';
                    final isCore = _protectedConfigKeys.contains(key);
                    return Wrap(
                      spacing: 6,
                      children: [
                        if (_canUpdatePartner)
                          _miniActionButton(
                            label: 'Edit JSON',
                            icon: Icons.data_object_rounded,
                            onPressed: () => _openJsonSettingDialog(r),
                          ),
                        if (!isCore && _canDeletePartner)
                          _miniActionButton(
                            label: 'Delete',
                            icon: Icons.delete_outline_rounded,
                            color: Colors.red,
                            onPressed: () => _deleteConfigKey(key),
                          ),
                      ],
                    );
                  },
                ),
              ],
              mobileCardBuilder: (ctx, r) {
                final key = '${r['config_key'] ?? ''}';
                final isCore = _protectedConfigKeys.contains(key);
                return PlatformSectionCard(
                  title: key,
                  subtitle: '${r['description'] ?? ''}\n${jsonEncode(r['config_value'])}',
                  trailing: [
                    if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Edit JSON',
                        icon: Icons.data_object_rounded,
                        onPressed: () => _openJsonSettingDialog(r),
                      ),
                    if (!isCore && _canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteConfigKey(key),
                      ),
                  ],
                  child: const SizedBox.shrink(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: Colors.grey))),
          Flexible(
            child: Text(
              value.isEmpty ? '-' : value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteConfigKey(String configKey) async {
    await _confirmAndDelete(
      title: 'Delete Configuration Key',
      message: 'Delete partner configuration "$configKey"?',
      endpoint: '/v1/admin/partners/settings/$configKey',
      successMessage: 'Deleted config key $configKey.',
    );
  }

  Future<void> _confirmAndDelete({
    required String title,
    required String message,
    required String endpoint,
    required String successMessage,
    bool showForceOption = false,
    String forceLabel = 'Force delete (unlink references)',
    String forceQueryParam = 'force',
  }) async {
    bool force = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (showForceOption) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: force,
                  onChanged: (v) => setDlgState(() => force = v == true),
                  title: Text(forceLabel, style: const TextStyle(fontSize: 13)),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      final sep = endpoint.contains('?') ? '&' : '?';
      final url = showForceOption ? '$endpoint$sep$forceQueryParam=$force' : endpoint;
      await ApiService().delete(url);
      if (!mounted) return;
      showMasterToast(context, successMessage);
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openAppUpsertDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ApplicationUpsertDialog(
        existing: existing,
        plans: _plans,
        zones: _zones,
      ),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/applications/${existing['id']}', payload);
        if (!mounted) return;
        showMasterToast(context, 'Partner application updated.');
      } else {
        await ApiService().post('/v1/admin/partners/applications', payload);
        if (!mounted) return;
        showMasterToast(context, 'Partner application created.');
      }
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteApplication(Map<String, dynamic> app) async {
    final hasPartner = '${app['partner_id'] ?? ''}'.isNotEmpty;
    await _confirmAndDelete(
      title: 'Delete Application ${app['application_code']}',
      message:
          'Permanently delete partner application "${app['applicant_name'] ?? app['application_code']}" and release any reserved territory lock?',
      endpoint: '/v1/admin/partners/applications/${app['id']}',
      successMessage: 'Deleted application ${app['application_code']}.',
      showForceOption: hasPartner,
      forceLabel: 'Also delete linked Partner Organization (for test cleanup)',
      forceQueryParam: 'purge_linked_partner',
    );
  }

  Future<void> _openKycUpsertDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _KycUpsertDialog(existing: existing, apps: _apps),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/kyc/${existing['id']}', payload);
      } else {
        await ApiService().post('/v1/admin/partners/kyc', payload);
      }
      if (!mounted) return;
      showMasterToast(context, 'KYC record saved.');
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteKyc(Map<String, dynamic> kyc) async {
    await _confirmAndDelete(
      title: 'Delete KYC Record',
      message:
          'Delete KYC verification record for "${kyc['application_code'] ?? kyc['applicant_name']}" and reset KYC status to pending?',
      endpoint: '/v1/admin/partners/kyc/${kyc['id']}',
      successMessage: 'Deleted KYC record.',
    );
  }

  Future<void> _openLoanUpsertDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _LoanUpsertDialog(existing: existing, apps: _apps),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/loans/${existing['id']}', payload);
      } else {
        await ApiService().post('/v1/admin/partners/loans', payload);
      }
      if (!mounted) return;
      showMasterToast(context, 'Loan application saved.');
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteLoan(Map<String, dynamic> loan) async {
    await _confirmAndDelete(
      title: 'Delete Loan ${loan['loan_reference']}',
      message:
          'Delete loan application "${loan['loan_reference']}" for "${loan['applicant_name']}"?',
      endpoint: '/v1/admin/partners/loans/${loan['id']}',
      successMessage: 'Deleted loan ${loan['loan_reference']}.',
    );
  }

  Future<void> _deleteZone(Map<String, dynamic> zone) async {
    await _confirmAndDelete(
      title: 'Delete Zone ${zone['zone_code']}',
      message: 'Delete territory zone "${zone['zone_name']} (${zone['zone_code']})"?',
      endpoint: '/v1/admin/partners/zones/${zone['id']}',
      successMessage: 'Deleted zone ${zone['zone_code']}.',
      showForceOption: true,
      forceLabel: 'Force delete even if assigned to a partner',
    );
  }

  Future<void> _openOutboxUpsertDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _OutboxUpsertDialog(existing: existing),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/provisioning-outbox/${existing['id']}', payload);
      } else {
        await ApiService().post('/v1/admin/partners/provisioning-outbox', payload);
      }
      if (!mounted) return;
      showMasterToast(context, 'Provisioning outbox item saved.');
      await _reloadOutbox();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteOutbox(Map<String, dynamic> item) async {
    await _confirmAndDelete(
      title: 'Delete Outbox Task',
      message: 'Delete provisioning outbox task "${item['task_type']}"?',
      endpoint: '/v1/admin/partners/provisioning-outbox/${item['id']}',
      successMessage: 'Deleted outbox task.',
    );
  }

  Future<void> _openAuditUpsertDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AuditLogUpsertDialog(existing: existing, apps: _apps),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/audit-logs/${existing['id']}', payload);
      } else {
        await ApiService().post('/v1/admin/partners/audit-logs', payload);
      }
      if (!mounted) return;
      showMasterToast(context, 'Audit entry saved.');
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteAuditLog(Map<String, dynamic> log) async {
    await _confirmAndDelete(
      title: 'Delete Audit Log Entry',
      message: 'Delete audit entry "${log['previous_status']} → ${log['new_status']}" for ${log['application_code']}?',
      endpoint: '/v1/admin/partners/audit-logs/${log['id']}',
      successMessage: 'Deleted audit log entry.',
    );
  }

  Future<void> _openJsonSettingDialog(Map<String, dynamic> row) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _JsonSettingDialog(row: row),
    );
    if (res == null) return;
    try {
      await ApiService().put(
        '/v1/admin/partners/settings/${row['config_key']}',
        res,
      );
      if (!mounted) return;
      showMasterToast(context, 'Updated ${row['config_key']}.');
      await _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 9 — Audit Logs & Authenticated CSV Reports Export
  // -------------------------------------------------------------------------
  Widget _buildAuditReportsTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionBanner('audit', _loadAll),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Immutable Partner Lifecycle Audit & Export (${_auditLogs.length})',
            items: _auditLogs,
            loading: _loading && !_hasLoadedOnce,
            itemKey: (log) => '${log['id'] ?? '${log['application_code']}_${log['created_at']}'}',
            onRefresh: _loadAll,
            searchHint: 'Filter by app code, actor, transition, reason...',
            searchMatcher: (log) =>
                '${log['application_code']} ${log['actor_email']} ${log['actor_role']} ${log['previous_status']} ${log['new_status']} ${log['reason']}',
            extraCommandActions: [
              if (_canCreatePartner)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openAuditUpsertDialog(),
                  icon: Icons.add_rounded,
                  label: 'Add Audit Entry',
                ),
              ElevatedButton.icon(
                onPressed: _exportingCsv
                    ? null
                    : () async {
                        setState(() => _exportingCsv = true);
                        try {
                          final csv = await ApiService()
                              .getString('/v1/admin/partners/reports/export');
                          await getDownloadHelper().downloadBytes(
                            utf8.encode(csv),
                            'partner_applications_report.csv',
                          );
                          if (!mounted) return;
                          showMasterToast(context, 'Partner applications CSV downloaded.');
                        } catch (e) {
                          if (mounted) showMasterToast(context, e.toString(), isError: true);
                        } finally {
                          if (mounted) setState(() => _exportingCsv = false);
                        }
                      },
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(_exportingCsv ? 'Downloading CSV...' : 'Download Applications CSV'),
              ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Application',
                width: 175,
                compare: (a, b) => '${a['application_code'] ?? ''}'.compareTo('${b['application_code'] ?? ''}'),
                cellBuilder: (log) => Text('${log['application_code'] ?? '-'}',
                    style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              CommonGridColumn(
                label: 'Transition',
                width: 245,
                cellBuilder: (log) => Text(
                  '${log['previous_status'] ?? 'INIT'} → ${log['new_status'] ?? '-'}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
              CommonGridColumn(
                label: 'Actor & Role',
                width: 225,
                compare: (a, b) => '${a['actor_email'] ?? ''}'.compareTo('${b['actor_email'] ?? ''}'),
                cellBuilder: (log) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${log['actor_email'] ?? 'System'}',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    Text('${log['actor_role'] ?? '-'}',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Reason / Audit Note',
                width: 290,
                cellBuilder: (log) => Text(
                  '${log['reason'] ?? '-'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              CommonGridColumn(
                label: 'Timestamp',
                width: 195,
                compare: (a, b) => '${a['created_at'] ?? ''}'.compareTo('${b['created_at'] ?? ''}'),
                cellBuilder: (log) => Text('${log['created_at'] ?? '-'}',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 185,
                resizable: false,
                cellBuilder: (log) => Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_canUpdatePartner)
                      _miniActionButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        onPressed: () => _openAuditUpsertDialog(existing: log),
                      ),
                    if (_canDeletePartner)
                      _miniActionButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        color: Colors.red,
                        onPressed: () => _deleteAuditLog(log),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, log) => PlatformSectionCard(
              title: '${log['application_code']} • ${log['previous_status'] ?? 'INIT'} → ${log['new_status']}',
              subtitle: '${log['actor_email']} (${log['actor_role']}) • ${log['reason']}',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${log['created_at'] ?? '-'}', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                  Wrap(
                    spacing: 6,
                    children: [
                      if (_canUpdatePartner)
                        _miniActionButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: () => _openAuditUpsertDialog(existing: log),
                        ),
                      if (_canDeletePartner)
                        _miniActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: () => _deleteAuditLog(log),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// Self-contained Dialog Widgets (each safely disposes its own controllers)
// ===========================================================================

class _ApplicationDetailDialog extends StatefulWidget {
  final String appId;
  const _ApplicationDetailDialog({required this.appId});

  @override
  State<_ApplicationDetailDialog> createState() =>
      _ApplicationDetailDialogState();
}

class _ApplicationDetailDialogState extends State<_ApplicationDetailDialog> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _bundle = {};
  String? _busyDocId;

  Future<void> _handleDocumentAction(Map<String, dynamic> doc, {required bool download}) async {
    final docId = '${doc['id'] ?? ''}'.trim();
    if (docId.isEmpty) {
      if (mounted) showPlatformToast(context, 'Document identifier missing.', isError: true);
      return;
    }
    final fileName = ('${doc['file_name'] ?? ''}'.trim().isNotEmpty)
        ? '${doc['file_name']}'.trim()
        : '${doc['document_type'] ?? 'document'}.bin';
    setState(() => _busyDocId = docId);
    try {
      final uri = Uri.parse(
        '${AppConfig.apiBaseUrl}/v1/admin/partners/applications/${widget.appId}/documents/$docId/download?download=${download ? 1 : 0}',
      );
      final headers = await ApiService().getAuthHeaders();
      final resp = await http.get(uri, headers: headers);
      if (resp.statusCode != 200) {
        String errMsg = 'Unable to open document (${resp.statusCode}).';
        try {
          final parsed = jsonDecode(resp.body);
          if (parsed is Map && parsed['detail'] != null) {
            errMsg = parsed['detail'].toString();
          }
        } catch (_) {}
        if (mounted) showPlatformToast(context, errMsg, isError: true);
        return;
      }

      final lowerName = fileName.toLowerCase();
      final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
      final isImage = contentType.startsWith('image/') ||
          lowerName.endsWith('.png') ||
          lowerName.endsWith('.jpg') ||
          lowerName.endsWith('.jpeg') ||
          lowerName.endsWith('.webp');

      if (!download && isImage && mounted) {
        await showDialog<void>(
          context: context,
          builder: (dCtx) => AlertDialog(
            title: Text(fileName, overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 640,
              height: 440,
              child: InteractiveViewer(
                child: Image.memory(resp.bodyBytes, fit: BoxFit.contain),
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  await getDownloadHelper().downloadBytes(resp.bodyBytes, fileName);
                },
                icon: const Icon(Icons.download_rounded, size: 17),
                label: const Text('Download'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dCtx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        return;
      }

      if (!download) {
        final resolvedMime = contentType.isNotEmpty
            ? contentType
            : (lowerName.endsWith('.pdf') ? 'application/pdf' : 'application/octet-stream');
        await getDownloadHelper().openBytesInNewTab(resp.bodyBytes, fileName, mimeType: resolvedMime);
        if (mounted) {
          showPlatformToast(context, 'Opened $fileName in new tab');
        }
        return;
      }

      await getDownloadHelper().downloadBytes(resp.bodyBytes, fileName);
      if (mounted) {
        showPlatformToast(context, 'Downloaded $fileName');
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Failed to open document: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busyDocId = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/applications/${widget.appId}',
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _bundle = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = (_bundle['application'] as Map?)?.cast<String, dynamic>() ?? {};
    final kyc = (_bundle['kyc'] as Map?)?.cast<String, dynamic>() ?? {};
    final loan = (_bundle['loan'] as Map?)?.cast<String, dynamic>() ?? {};
    final docs = (_bundle['documents'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final history = (_bundle['history'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    return AlertDialog(
      title: Text('Application ${app['application_code'] ?? widget.appId}'),
      content: SizedBox(
        width: 620,
        height: 460,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : (_error != null
                ? Center(child: Text(_error!))
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _kv('Status', '${app['status'] ?? ''}'),
                        _kv('Applicant',
                            '${app['legal_business_name'] ?? app['full_name'] ?? ''} (${app['registration_type'] ?? ''})'),
                        _kv('Email / Phone',
                            '${app['email'] ?? ''} / ${app['phone'] ?? ''}'),
                        _kv('Location',
                            '${app['address'] ?? ''}, ${app['city'] ?? ''} ${app['state'] ?? ''} ${app['pincode'] ?? ''} (${app['country'] ?? 'India'})'),
                        _kv('Plan / Zone',
                            '${app['plan_code'] ?? 'None'} • ${app['zone_summary'] ?? 'None'}'),
                        _kv('Funding / Payable',
                            '${app['funding_type'] ?? ''} • ${PartnerOnboardingSession.formatInr((app['total_payable'] as num?) ?? 0)}'),
                        if (kyc.isNotEmpty) ...[
                          const Divider(height: 20),
                          const Text('KYC Snapshot',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          _kv('KYC Status', '${kyc['verification_status'] ?? ''}'),
                          _kv('PAN / Aadhaar',
                              '${kyc['pan_masked'] ?? ''} / XXXX-${kyc['aadhaar_last4'] ?? '****'}'),
                          if ('${kyc['gstin'] ?? ''}'.isNotEmpty)
                            _kv('GSTIN', '${kyc['gstin']}'),
                        ],
                        if (loan.isNotEmpty) ...[
                          const Divider(height: 20),
                          const Text('Loan Application',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          _kv('Loan Ref', '${loan['loan_reference'] ?? ''}'),
                          _kv('Status / Amount',
                              '${loan['status'] ?? ''} • ${PartnerOnboardingSession.formatInr((loan['requested_financing_amount'] as num?) ?? 0)}'),
                        ],
                        const Divider(height: 20),
                        Text('Uploaded Documents (${docs.length})',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        if (docs.isEmpty)
                          const Text('No documents uploaded.')
                        else
                          for (final d in docs)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              onTap: _busyDocId == '${d['id']}'
                                  ? null
                                  : () => _handleDocumentAction(d, download: false),
                              leading: const Icon(Icons.description_outlined, size: 18),
                              title: Text(
                                '${d['document_type'] ?? d['file_name'] ?? 'Document'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              subtitle: Text('${d['file_name'] ?? ''} • ${d['verification_status'] ?? ''}'),
                              trailing: _busyDocId == '${d['id']}'
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Wrap(
                                      spacing: 4,
                                      children: [
                                        IconButton(
                                          tooltip: 'View / Open Document',
                                          icon: const Icon(Icons.visibility_outlined, size: 18),
                                          onPressed: () => _handleDocumentAction(d, download: false),
                                        ),
                                        IconButton(
                                          tooltip: 'Download Document',
                                          icon: const Icon(Icons.download_rounded, size: 18),
                                          onPressed: () => _handleDocumentAction(d, download: true),
                                        ),
                                      ],
                                    ),
                            ),
                        const Divider(height: 20),
                        Text('Audit Timeline (${history.length})',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        for (final h in history.take(15))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '• ${h['previous_status'] ?? 'INIT'} → ${h['new_status']} (${h['actor_email'] ?? ''}) — ${h['reason'] ?? ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  )),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 140,
              child: Text('$k:',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

class _ApplicationReviewDialog extends StatefulWidget {
  final Map<String, dynamic> app;
  const _ApplicationReviewDialog({required this.app});

  @override
  State<_ApplicationReviewDialog> createState() =>
      _ApplicationReviewDialogState();
}

class _ApplicationReviewDialogState extends State<_ApplicationReviewDialog> {
  late final TextEditingController _commentCtrl;
  late final TextEditingController _notesCtrl;
  final _missingCtrl = TextEditingController();
  final _reviewerIdCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _commentCtrl = TextEditingController(
        text: '${widget.app['public_review_comment'] ?? ''}');
    _notesCtrl =
        TextEditingController(text: '${widget.app['internal_notes'] ?? ''}');
    _reviewerIdCtrl.text = '${widget.app['assigned_reviewer_id'] ?? ''}';
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _notesCtrl.dispose();
    _missingCtrl.dispose();
    _reviewerIdCtrl.dispose();
    super.dispose();
  }

  void _submit(String action) {
    Navigator.pop(context, {
      'action': action,
      'public_comment': _commentCtrl.text,
      'internal_notes': _notesCtrl.text,
      'missing': _missingCtrl.text,
      'reviewer_id': _reviewerIdCtrl.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Review ${widget.app['application_code']}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _commentCtrl,
                decoration: const InputDecoration(
                    labelText: 'Public Comment (Visible to Applicant)',
                    border: OutlineInputBorder()),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                    labelText: 'Internal Reviewer Notes (Admin Only)',
                    border: OutlineInputBorder()),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _missingCtrl,
                decoration: const InputDecoration(
                    labelText:
                        'Missing Info / Document Request (for Request Info)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _reviewerIdCtrl,
                decoration: const InputDecoration(
                    labelText: 'Reviewer User UUID (optional, for Assign Reviewer)',
                    border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Close')),
        TextButton(
          onPressed: () => _submit('add_note'),
          child: const Text('Save Note'),
        ),
        if (_reviewerIdCtrl.text.trim().isNotEmpty)
          TextButton(
            onPressed: () => _submit('assign_reviewer'),
            child: const Text('Assign Reviewer'),
          ),
        TextButton(
          onPressed: () => _submit('request_info'),
          child: const Text('Request Info'),
        ),
        TextButton(
          onPressed: () => _submit('reject'),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('Reject'),
        ),
        ElevatedButton(
          onPressed: () => _submit('approve'),
          child: const Text('Approve'),
        ),
      ],
    );
  }
}

class _KycDecisionDialog extends StatefulWidget {
  final Map<String, dynamic> kyc;
  const _KycDecisionDialog({required this.kyc});

  @override
  State<_KycDecisionDialog> createState() => _KycDecisionDialogState();
}

class _KycDecisionDialogState extends State<_KycDecisionDialog> {
  final _pubCtrl = TextEditingController();
  final _revCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _pubCtrl.text = '${widget.kyc['public_notes'] ?? ''}';
  }

  @override
  void dispose() {
    _pubCtrl.dispose();
    _revCtrl.dispose();
    super.dispose();
  }

  void _done(String action) {
    Navigator.pop(context, {
      'action': action,
      'public_notes': _pubCtrl.text,
      'reviewer_notes': _revCtrl.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('KYC Decision: ${widget.kyc['application_code']}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _pubCtrl,
              decoration: const InputDecoration(
                  labelText: 'Public Notes (Visible to Applicant)',
                  border: OutlineInputBorder()),
              maxLines: 2,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _revCtrl,
              decoration: const InputDecoration(
                  labelText: 'Internal Reviewer Notes',
                  border: OutlineInputBorder()),
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => _done('mark_pending'),
            child: const Text('Mark Pending')),
        TextButton(
            onPressed: () => _done('request_document'),
            child: const Text('Request Doc')),
        TextButton(
            onPressed: () => _done('reject'),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Reject')),
        ElevatedButton(
            onPressed: () => _done('approve'), child: const Text('Approve')),
      ],
    );
  }
}

class _LoanDecisionDialog extends StatefulWidget {
  final Map<String, dynamic> loan;
  final String initialAction;
  const _LoanDecisionDialog({
    required this.loan,
    this.initialAction = 'under_review',
  });

  @override
  State<_LoanDecisionDialog> createState() => _LoanDecisionDialogState();
}

class _LoanDecisionDialogState extends State<_LoanDecisionDialog> {
  late String _action;
  late final TextEditingController _pubCtrl;
  late final TextEditingController _intCtrl;
  late final TextEditingController _revIdCtrl;

  @override
  void initState() {
    super.initState();
    _action = widget.initialAction;
    _pubCtrl = TextEditingController(
        text: '${widget.loan['public_comments'] ?? ''}');
    _intCtrl = TextEditingController(
        text: '${widget.loan['internal_comments'] ?? ''}');
    _revIdCtrl = TextEditingController(
        text: '${widget.loan['assigned_finance_reviewer_id'] ?? ''}');
  }

  @override
  void dispose() {
    _pubCtrl.dispose();
    _intCtrl.dispose();
    _revIdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Loan Decision: ${widget.loan['loan_reference']}'),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _action,
                decoration: const InputDecoration(labelText: 'Decision Action'),
                items: const [
                  DropdownMenuItem(
                      value: 'under_review', child: Text('Mark Under Review')),
                  DropdownMenuItem(
                      value: 'request_documents',
                      child: Text('Request Documents')),
                  DropdownMenuItem(
                      value: 'approve', child: Text('Approve Loan & Activate')),
                  DropdownMenuItem(value: 'reject', child: Text('Reject Loan')),
                  DropdownMenuItem(
                      value: 'assign_reviewer',
                      child: Text('Assign Finance Reviewer')),
                ],
                onChanged: (v) => setState(() => _action = v ?? 'under_review'),
              ),
              const SizedBox(height: 10),
              if (_action == 'assign_reviewer') ...[
                TextField(
                  controller: _revIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Finance Reviewer UUID *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _pubCtrl,
                decoration: const InputDecoration(
                  labelText: 'Public Comment / Document Request',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _intCtrl,
                decoration: const InputDecoration(
                  labelText: 'Internal Finance Notes',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, {
            'action': _action,
            'public_comment': _pubCtrl.text,
            'internal_comment': _intCtrl.text,
            'finance_reviewer_id': _revIdCtrl.text,
          }),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

class _ZoneUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _ZoneUpsertDialog({this.existing});

  @override
  State<_ZoneUpsertDialog> createState() => _ZoneUpsertDialogState();
}

class _ZoneUpsertDialogState extends State<_ZoneUpsertDialog> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _countryCtrl;
  late final TextEditingController _stateCtrl;
  late final TextEditingController _distCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _pinCtrl;
  late final TextEditingController _radiusCtrl;
  late final TextEditingController _surCtrl;
  late final TextEditingController _restrictionsCtrl;
  late final TextEditingController _reasonCtrl;
  late String _zType;
  late String _avail;
  late bool _isExclusive;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _codeCtrl = TextEditingController(text: '${e?['zone_code'] ?? ''}');
    _nameCtrl = TextEditingController(text: '${e?['zone_name'] ?? ''}');
    _countryCtrl = TextEditingController(text: '${e?['country'] ?? 'India'}');
    _stateCtrl = TextEditingController(text: '${e?['state'] ?? ''}');
    _distCtrl = TextEditingController(text: '${e?['district'] ?? ''}');
    _cityCtrl = TextEditingController(text: '${e?['city'] ?? ''}');
    _pinCtrl = TextEditingController(text: '${e?['pincode'] ?? ''}');
    _radiusCtrl =
        TextEditingController(text: '${e?['coverage_radius_km'] ?? 50}');
    _surCtrl = TextEditingController(text: '${e?['zone_surcharge'] ?? 0}');
    _restrictionsCtrl =
        TextEditingController(text: '${e?['restrictions'] ?? ''}');
    _reasonCtrl = TextEditingController();
    _zType = '${e?['zone_type'] ?? 'domestic'}';
    _avail = '${e?['availability_status'] ?? 'available'}';
    _isExclusive = e?['is_exclusive'] != false;
    _isActive = e?['is_active'] != false;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _countryCtrl.dispose();
    _stateCtrl.dispose();
    _distCtrl.dispose();
    _cityCtrl.dispose();
    _pinCtrl.dispose();
    _radiusCtrl.dispose();
    _surCtrl.dispose();
    _restrictionsCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  List<DropdownMenuItem<String>> _safeOptions(
    String lookupKey,
    List<DropdownMenuItem<String>> fallback,
    String currentVal,
  ) {
    final opts = SystemLookupService.instance
        .cachedOptions(lookupKey, platformMode: true);
    final items = opts.isNotEmpty
        ? opts.map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))).toList()
        : List<DropdownMenuItem<String>>.from(fallback);
    if (!items.any((i) => i.value == currentVal)) {
      items.add(DropdownMenuItem(value: currentVal, child: Text(currentVal)));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Create Zone' : 'Edit Zone'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _codeCtrl,
                enabled: widget.existing == null,
                decoration: const InputDecoration(labelText: 'Zone Code *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Zone Name *'),
              ),
              const SizedBox(height: 8),
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _zType,
                decoration: const InputDecoration(labelText: 'Zone Type'),
                items: _safeOptions(
                  'PARTNER_ZONE_TYPE',
                  const [
                    DropdownMenuItem(value: 'domestic', child: Text('Domestic')),
                    DropdownMenuItem(
                        value: 'international', child: Text('International')),
                  ],
                  _zType,
                ),
                onChanged: (v) => setState(() => _zType = v ?? 'domestic'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _countryCtrl,
                decoration: const InputDecoration(labelText: 'Country'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _stateCtrl,
                      decoration: const InputDecoration(labelText: 'State / Region'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _distCtrl,
                      decoration: const InputDecoration(labelText: 'District'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cityCtrl,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _pinCtrl,
                      decoration: const InputDecoration(labelText: 'Pincode'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _radiusCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Radius (km)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _surCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Surcharge INR'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _avail,
                decoration: const InputDecoration(labelText: 'Availability'),
                items: _safeOptions(
                  'PARTNER_ZONE_AVAILABILITY',
                  const [
                    DropdownMenuItem(value: 'available', child: Text('Available')),
                    DropdownMenuItem(value: 'reserved', child: Text('Reserved')),
                    DropdownMenuItem(value: 'assigned', child: Text('Assigned')),
                    DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
                  ],
                  _avail,
                ),
                onChanged: (v) => setState(() => _avail = v ?? 'available'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _restrictionsCtrl,
                decoration: const InputDecoration(labelText: 'Restrictions / Notes'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                    labelText: 'Audit / Override Reason'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Exclusive Territory'),
                value: _isExclusive,
                onChanged: (v) => setState(() => _isExclusive = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (_codeCtrl.text.trim().isEmpty ||
                _nameCtrl.text.trim().isEmpty) {
              return;
            }
            Navigator.pop(context, {
              if (widget.existing?['id'] != null)
                'zone_id': '${widget.existing!['id']}',
              if (widget.existing?['assigned_partner_id'] != null)
                'assigned_partner_id': '${widget.existing!['assigned_partner_id']}',
              'zone_code': _codeCtrl.text.trim(),
              'zone_name': _nameCtrl.text.trim(),
              'zone_type': _zType,
              'country': _countryCtrl.text.trim(),
              'state': _stateCtrl.text.trim(),
              'district': _distCtrl.text.trim(),
              'city': _cityCtrl.text.trim(),
              'pincode': _pinCtrl.text.trim(),
              'coverage_radius_km':
                  int.tryParse(_radiusCtrl.text.trim()) ?? 50,
              'is_exclusive': _isExclusive,
              'is_active': _isActive,
              'availability_status': _avail,
              'zone_surcharge': double.tryParse(_surCtrl.text.trim()) ?? 0.0,
              'restrictions': _restrictionsCtrl.text.trim(),
              if (_reasonCtrl.text.trim().isNotEmpty)
                'override_reason': _reasonCtrl.text.trim(),
            });
          },
          child: const Text('Save Zone'),
        ),
      ],
    );
  }
}

class _JsonSettingDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  const _JsonSettingDialog({required this.row});

  @override
  State<_JsonSettingDialog> createState() => _JsonSettingDialogState();
}

class _JsonSettingDialogState extends State<_JsonSettingDialog> {
  late final TextEditingController _jsonCtrl;
  String? _parseError;

  @override
  void initState() {
    super.initState();
    _jsonCtrl = TextEditingController(
      text: const JsonEncoder.withIndent('  ')
          .convert(widget.row['config_value'] ?? {}),
    );
  }

  @override
  void dispose() {
    _jsonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${widget.row['config_key']}'),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _jsonCtrl,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            if (_parseError != null) ...[
              const SizedBox(height: 8),
              Text(_parseError!,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            try {
              final decoded = jsonDecode(_jsonCtrl.text);
              if (decoded is! Map) {
                setState(() => _parseError = 'Config value must be a JSON object.');
                return;
              }
              Navigator.pop(context, Map<String, dynamic>.from(decoded));
            } catch (e) {
              setState(() => _parseError = 'Invalid JSON: $e');
            }
          },
          child: const Text('Save JSON'),
        ),
      ],
    );
  }
}

List<DropdownMenuItem<String>> _ensureOptionItems(
  List<DropdownMenuItem<String>> base,
  String currentValue,
) {
  final list = List<DropdownMenuItem<String>>.from(base);
  if (currentValue.isNotEmpty && !list.any((i) => i.value == currentValue)) {
    list.add(DropdownMenuItem(value: currentValue, child: Text(currentValue)));
  }
  return list;
}

List<DropdownMenuItem<String>> _appPickerItems(List<Map<String, dynamic>> apps) {
  final seen = <String>{};
  final out = <DropdownMenuItem<String>>[];
  for (final a in apps) {
    final id = '${a['id'] ?? ''}'.trim();
    if (id.isEmpty || seen.contains(id)) continue;
    seen.add(id);
    final label = '${a['application_code'] ?? id} • ${a['applicant_name'] ?? a['email'] ?? ''}';
    out.add(DropdownMenuItem(value: id, child: Text(label, overflow: TextOverflow.ellipsis)));
  }
  return out;
}

class _ApplicationUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> plans;
  final List<Map<String, dynamic>> zones;
  const _ApplicationUpsertDialog({
    this.existing,
    required this.plans,
    required this.zones,
  });

  @override
  State<_ApplicationUpsertDialog> createState() =>
      _ApplicationUpsertDialogState();
}

class _ApplicationUpsertDialogState extends State<_ApplicationUpsertDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _bizCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _stateCtrl;
  late final TextEditingController _countryCtrl;
  late final TextEditingController _pinCtrl;
  late final TextEditingController _zoneSummaryCtrl;
  late final TextEditingController _payableCtrl;
  late final TextEditingController _notesCtrl;
  late String _regType;
  late String _fundingType;
  late String _planCode;
  late String _status;
  late String _kycStatus;
  late bool _emailVerified;
  late bool _phoneVerified;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _regType = '${e?['registration_type'] ?? 'individual'}'.toLowerCase() == 'business'
        ? 'business'
        : 'individual';
    _fundingType = '${e?['funding_type'] ?? 'self_funded'}'.toLowerCase() == 'loan'
        ? 'loan'
        : 'self_funded';
    _planCode = '${e?['plan_code'] ?? (widget.plans.isNotEmpty ? (widget.plans.first['code'] ?? '') : '')}';
    _status = '${e?['status'] ?? 'DRAFT'}'.toUpperCase();
    _kycStatus = '${e?['kyc_status'] ?? 'pending'}'.toLowerCase();
    _emailVerified = e?['email_verified'] == true;
    _phoneVerified = e?['phone_verified'] == true;

    final fallbackName = '${e?['applicant_name'] ?? ''}';
    _nameCtrl = TextEditingController(
        text: '${e?['full_name'] ?? (_regType == 'individual' ? fallbackName : '')}');
    _bizCtrl = TextEditingController(
        text: '${e?['legal_business_name'] ?? (_regType == 'business' ? fallbackName : '')}');
    _emailCtrl = TextEditingController(text: '${e?['email'] ?? ''}');
    _phoneCtrl = TextEditingController(text: '${e?['phone'] ?? ''}');
    _addressCtrl = TextEditingController(text: '${e?['address'] ?? ''}');
    _cityCtrl = TextEditingController(text: '${e?['city'] ?? ''}');
    _stateCtrl = TextEditingController(text: '${e?['state'] ?? ''}');
    _countryCtrl = TextEditingController(text: '${e?['country'] ?? 'India'}');
    _pinCtrl = TextEditingController(text: '${e?['pincode'] ?? ''}');
    _zoneSummaryCtrl = TextEditingController(text: '${e?['zone_summary'] ?? ''}');
    _payableCtrl = TextEditingController(text: '${e?['total_payable'] ?? ''}');
    _notesCtrl = TextEditingController(text: '${e?['internal_notes'] ?? ''}');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bizCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _countryCtrl.dispose();
    _pinCtrl.dispose();
    _zoneSummaryCtrl.dispose();
    _payableCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final planItems = _ensureOptionItems(
      [
        const DropdownMenuItem(value: '', child: Text('Unassigned / None')),
        ...widget.plans.map((p) => DropdownMenuItem(
              value: '${p['code'] ?? ''}',
              child: Text('${p['name'] ?? p['code']} (${p['code']})'),
            )),
      ],
      _planCode,
    );
    final statusItems = _ensureOptionItems(const [
      DropdownMenuItem(value: 'DRAFT', child: Text('DRAFT')),
      DropdownMenuItem(value: 'KYC_PENDING', child: Text('KYC_PENDING')),
      DropdownMenuItem(value: 'KYC_UNDER_REVIEW', child: Text('KYC_UNDER_REVIEW')),
      DropdownMenuItem(value: 'PAYMENT_PENDING', child: Text('PAYMENT_PENDING')),
      DropdownMenuItem(value: 'PAYMENT_VERIFICATION_PENDING', child: Text('PAYMENT_VERIFICATION_PENDING')),
      DropdownMenuItem(value: 'LOAN_SUBMITTED', child: Text('LOAN_SUBMITTED')),
      DropdownMenuItem(value: 'LOAN_APPROVED', child: Text('LOAN_APPROVED')),
      DropdownMenuItem(value: 'PARTNER_ACTIVATION_PENDING', child: Text('PARTNER_ACTIVATION_PENDING')),
      DropdownMenuItem(value: 'ACTIVE', child: Text('ACTIVE')),
      DropdownMenuItem(value: 'SUSPENDED', child: Text('SUSPENDED')),
      DropdownMenuItem(value: 'CANCELLED', child: Text('CANCELLED')),
    ], _status);

    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Create Partner Application'
          : 'Edit ${widget.existing!['application_code']}'),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      initialValue: _regType,
                      decoration: const InputDecoration(labelText: 'Registration Type'),
                      items: const [
                        DropdownMenuItem(value: 'individual', child: Text('Individual')),
                        DropdownMenuItem(value: 'business', child: Text('Business / Company')),
                      ],
                      onChanged: (v) => setState(() => _regType = v ?? 'individual'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      initialValue: _fundingType,
                      decoration: const InputDecoration(labelText: 'Funding Type'),
                      items: const [
                        DropdownMenuItem(value: 'self_funded', child: Text('Self-Funded')),
                        DropdownMenuItem(value: 'loan', child: Text('Loan / Financing')),
                      ],
                      onChanged: (v) => setState(() => _fundingType = v ?? 'self_funded'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_regType == 'individual')
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Applicant Full Name *'),
                )
              else
                TextField(
                  controller: _bizCtrl,
                  decoration: const InputDecoration(labelText: 'Legal Business Name *'),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email Address *'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _phoneCtrl,
                      decoration: const InputDecoration(labelText: 'Phone Number'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'Complete Address'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cityCtrl,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _stateCtrl,
                      decoration: const InputDecoration(labelText: 'State / Region'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _pinCtrl,
                      decoration: const InputDecoration(labelText: 'Pincode / ZIP'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _countryCtrl,
                      decoration: const InputDecoration(labelText: 'Country'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      initialValue: _planCode,
                      decoration: const InputDecoration(labelText: 'Partner Plan'),
                      items: planItems,
                      onChanged: (v) => setState(() => _planCode = v ?? ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _zoneSummaryCtrl,
                      decoration: const InputDecoration(labelText: 'Territory / Zone Summary'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _payableCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Total Payable (INR)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      initialValue: _status,
                      decoration: const InputDecoration(labelText: 'Application Status'),
                      items: statusItems,
                      onChanged: (v) => setState(() => _status = v ?? 'DRAFT'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      initialValue: _kycStatus,
                      decoration: const InputDecoration(labelText: 'KYC Status'),
                      items: _ensureOptionItems(const [
                        DropdownMenuItem(value: 'pending', child: Text('Pending')),
                        DropdownMenuItem(value: 'under_review', child: Text('Under Review')),
                        DropdownMenuItem(value: 'verified', child: Text('Verified')),
                        DropdownMenuItem(value: 'resubmit_required', child: Text('Resubmit Required')),
                        DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                      ], _kycStatus),
                      onChanged: (v) => setState(() => _kycStatus = v ?? 'pending'),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Email Verified'),
                value: _emailVerified,
                onChanged: (v) => setState(() => _emailVerified = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Phone Verified'),
                value: _phoneVerified,
                onChanged: (v) => setState(() => _phoneVerified = v),
              ),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Internal Notes'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (_emailCtrl.text.trim().isEmpty) return;
            Navigator.pop(context, {
              'registration_type': _regType,
              'full_name': _nameCtrl.text.trim(),
              'legal_business_name': _bizCtrl.text.trim(),
              'email': _emailCtrl.text.trim(),
              'phone': _phoneCtrl.text.trim(),
              'address': _addressCtrl.text.trim(),
              'city': _cityCtrl.text.trim(),
              'state': _stateCtrl.text.trim(),
              'country': _countryCtrl.text.trim(),
              'pincode': _pinCtrl.text.trim(),
              'funding_type': _fundingType,
              'plan_code': _planCode,
              'zone_summary': _zoneSummaryCtrl.text.trim(),
              if (double.tryParse(_payableCtrl.text.trim()) != null)
                'total_payable': double.parse(_payableCtrl.text.trim()),
              'status': _status,
              'kyc_status': _kycStatus,
              'email_verified': _emailVerified,
              'phone_verified': _phoneVerified,
              'internal_notes': _notesCtrl.text.trim(),
            });
          },
          child: const Text('Save Application'),
        ),
      ],
    );
  }
}

class _KycUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> apps;
  const _KycUpsertDialog({this.existing, required this.apps});

  @override
  State<_KycUpsertDialog> createState() => _KycUpsertDialogState();
}

class _KycUpsertDialogState extends State<_KycUpsertDialog> {
  late String _appId;
  late String _status;
  late final TextEditingController _panCtrl;
  late final TextEditingController _aadhaarCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _regCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _appId = '${e?['application_id'] ?? (widget.apps.isNotEmpty ? (widget.apps.first['id'] ?? '') : '')}';
    _status = '${e?['verification_status'] ?? 'pending'}'.toLowerCase();
    _panCtrl = TextEditingController(text: '${e?['pan_masked'] ?? ''}');
    _aadhaarCtrl = TextEditingController(text: '${e?['aadhaar_last4'] ?? ''}');
    _gstinCtrl = TextEditingController(text: '${e?['gstin'] ?? ''}');
    _regCtrl = TextEditingController(text: '${e?['business_reg_number'] ?? ''}');
    _notesCtrl = TextEditingController(text: '${e?['public_notes'] ?? ''}');
  }

  @override
  void dispose() {
    _panCtrl.dispose();
    _aadhaarCtrl.dispose();
    _gstinCtrl.dispose();
    _regCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appItems = _ensureOptionItems(_appPickerItems(widget.apps), _appId);
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add KYC Record' : 'Edit KYC Record'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.existing == null && appItems.isNotEmpty) ...[
                AppSearchableDropdownFormField<String>.fromMenuItems(
                  initialValue: _appId,
                  decoration: const InputDecoration(labelText: 'Application *'),
                  items: appItems,
                  onChanged: (v) => setState(() => _appId = v ?? ''),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _panCtrl,
                decoration: const InputDecoration(labelText: 'PAN / Tax ID (Masked)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aadhaarCtrl,
                decoration: const InputDecoration(labelText: 'Aadhaar Last 4 Digits'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _gstinCtrl,
                decoration: const InputDecoration(labelText: 'GSTIN'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _regCtrl,
                decoration: const InputDecoration(labelText: 'Business Registration Number'),
              ),
              const SizedBox(height: 8),
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Verification Status'),
                items: _ensureOptionItems(const [
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(value: 'under_review', child: Text('Under Review')),
                  DropdownMenuItem(value: 'verified', child: Text('Verified')),
                  DropdownMenuItem(value: 'resubmit_required', child: Text('Resubmit Required')),
                  DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                ], _status),
                onChanged: (v) => setState(() => _status = v ?? 'pending'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Public / Reviewer Notes'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (_appId.isEmpty) return;
            Navigator.pop(context, {
              'application_id': _appId,
              'pan_masked': _panCtrl.text.trim(),
              'aadhaar_last4': _aadhaarCtrl.text.trim(),
              'gstin': _gstinCtrl.text.trim(),
              'business_reg_number': _regCtrl.text.trim(),
              'verification_status': _status,
              'public_notes': _notesCtrl.text.trim(),
            });
          },
          child: const Text('Save KYC'),
        ),
      ],
    );
  }
}

class _LoanUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> apps;
  const _LoanUpsertDialog({this.existing, required this.apps});

  @override
  State<_LoanUpsertDialog> createState() => _LoanUpsertDialogState();
}

class _LoanUpsertDialogState extends State<_LoanUpsertDialog> {
  late String _appId;
  late String _status;
  late final TextEditingController _amtCtrl;
  late final TextEditingController _incomeCtrl;
  late final TextEditingController _budgetCtrl;
  late final TextEditingController _pubCtrl;
  late final TextEditingController _intCtrl;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _appId = '${e?['application_id'] ?? (widget.apps.isNotEmpty ? (widget.apps.first['id'] ?? '') : '')}';
    _status = '${e?['status'] ?? 'SUBMITTED'}'.toUpperCase();
    _amtCtrl = TextEditingController(text: '${e?['requested_financing_amount'] ?? 0}');
    _incomeCtrl = TextEditingController(text: '${e?['annual_income_or_turnover'] ?? ''}');
    _budgetCtrl = TextEditingController(text: '${e?['investment_budget'] ?? ''}');
    _pubCtrl = TextEditingController(text: '${e?['public_comments'] ?? ''}');
    _intCtrl = TextEditingController(text: '${e?['internal_comments'] ?? ''}');
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    _incomeCtrl.dispose();
    _budgetCtrl.dispose();
    _pubCtrl.dispose();
    _intCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appItems = _ensureOptionItems(_appPickerItems(widget.apps), _appId);
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Add Loan Application'
          : 'Edit ${widget.existing!['loan_reference']}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.existing == null && appItems.isNotEmpty) ...[
                AppSearchableDropdownFormField<String>.fromMenuItems(
                  initialValue: _appId,
                  decoration: const InputDecoration(labelText: 'Application *'),
                  items: appItems,
                  onChanged: (v) => setState(() => _appId = v ?? ''),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Requested Financing Amount (INR) *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _incomeCtrl,
                decoration: const InputDecoration(labelText: 'Annual Income / Turnover'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _budgetCtrl,
                decoration: const InputDecoration(labelText: 'Investment Budget'),
              ),
              const SizedBox(height: 8),
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Loan Status'),
                items: _ensureOptionItems(const [
                  DropdownMenuItem(value: 'SUBMITTED', child: Text('SUBMITTED')),
                  DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('UNDER_REVIEW')),
                  DropdownMenuItem(value: 'DOCUMENTS_REQUIRED', child: Text('DOCUMENTS_REQUIRED')),
                  DropdownMenuItem(value: 'APPROVED', child: Text('APPROVED')),
                  DropdownMenuItem(value: 'REJECTED', child: Text('REJECTED')),
                  DropdownMenuItem(value: 'WITHDRAWN', child: Text('WITHDRAWN')),
                ], _status),
                onChanged: (v) => setState(() => _status = v ?? 'SUBMITTED'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pubCtrl,
                decoration: const InputDecoration(labelText: 'Public Comment'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _intCtrl,
                decoration: const InputDecoration(labelText: 'Internal Comment'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (_appId.isEmpty) return;
            Navigator.pop(context, {
              'application_id': _appId,
              'requested_financing_amount': double.tryParse(_amtCtrl.text.trim()) ?? 0.0,
              'annual_income_or_turnover': _incomeCtrl.text.trim(),
              'investment_budget': _budgetCtrl.text.trim(),
              'status': _status,
              'public_comments': _pubCtrl.text.trim(),
              'internal_comments': _intCtrl.text.trim(),
            });
          },
          child: const Text('Save Loan'),
        ),
      ],
    );
  }
}

class _OutboxUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _OutboxUpsertDialog({this.existing});

  @override
  State<_OutboxUpsertDialog> createState() => _OutboxUpsertDialogState();
}

class _OutboxUpsertDialogState extends State<_OutboxUpsertDialog> {
  late final TextEditingController _partnerCtrl;
  late final TextEditingController _appCtrl;
  late final TextEditingController _errCtrl;
  late String _taskType;
  late String _status;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _partnerCtrl = TextEditingController(text: '${e?['partner_id'] ?? ''}');
    _appCtrl = TextEditingController(text: '${e?['application_id'] ?? ''}');
    _errCtrl = TextEditingController(text: '${e?['last_error'] ?? ''}');
    _taskType = '${e?['task_type'] ?? 'welcome_invite'}';
    _status = '${e?['status'] ?? 'pending'}';
  }

  @override
  void dispose() {
    _partnerCtrl.dispose();
    _appCtrl.dispose();
    _errCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Queue Provisioning Task'
          : 'Edit Outbox Task'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _partnerCtrl,
              enabled: widget.existing == null,
              decoration: const InputDecoration(labelText: 'Partner UUID *'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _appCtrl,
              enabled: widget.existing == null,
              decoration: const InputDecoration(labelText: 'Application UUID (optional)'),
            ),
            const SizedBox(height: 8),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _taskType,
              decoration: const InputDecoration(labelText: 'Task Type'),
              items: _ensureOptionItems(const [
                DropdownMenuItem(value: 'welcome_invite', child: Text('welcome_invite')),
                DropdownMenuItem(value: 'central_identity_sync', child: Text('central_identity_sync')),
                DropdownMenuItem(value: 'federated_edge_sync', child: Text('federated_edge_sync')),
              ], _taskType),
              onChanged: (v) => setState(() => _taskType = v ?? 'welcome_invite'),
            ),
            const SizedBox(height: 8),
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: _ensureOptionItems(const [
                DropdownMenuItem(value: 'pending', child: Text('pending')),
                DropdownMenuItem(value: 'processing', child: Text('processing')),
                DropdownMenuItem(value: 'completed', child: Text('completed')),
                DropdownMenuItem(value: 'failed', child: Text('failed')),
                DropdownMenuItem(value: 'dead_letter', child: Text('dead_letter')),
              ], _status),
              onChanged: (v) => setState(() => _status = v ?? 'pending'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _errCtrl,
              decoration: const InputDecoration(labelText: 'Diagnostics / Error Message'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (_partnerCtrl.text.trim().isEmpty) return;
            Navigator.pop(context, {
              'partner_id': _partnerCtrl.text.trim(),
              if (_appCtrl.text.trim().isNotEmpty) 'application_id': _appCtrl.text.trim(),
              'task_type': _taskType,
              'status': _status,
              'last_error': _errCtrl.text.trim(),
            });
          },
          child: const Text('Save Task'),
        ),
      ],
    );
  }
}

class _AuditLogUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<Map<String, dynamic>> apps;
  const _AuditLogUpsertDialog({this.existing, required this.apps});

  @override
  State<_AuditLogUpsertDialog> createState() => _AuditLogUpsertDialogState();
}

class _AuditLogUpsertDialogState extends State<_AuditLogUpsertDialog> {
  late String _appId;
  late final TextEditingController _prevCtrl;
  late final TextEditingController _newCtrl;
  late final TextEditingController _reasonCtrl;
  late bool _isPublic;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _appId = '${e?['application_id'] ?? (widget.apps.isNotEmpty ? (widget.apps.first['id'] ?? '') : '')}';
    _prevCtrl = TextEditingController(text: '${e?['previous_status'] ?? 'MANUAL_NOTE'}');
    _newCtrl = TextEditingController(text: '${e?['new_status'] ?? 'MANUAL_NOTE'}');
    _reasonCtrl = TextEditingController(text: '${e?['reason'] ?? ''}');
    _isPublic = e?['is_public'] != false;
  }

  @override
  void dispose() {
    _prevCtrl.dispose();
    _newCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appItems = _ensureOptionItems(_appPickerItems(widget.apps), _appId);
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Audit Note' : 'Edit Audit Entry'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.existing == null && appItems.isNotEmpty) ...[
              AppSearchableDropdownFormField<String>.fromMenuItems(
                initialValue: _appId,
                decoration: const InputDecoration(labelText: 'Application *'),
                items: appItems,
                onChanged: (v) => setState(() => _appId = v ?? ''),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _prevCtrl,
                    decoration: const InputDecoration(labelText: 'Previous Status'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _newCtrl,
                    decoration: const InputDecoration(labelText: 'New Status'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Reason / Audit Note *'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Visible to Applicant Tracker'),
              value: _isPublic,
              onChanged: (v) => setState(() => _isPublic = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (_appId.isEmpty && widget.existing == null) return;
            Navigator.pop(context, {
              if (_appId.isNotEmpty) 'application_id': _appId,
              'previous_status': _prevCtrl.text.trim(),
              'new_status': _newCtrl.text.trim(),
              'reason': _reasonCtrl.text.trim(),
              'is_public': _isPublic,
            });
          },
          child: const Text('Save Entry'),
        ),
      ],
    );
  }
}
