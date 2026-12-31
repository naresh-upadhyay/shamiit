import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';

/// Centralized Identity Provider, Organization Graph, Domain Resolver & Webhook Outbox (`/platform/identity`).
/// Powered by PostgreSQL stored functions (`fn_identity_admin_*`) with multi-filter, dynamic multi-column sorting & DB pagination.
class PlatformIdentityHubScreen extends ConsumerStatefulWidget {
  final int initialTab;
  final String? initialOrgId;
  const PlatformIdentityHubScreen({super.key, this.initialTab = 0, this.initialOrgId});

  @override
  ConsumerState<PlatformIdentityHubScreen> createState() =>
      _PlatformIdentityHubScreenState();
}

class _PlatformIdentityHubScreenState
    extends ConsumerState<PlatformIdentityHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _tabIndex = 0;
  bool _loading = true;
  bool _simulating = false;

  Map<String, dynamic> _overview = {};
  List<Map<String, dynamic>> _allOrgsForDropdown = [];

  // Tab 0: Organizations server-side grid state
  List<Map<String, dynamic>> _orgs = [];
  int _orgTotal = 0;
  int _orgArchivedCount = 0;
  int _orgPage = 0;
  int _orgPageSize = 10;
  String _orgSearch = '';
  String _orgTypeFilter = 'All';
  String _orgAppFilter = 'All';
  String _orgStatusFilter = 'All';
  String _orgDomainFilter = 'All';
  String _orgSortBy = 'default';
  String _orgSortDir = 'ASC';

  // Tab 1: Central Identities server-side grid state
  List<Map<String, dynamic>> _users = [];
  int _userTotal = 0;
  int _userPage = 0;
  int _userPageSize = 10;
  String _userSearch = '';
  String _userOrgFilter = 'all';
  String _userStatusFilter = 'All';
  String _userMfaFilter = 'All';
  String _userSessionFilter = 'All';
  String _userSortBy = 'last_login_at';
  String _userSortDir = 'DESC';

  // Tab 3a: Service Clients server-side grid state
  List<Map<String, dynamic>> _clients = [];
  int _clientTotal = 0;
  int _clientPage = 0;
  int _clientPageSize = 10;
  String _clientSearch = '';
  String _clientAppTypeFilter = 'All';
  String _clientActiveFilter = 'All';
  String _clientSortBy = 'name';
  String _clientSortDir = 'ASC';

  // Tab 3b: Webhook Outbox server-side grid state
  List<Map<String, dynamic>> _outbox = [];
  int _outboxTotal = 0;
  int _outboxPage = 0;
  int _outboxPageSize = 10;
  String _outboxSearch = '';
  String _outboxStatusFilter = 'All';
  String _outboxServiceFilter = 'All';
  String _outboxOrgFilter = 'all';
  String _outboxSortBy = 'created_at';
  String _outboxSortDir = 'DESC';

  // Tab 2: Simulator state
  final TextEditingController _simDomainCtrl = TextEditingController();
  final TextEditingController _simEmailCtrl = TextEditingController();
  String _simAppCode = 'master';
  Map<String, dynamic>? _simResult;

  static const _identityTabKeys = [
    'platform.identity.tab.organizations.view',
    'platform.identity.tab.identities.view',
    'platform.identity.tab.claim_simulator.view',
    'platform.identity.tab.service_clients.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewIdentityTab(int idx) {
    if (idx < 0 || idx >= _identityTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_identityTabKeys[idx]);
  }

  List<int> _visibleIdentityTabs() => [
        for (int i = 0; i < _identityTabKeys.length; i++)
          if (_canViewIdentityTab(i)) i,
      ];

  int _resolveIdentityTab(int preferred) {
    final clamped = preferred.clamp(0, 3);
    if (_canViewIdentityTab(clamped)) return clamped;
    final visible = _visibleIdentityTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateIdentity =>
      ref.read(platformAuthProvider).canCreateModule('identity');
  bool get _canUpdateIdentity =>
      ref.read(platformAuthProvider).canUpdateModule('identity');

  @override
  void initState() {
    super.initState();
    final initOrg = (widget.initialOrgId ?? '').trim();
    if (initOrg.isNotEmpty) {
      _userOrgFilter = initOrg;
    }
    _tabIndex = _resolveIdentityTab(widget.initialTab);
    _tabController =
        TabController(length: 4, vsync: this, initialIndex: _tabIndex);
    if (_tabIndex != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl('/platform/identity', _tabIndex);
        final router = GoRouter.maybeOf(context);
        final target = '/platform/identity?tab=$_tabIndex';
        if (router != null &&
            GoRouterState.of(context).uri.toString() != target) {
          router.go(target);
        }
      });
    }
    _tabController.addListener(() {
      if (mounted && _tabIndex != _tabController.index) {
        setState(() => _tabIndex = _tabController.index);
      }
      if (!_tabController.indexIsChanging) {
        final idx = _tabController.index;
        syncAdminTabUrl('/platform/identity', idx);
        if (mounted) {
          final router = GoRouter.maybeOf(context);
          final target = '/platform/identity?tab=$idx';
          if (router != null &&
              GoRouterState.of(context).uri.toString() != target) {
            router.go(target);
          }
        }
      }
    });
    _tabSyncSub = listenTabSyncForPath('/platform/identity', (tab) {
      if (!mounted) return;
      final target = _resolveIdentityTab(tab);
      if (_tabController.index != target) {
        setState(() => _tabIndex = target);
        _tabController.animateTo(target);
      }
    });
    _load();
  }

  @override
  void didUpdateWidget(covariant PlatformIdentityHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      final target = _resolveIdentityTab(widget.initialTab);
      _tabIndex = target;
      if (_tabController.index != target) {
        _tabController.animateTo(target);
      }
    }
    final newOrg = (widget.initialOrgId ?? '').trim();
    if (newOrg.isNotEmpty && newOrg != _userOrgFilter) {
      setState(() {
        _userOrgFilter = newOrg;
        _userPage = 0;
      });
      _reloadUsers();
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabController.dispose();
    _simDomainCtrl.dispose();
    _simEmailCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        ApiService().get('/identity/admin/overview', useCache: false),
        ApiService().get('/identity/admin/organizations',
            query: {'limit': '250', 'sort_by': 'name', 'sort_dir': 'ASC'},
            useCache: false),
        _fetchOrgsRequest(),
        _fetchUsersRequest(),
        _fetchClientsRequest(),
        _fetchOutboxRequest(),
      ]);
      if (!mounted) return;
      setState(() {
        _overview =
            Map<String, dynamic>.from((results[0]['data'] as Map?) ?? {});
        _allOrgsForDropdown = ((results[1]['data']?['items'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _applyOrgsResponse(results[2]);
        _applyUsersResponse(results[3]);
        _applyClientsResponse(results[4]);
        _applyOutboxResponse(results[5]);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchOrgsRequest() {
    return ApiService().get(
      '/identity/admin/organizations',
      query: {
        if (_orgTypeFilter != 'All') 'org_type': _orgTypeFilter,
        if (_orgAppFilter != 'All') 'app_code': _orgAppFilter,
        if (_orgStatusFilter != 'All') 'status': _orgStatusFilter,
        if (_orgDomainFilter != 'All') 'has_domain': _orgDomainFilter.toLowerCase(),
        if (_orgSearch.trim().isNotEmpty) 'search': _orgSearch.trim(),
        'sort_by': _orgSortBy,
        'sort_dir': _orgSortDir,
        'limit': '$_orgPageSize',
        'offset': '${_orgPage * _orgPageSize}',
      },
      useCache: false,
    );
  }

  void _applyOrgsResponse(Map<String, dynamic> res) {
    final d = (res['data'] as Map?) ?? const {};
    _orgs = ((d['items'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _orgTotal = (d['total'] as num?)?.toInt() ?? _orgs.length;
    _orgArchivedCount = (d['archived_count'] as num?)?.toInt() ?? _orgArchivedCount;
  }

  Future<void> _restoreCentralOrg(Map<String, dynamic> org) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Restore "${org['name']}"?',
      message: 'Restore this archived organization and re-enable its Central Identity login access.',
      confirmLabel: 'Restore Organization',
      confirmColor: const Color(0xFF10B981),
    );
    if (!ok) return;
    try {
      await ApiService().post('/platform/partners/${org['id']}/restore', {});
      if (mounted) showPlatformToast(context, 'Organization "${org['name']}" restored cleanly.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _reloadOrgs() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchOrgsRequest();
      if (!mounted) return;
      setState(() {
        _applyOrgsResponse(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchUsersRequest() {
    return ApiService().get(
      '/identity/admin/users',
      query: {
        if (_userOrgFilter != 'all') 'org_id': _userOrgFilter,
        if (_userStatusFilter != 'All') 'status': _userStatusFilter,
        if (_userMfaFilter != 'All') 'mfa_filter': _userMfaFilter.toLowerCase(),
        if (_userSessionFilter != 'All')
          'session_filter': _userSessionFilter == 'Active Sessions'
              ? 'active_only'
              : 'none',
        if (_userSearch.trim().isNotEmpty) 'search': _userSearch.trim(),
        'sort_by': _userSortBy,
        'sort_dir': _userSortDir,
        'limit': '$_userPageSize',
        'offset': '${_userPage * _userPageSize}',
      },
      useCache: false,
    );
  }

  void _applyUsersResponse(Map<String, dynamic> res) {
    final d = (res['data'] as Map?) ?? const {};
    _users = ((d['items'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _userTotal = (d['total'] as num?)?.toInt() ?? _users.length;
  }

  Future<void> _reloadUsers() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchUsersRequest();
      if (!mounted) return;
      setState(() {
        _applyUsersResponse(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchClientsRequest() {
    return ApiService().get(
      '/identity/admin/service-clients',
      query: {
        if (_clientAppTypeFilter != 'All') 'app_type': _clientAppTypeFilter,
        if (_clientActiveFilter != 'All')
          'is_active': _clientActiveFilter.toLowerCase(),
        if (_clientSearch.trim().isNotEmpty) 'search': _clientSearch.trim(),
        'sort_by': _clientSortBy,
        'sort_dir': _clientSortDir,
        'limit': '$_clientPageSize',
        'offset': '${_clientPage * _clientPageSize}',
      },
      useCache: false,
    );
  }

  void _applyClientsResponse(Map<String, dynamic> res) {
    _clients = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _clientTotal = (res['total'] as num?)?.toInt() ?? _clients.length;
  }

  Future<void> _reloadClients() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchClientsRequest();
      if (!mounted) return;
      setState(() {
        _applyClientsResponse(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchOutboxRequest() {
    return ApiService().get(
      '/identity/admin/webhook-outbox',
      query: {
        if (_outboxOrgFilter != 'all') 'org_id': _outboxOrgFilter,
        if (_outboxStatusFilter != 'All') 'status': _outboxStatusFilter,
        if (_outboxServiceFilter != 'All')
          'target_service': _outboxServiceFilter,
        if (_outboxSearch.trim().isNotEmpty) 'search': _outboxSearch.trim(),
        'sort_by': _outboxSortBy,
        'sort_dir': _outboxSortDir,
        'limit': '$_outboxPageSize',
        'offset': '${_outboxPage * _outboxPageSize}',
      },
      useCache: false,
    );
  }

  void _applyOutboxResponse(Map<String, dynamic> res) {
    _outbox = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _outboxTotal = (res['total'] as num?)?.toInt() ?? _outbox.length;
  }

  Future<void> _reloadOutbox() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchOutboxRequest();
      if (!mounted) return;
      setState(() {
        _applyOutboxResponse(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _runContextSimulation() async {
    setState(() => _simulating = true);
    try {
      final res = await ApiService().post('/identity/resolve-context', {
        if (_simDomainCtrl.text.trim().isNotEmpty)
          'host': _simDomainCtrl.text.trim(),
        if (_simEmailCtrl.text.trim().isNotEmpty)
          'email': _simEmailCtrl.text.trim(),
        'app_code': _simAppCode,
      });
      if (!mounted) return;
      setState(() {
        _simResult = Map<String, dynamic>.from((res['data'] as Map?) ?? {});
        _simulating = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _simulating = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _revokeUserSessions(Map<String, dynamic> user) async {
    try {
      await ApiService().post(
        '/identity/admin/users/${user['id']}/revoke-sessions',
        {},
      );
      if (mounted) {
        showPlatformToast(
            context, 'Revoked SSO sessions for ${user['email']}');
      }
      await _reloadUsers();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _replayWebhook(String id) async {
    try {
      await ApiService().post('/identity/admin/webhook-outbox/$id/replay', {});
      if (mounted) showPlatformToast(context, 'Webhook replay queued');
      await _reloadOutbox();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openCreateOrgDialog([Map<String, dynamic>? existing]) async {
    final lookups = ref.read(platformLookupsProvider);
    final orgTypes = lookups.optionsFor('CENTRAL_ORG_TYPE').isNotEmpty
        ? lookups.optionsFor('CENTRAL_ORG_TYPE').map((e) => e.code).toList()
        : const [
            'PARTNER',
            'INSTITUTE',
            'SUB_ORGANIZATION',
            'EXTERNAL_CLIENT'
          ];
    final appCodes = lookups.optionsFor('CENTRAL_APP_CODE').isNotEmpty
        ? lookups.optionsFor('CENTRAL_APP_CODE').map((e) => e.code).toList()
        : const [
            'master',
            'edushamiit_partners',
            'edushamiit_admin',
            'shamiit_payment_bridge',
            'shamiit_sms_gateway'
          ];

    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final codeCtrl = TextEditingController(text: '${existing?['code'] ?? ''}');
    final domainCtrl =
        TextEditingController(text: '${existing?['primary_domain'] ?? ''}');
    final emailCtrl =
        TextEditingController(text: '${existing?['owner_email'] ?? ''}');
    final webhookCtrl =
        TextEditingController(text: '${existing?['webhook_url'] ?? ''}');
    String selectedType = '${existing?['org_type'] ?? 'SUB_ORGANIZATION'}';
    if (!orgTypes.contains(selectedType)) selectedType = orgTypes.first;
    String selectedApp = '${existing?['app_code'] ?? 'master'}';
    if (!appCodes.contains(selectedApp)) selectedApp = appCodes.first;
    String? parentOrgId = existing?['parent_org_id']?.toString();
    bool sharedRelay = existing?['allow_shared_sms_relay'] == true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null
              ? 'Register Organization / Sub-Org'
              : 'Edit ${existing['name']}'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Organization Name *',
                          border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                          child: TextField(
                              controller: codeCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Org Code',
                                  border: OutlineInputBorder()))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppSearchableDropdown<String>(
                          value: selectedType,
                          label: 'Org Type',
                          items: orgTypes,
                          onChanged: (v) {
                            if (v != null) setS(() => selectedType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AppSearchableDropdown<String>(
                          value: selectedApp,
                          label: 'Ecosystem App',
                          items: appCodes,
                          onChanged: (v) {
                            if (v != null) setS(() => selectedApp = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppSearchableDropdown<String>(
                          value: parentOrgId ??
                              (_allOrgsForDropdown.isNotEmpty
                                  ? _allOrgsForDropdown.first['id'].toString()
                                  : ''),
                          label: 'Parent Org',
                          items: _allOrgsForDropdown
                              .map((o) => o['id'].toString())
                              .toList(),
                          itemLabel: (id) => _allOrgsForDropdown
                              .firstWhere((o) => o['id'].toString() == id,
                                  orElse: () => {'name': id})['name']
                              .toString(),
                          onChanged: (v) => setS(() => parentOrgId = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                      controller: domainCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Primary / Custom Domain (optional)',
                          hintText: 'app.client.com',
                          border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Owner Email',
                          border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(
                      controller: webhookCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Webhook Callback URL (optional)',
                          border: OutlineInputBorder())),
                  const SizedBox(height: 8),
                  AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Shared Parent SMS Relay'),
                    value: sharedRelay,
                    onChanged: (v) => setS(() => sharedRelay = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                try {
                  if (existing == null) {
                    await ApiService().post('/identity/admin/organizations', {
                      'name': nameCtrl.text.trim(),
                      'code': codeCtrl.text.trim(),
                      'org_type': selectedType,
                      'app_code': selectedApp,
                      'parent_org_id': parentOrgId,
                      'primary_domain': domainCtrl.text.trim(),
                      'owner_email': emailCtrl.text.trim(),
                      'webhook_url': webhookCtrl.text.trim(),
                      'allow_shared_sms_relay': sharedRelay,
                    });
                  } else {
                    await ApiService().put(
                        '/identity/admin/organizations/${existing['id']}', {
                      'name': nameCtrl.text.trim(),
                      'primary_domain': domainCtrl.text.trim(),
                      'webhook_url': webhookCtrl.text.trim(),
                      'allow_shared_sms_relay': sharedRelay,
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted)
                    showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: Text(existing == null ? 'Create Organization' : 'Save Changes'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted)
        showPlatformToast(context, 'Organization saved in Central Identity Hub');
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lookups = ref.watch(platformLookupsProvider);
    final orgTypes = lookups
        .optionsFor('CENTRAL_ORG_TYPE')
        .map((e) => e.code)
        .toList();
    final appCodes = lookups
        .optionsFor('CENTRAL_APP_CODE')
        .map((e) => e.code)
        .toList();
    final whStatuses = lookups
        .optionsFor('WEBHOOK_OUTBOX_STATUS')
        .map((e) => e.code)
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'OIDC • Multi-Org SSO & Domain Federation',
            title: 'Central Identity & Organization Hub',
            subtitle:
                'Single source of truth resolving Company HQ, B2B Partners, Institutes, custom domains, and RS256 JWKS tokens across all SHAMIIT apps.',
            icon: Icons.fingerprint_rounded,
            isLoading: _loading,
            onRefresh: _load,
            actions: [
              OutlinedButton.icon(
                onPressed: () {
                  final jwksUrl =
                      '${AppConfig.apiBaseUrl}/identity/.well-known/jwks.json';
                  Clipboard.setData(ClipboardData(text: jwksUrl));
                  showPlatformToast(context, 'Copied JWKS URI: $jwksUrl');
                },
                icon: const Icon(Icons.key_rounded, size: 16),
                label: const Text('Copy JWKS URL'),
              ),
              if (_canCreateIdentity) ...[
                const SizedBox(width: 8),
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openCreateOrgDialog(),
                  icon: Icons.add_business_rounded,
                  label: 'Register Organization',
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, c) {
              final w = c.maxWidth >= 900
                  ? (c.maxWidth - 42) / 4
                  : (c.maxWidth >= 560
                      ? (c.maxWidth - 14) / 2
                      : c.maxWidth);
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Unified Organizations',
                          value: '${_overview['total_orgs'] ?? _orgTotal}',
                          sublabel:
                              '${_overview['partner_orgs'] ?? 0} Partners • ${_overview['institute_and_client_orgs'] ?? 0} Institutes/Clients',
                          icon: Icons.account_tree_rounded,
                          color: cs.primary)),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Active Domains Bound',
                          value: '${_overview['active_domains'] ?? 0}',
                          sublabel: 'Across Partner & Institute portals',
                          icon: Icons.language_rounded,
                          color: const Color(0xFF0EA5E9))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Central Identities',
                          value: '${_overview['active_identities'] ?? _userTotal}',
                          sublabel:
                              '${_overview['active_sso_sessions'] ?? 0} active SSO sessions',
                          icon: Icons.people_alt_rounded,
                          color: const Color(0xFF8B5CF6))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Hub Webhook Delivery',
                          value: '${_overview['delivered_webhooks'] ?? 0}',
                          sublabel:
                              '${_overview['pending_or_failed_webhooks'] ?? 0} pending / retrying',
                          icon: Icons.webhook_rounded,
                          color: const Color(0xFF10B981))),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final visibleTabs = _visibleIdentityTabs();
            if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabIndex)) {
              final fallback = visibleTabs.first;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _tabController.index != fallback) {
                  setState(() => _tabIndex = fallback);
                  _tabController.animateTo(fallback);
                }
              });
            }
            return PlatformTabBar(
              controller: _tabController,
              visibleIndices: visibleTabs,
              onTap: (i) => setState(() => _tabIndex = i),
              tabs: const [
                PlatformTabItem('Organizations & Hierarchy',
                    icon: Icons.account_tree_rounded),
                PlatformTabItem('Central Identities & SSO',
                    icon: Icons.people_alt_rounded),
                PlatformTabItem('Context & Claim Simulator',
                    icon: Icons.radar_rounded),
                PlatformTabItem('Service Clients & Outbox',
                    icon: Icons.webhook_rounded),
              ],
            );
          }),
          const SizedBox(height: 16),
          if (_tabIndex == 0)
            SizedBox(
              height: 580,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Unified Organization Hierarchy ($_orgTotal)',
                items: _orgs,
                loading: _loading,
                itemKey: (o) => '${o['id']}',
                totalItemsOverride: _orgTotal,
                currentPageOverride: _orgPage,
                pageSizeOverride: _orgPageSize,
                onPageChanged: (p) {
                  setState(() => _orgPage = p);
                  _reloadOrgs();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _orgPageSize = ps;
                    _orgPage = 0;
                  });
                  _reloadOrgs();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _orgSortBy = sortKey;
                    _orgSortDir = asc ? 'ASC' : 'DESC';
                    _orgPage = 0;
                  });
                  _reloadOrgs();
                },
                searchHint: 'Search org name, code, domain, owner...',
                onSearchChanged: (q) {
                  setState(() {
                    _orgSearch = q;
                    _orgPage = 0;
                  });
                  _reloadOrgs();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Org Type') _orgTypeFilter = val;
                    if (label == 'App') _orgAppFilter = val;
                    if (label == 'Status') _orgStatusFilter = val;
                    if (label == 'Domain') _orgDomainFilter = val;
                    _orgPage = 0;
                  });
                  _reloadOrgs();
                },
                hasActiveFilters: _orgSearch.isNotEmpty ||
                    _orgTypeFilter != 'All' ||
                    _orgAppFilter != 'All' ||
                    _orgStatusFilter != 'All' ||
                    _orgDomainFilter != 'All' ||
                    _orgSortBy != 'default' ||
                    _orgSortDir != 'ASC',
                onResetFilters: () {
                  setState(() {
                    _orgSearch = '';
                    _orgTypeFilter = 'All';
                    _orgAppFilter = 'All';
                    _orgStatusFilter = 'All';
                    _orgDomainFilter = 'All';
                    _orgSortBy = 'default';
                    _orgSortDir = 'ASC';
                    _orgPage = 0;
                  });
                  _reloadOrgs();
                },
                mobileCardBuilder: (_, o) => ListTile(
                  title: Text('${o['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${o['org_type']} • ${o['app_code']} • ${o['primary_domain'] ?? 'No custom domain'}\n${o['owner_email'] ?? '-'} • ${o['status'] ?? 'active'}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _openCreateOrgDialog(o),
                  ),
                ),
                onRefresh: _reloadOrgs,
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Org Type',
                    options: orgTypes.isNotEmpty
                        ? orgTypes
                        : const [
                            'COMPANY_HQ',
                            'PARTNER',
                            'INSTITUTE',
                            'SUB_ORGANIZATION',
                            'EXTERNAL_CLIENT'
                          ],
                    filterFn: (o, opt) =>
                        '${o['org_type']}'.toUpperCase() == opt.toUpperCase(),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'App',
                    options: appCodes.isNotEmpty
                        ? appCodes
                        : const [
                            'master',
                            'edushamiit_partners',
                            'edushamiit_admin',
                            'shamiit_payment_bridge',
                            'shamiit_sms_gateway'
                          ],
                    filterFn: (o, opt) =>
                        '${o['app_code']}'.toLowerCase() == opt.toLowerCase(),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const ['active', 'trial', 'suspended', 'inactive', 'archived', 'all_incl_archived'],
                    filterFn: (o, opt) =>
                        opt == 'all_incl_archived' ||
                        '${o['status'] ?? 'active'}'.toLowerCase() ==
                            opt.toLowerCase(),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Domain',
                    options: const ['Bound', 'Unbound'],
                    filterFn: (o, opt) {
                      final has = '${o['primary_domain'] ?? ''}'.trim().isNotEmpty;
                      return opt == 'Bound' ? has : !has;
                    },
                  ),
                ],
                extraCommandFilters: [
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _orgStatusFilter = _orgStatusFilter == 'archived' ? 'All' : 'archived';
                        _orgPage = 0;
                      });
                      _reloadOrgs();
                    },
                    icon: Icon(
                      Icons.inventory_2_outlined,
                      size: 15,
                      color: _orgStatusFilter == 'archived' ? Colors.white : const Color(0xFFD97706),
                    ),
                    label: Text(
                      _orgStatusFilter == 'archived'
                          ? 'Showing Archived ($_orgArchivedCount)'
                          : 'Archived ($_orgArchivedCount)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _orgStatusFilter == 'archived' ? Colors.white : const Color(0xFFD97706),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _orgStatusFilter == 'archived' ? const Color(0xFFD97706) : null,
                      side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.45)),
                    ),
                  ),
                ],
                columns: [
                  CommonGridColumn(
                    label: 'Organization',
                    sortKey: 'name',
                    width: 245,
                    cellBuilder: (o) {
                      final rpName = '${o['root_partner_name'] ?? ''}'.trim();
                      final parentName = '${o['parent_org_name'] ?? ''}'.trim();
                      final parentLabel = rpName.isNotEmpty && rpName != '${o['name']}'
                          ? 'Partner: $rpName'
                          : (parentName.isNotEmpty ? 'Parent: $parentName' : 'Parent: Root HQ');
                      return InkWell(
                        onTap: () {
                          if ('${o['org_type']}' == 'PARTNER' || '${o['org_type']}' == 'INSTITUTE') {
                            context.go('/platform/institutes/${o['id']}');
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${o['name']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${o['code']} • $parentLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      );
                    },
                  ),
                  CommonGridColumn(
                    label: 'Tier & App',
                    sortKey: 'org_type',
                    width: 170,
                    cellBuilder: (o) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${o['org_type']}',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: cs.primary)),
                        Text('${o['app_code']}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Domain & Owner',
                    sortKey: 'primary_domain',
                    width: 215,
                    cellBuilder: (o) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                            '${o['primary_domain'] ?? ''}'.isNotEmpty
                                ? '${o['primary_domain']}'
                                : 'No custom domain',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${o['owner_email'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'status',
                    width: 115,
                    cellBuilder: (o) =>
                        PlatformStatusBadge('${o['status'] ?? 'active'}'),
                  ),
                  CommonGridColumn(
                    label: 'Tagged People & Assets',
                    sortKey: 'assets',
                    width: 225,
                    cellBuilder: (o) {
                      final tagged = (o['tagged_people_count'] as num?)?.toInt() ?? (o['member_count'] as num?)?.toInt() ?? 0;
                      final ownedInst = (o['owned_institutes_count'] as num?)?.toInt() ?? 0;
                      return InkWell(
                        onTap: () {
                          setState(() {
                            _userOrgFilter = '${o['id']}';
                            _userPage = 0;
                            _tabIndex = 1;
                          });
                          _tabController.animateTo(1);
                          _reloadUsers();
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$tagged tagged people${ownedInst > 0 ? ' • $ownedInst inst.' : ''}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF7C3AED)),
                            ),
                            Text(
                              '${o['domain_count'] ?? 0} dom • ${o['payment_terminal_count'] ?? 0} pay • ${o['sms_gateway_count'] ?? 0} sms',
                              style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  CommonGridColumn(
                    label: 'Actions',
                    width: 130,
                    cellBuilder: (o) {
                      final isArch = o['is_archived'] == true || '${o['status']}'.toLowerCase() == 'archived';
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isArch && _canUpdateIdentity)
                            IconButton(
                              tooltip: 'Restore Archived Organization',
                              icon: const Icon(Icons.restore_from_trash_rounded, size: 18, color: Color(0xFF10B981)),
                              onPressed: () => _restoreCentralOrg(o),
                            ),
                          if (_canUpdateIdentity)
                            IconButton(
                              tooltip: 'Edit Org & Webhook',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _openCreateOrgDialog(o),
                            ),
                          if (ref.read(platformAuthProvider).canReadModule('payment_bridge'))
                            IconButton(
                              tooltip: 'Open Payment Terminals',
                              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                              onPressed: () =>
                                  context.go('/platform/payment-bridge?org_id=${o['id']}'),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            )
          else if (_tabIndex == 1)
            SizedBox(
              height: 580,
              child: CommonGrid<Map<String, dynamic>>(
                title:
                    'Central Identities & Organization Memberships ($_userTotal)',
                items: _users,
                loading: _loading,
                itemKey: (u) => '${u['id']}',
                totalItemsOverride: _userTotal,
                currentPageOverride: _userPage,
                pageSizeOverride: _userPageSize,
                onPageChanged: (p) {
                  setState(() => _userPage = p);
                  _reloadUsers();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _userPageSize = ps;
                    _userPage = 0;
                  });
                  _reloadUsers();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _userSortBy = sortKey;
                    _userSortDir = asc ? 'ASC' : 'DESC';
                    _userPage = 0;
                  });
                  _reloadUsers();
                },
                searchHint: 'Search identity email, name, phone...',
                onSearchChanged: (q) {
                  setState(() {
                    _userSearch = q;
                    _userPage = 0;
                  });
                  _reloadUsers();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Status') _userStatusFilter = val;
                    if (label == 'MFA') _userMfaFilter = val;
                    if (label == 'Sessions') _userSessionFilter = val;
                    _userPage = 0;
                  });
                  _reloadUsers();
                },
                hasActiveFilters: _userSearch.isNotEmpty ||
                    _userOrgFilter != 'all' ||
                    _userStatusFilter != 'All' ||
                    _userMfaFilter != 'All' ||
                    _userSessionFilter != 'All' ||
                    _userSortBy != 'last_login_at' ||
                    _userSortDir != 'DESC',
                onResetFilters: () {
                  setState(() {
                    _userSearch = '';
                    _userOrgFilter = 'all';
                    _userStatusFilter = 'All';
                    _userMfaFilter = 'All';
                    _userSessionFilter = 'All';
                    _userSortBy = 'last_login_at';
                    _userSortDir = 'DESC';
                    _userPage = 0;
                  });
                  _reloadUsers();
                },
                extraCommandFilters: [
                  SizedBox(
                    width: 215,
                    child: AppSearchableDropdownFormField<String>.fromMenuItems(
                      value: _allOrgsForDropdown.any((o) =>
                              o['id']?.toString() == _userOrgFilter)
                          ? _userOrgFilter
                          : 'all',
                      labelText: 'Organization',
                      items: [
                        const DropdownMenuItem(
                            value: 'all', child: Text('All Organizations')),
                        ..._allOrgsForDropdown.map((o) => DropdownMenuItem(
                              value: o['id'].toString(),
                              child: Text('${o['name']}'),
                            )),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _userOrgFilter = v;
                            _userPage = 0;
                          });
                          _reloadUsers();
                        }
                      },
                    ),
                  ),
                ],
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const ['active', 'suspended', 'inactive'],
                    filterFn: (u, opt) =>
                        '${u['status'] ?? 'active'}'.toLowerCase() ==
                        opt.toLowerCase(),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'MFA',
                    options: const ['Enabled', 'Disabled'],
                    filterFn: (u, opt) => opt == 'Enabled'
                        ? u['mfa_enabled'] == true
                        : u['mfa_enabled'] != true,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Sessions',
                    options: const ['Active Sessions', 'No Sessions'],
                    filterFn: (u, opt) {
                      final cnt = (u['active_sessions'] as num?)?.toInt() ?? 0;
                      return opt == 'Active Sessions' ? cnt > 0 : cnt == 0;
                    },
                  ),
                ],
                mobileCardBuilder: (_, u) => ListTile(
                  title: Text('${u['full_name'] ?? u['email']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${u['email']} • ${u['active_sessions'] ?? 0} active session(s)'),
                  trailing: TextButton(
                      onPressed: () => _revokeUserSessions(u),
                      child: const Text('Revoke')),
                ),
                onRefresh: _reloadUsers,
                columns: [
                  CommonGridColumn(
                    label: 'Identity',
                    sortKey: 'full_name',
                    width: 225,
                    cellBuilder: (u) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${u['full_name'] ?? u['email']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${u['email']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization Memberships',
                    sortKey: 'membership_count',
                    width: 300,
                    cellBuilder: (u) {
                      final mems = (u['memberships'] as List?) ?? [];
                      final shown = mems.take(2).toList();
                      final extra = mems.length - shown.length;
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ...shown.map((m) {
                              final map = Map<String, dynamic>.from(m as Map);
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Chip(
                                  label: Text(
                                      '${map['org_name']} (${map['role_code']})',
                                      style: const TextStyle(fontSize: 10)),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: EdgeInsets.zero,
                                ),
                              );
                            }),
                            if (extra > 0)
                              Tooltip(
                                message: mems.skip(2).map((m) {
                                  final map =
                                      Map<String, dynamic>.from(m as Map);
                                  return '${map['org_name']} (${map['role_code']})';
                                }).join('\n'),
                                child: Chip(
                                  label: Text('+$extra',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700)),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: EdgeInsets.zero,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  CommonGridColumn(
                    label: 'MFA',
                    sortKey: 'mfa_enabled',
                    width: 95,
                    cellBuilder: (u) => PlatformStatusBadge(
                        u['mfa_enabled'] == true ? 'enabled' : 'disabled'),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'status',
                    width: 100,
                    cellBuilder: (u) =>
                        PlatformStatusBadge('${u['status'] ?? 'active'}'),
                  ),
                  CommonGridColumn(
                    label: 'SSO Sessions',
                    sortKey: 'active_sessions',
                    width: 115,
                    cellBuilder: (u) => Text(
                        '${u['active_sessions'] ?? 0} active',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                  ),
                  CommonGridColumn(
                    label: 'Last Login',
                    sortKey: 'last_login_at',
                    width: 115,
                    cellBuilder: (u) => Text(
                        '${u['last_login_at'] ?? 'Never'}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  CommonGridColumn(
                    label: 'Actions',
                    width: 115,
                    cellBuilder: (u) => TextButton.icon(
                      onPressed: () => _revokeUserSessions(u),
                      icon: const Icon(Icons.logout_rounded,
                          size: 15, color: Color(0xFFEF4444)),
                      label: const Text('Revoke',
                          style: TextStyle(
                              color: Color(0xFFEF4444), fontSize: 12)),
                    ),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 2)
            PlatformSectionCard(
              title: 'Live Organization / Domain Context & Claim Simulator',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 280,
                        child: TextField(
                          controller: _simDomainCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Custom Domain / Host (optional)',
                            hintText: 'e.g. partners.example.com',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 280,
                        child: TextField(
                          controller: _simEmailCtrl,
                          decoration: const InputDecoration(
                            labelText: 'User Email (optional)',
                            hintText: 'e.g. owner@shamiit.com',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: AppSearchableDropdown<String>(
                          value: _simAppCode,
                          label: 'Target App Code',
                          items: SystemLookupService.instance.cachedCodes(
                            'CENTRAL_APP_CODE',
                            platformMode: true,
                            fallback: const [
                              'master',
                              'edushamiit_partners',
                              'edushamiit_admin',
                              'shamiit_payment_bridge',
                              'shamiit_sms_gateway',
                            ],
                          ),
                          onChanged: (v) {
                            if (v != null) setState(() => _simAppCode = v);
                          },
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _simulating ? null : _runContextSimulation,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(
                            _simulating ? 'Resolving...' : 'Resolve Context'),
                      ),
                    ],
                  ),
                  if (_simResult != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Theme.of(context).dividerColor),
                      ),
                      child: SelectableText(
                        const JsonEncoder.withIndent('  ').convert(_simResult),
                        style: GoogleFonts.jetBrainsMono(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 360,
                  child: CommonGrid<Map<String, dynamic>>(
                    title:
                        'Registered Ecosystem Service Clients ($_clientTotal)',
                    items: _clients,
                    loading: _loading,
                    itemKey: (c) => '${c['id']}',
                    totalItemsOverride: _clientTotal,
                    currentPageOverride: _clientPage,
                    pageSizeOverride: _clientPageSize,
                    onPageChanged: (p) {
                      setState(() => _clientPage = p);
                      _reloadClients();
                    },
                    onPageSizeChanged: (ps) {
                      setState(() {
                        _clientPageSize = ps;
                        _clientPage = 0;
                      });
                      _reloadClients();
                    },
                    onSortChanged: (colIdx, sortKey, asc) {
                      if (sortKey == null) return;
                      setState(() {
                        _clientSortBy = sortKey;
                        _clientSortDir = asc ? 'ASC' : 'DESC';
                        _clientPage = 0;
                      });
                      _reloadClients();
                    },
                    searchHint: 'Search client name, code, URL...',
                    onSearchChanged: (q) {
                      setState(() {
                        _clientSearch = q;
                        _clientPage = 0;
                      });
                      _reloadClients();
                    },
                    onFilterChanged: (label, val) {
                      setState(() {
                        if (label == 'App Type') _clientAppTypeFilter = val;
                        if (label == 'Status') _clientActiveFilter = val;
                        _clientPage = 0;
                      });
                      _reloadClients();
                    },
                    hasActiveFilters: _clientSearch.isNotEmpty ||
                        _clientAppTypeFilter != 'All' ||
                        _clientActiveFilter != 'All' ||
                        _clientSortBy != 'created_at' ||
                        _clientSortDir != 'DESC',
                    onResetFilters: () {
                      setState(() {
                        _clientSearch = '';
                        _clientAppTypeFilter = 'All';
                        _clientActiveFilter = 'All';
                        _clientSortBy = 'created_at';
                        _clientSortDir = 'DESC';
                        _clientPage = 0;
                      });
                      _reloadClients();
                    },
                    filters: [
                      CommonGridFilter<Map<String, dynamic>>(
                        label: 'App Type',
                        options: const [
                          'web_portal',
                          'backend_service',
                          'mobile_agent'
                        ],
                        filterFn: (c, opt) =>
                            '${c['app_type']}'.toLowerCase() ==
                            opt.toLowerCase(),
                      ),
                      CommonGridFilter<Map<String, dynamic>>(
                        label: 'Status',
                        options: const ['Active', 'Inactive'],
                        filterFn: (c, opt) => opt == 'Active'
                            ? c['is_active'] == true
                            : c['is_active'] != true,
                      ),
                    ],
                    onRefresh: _reloadClients,
                    mobileCardBuilder: (_, c) => ListTile(
                      leading: const Icon(Icons.apps_rounded),
                      title: Text('${c['name']} (${c['client_code']})'),
                      subtitle: Text('${c['app_type']} • ${c['base_url']}'),
                      trailing: PlatformStatusBadge(
                          c['is_active'] == true ? 'active' : 'inactive'),
                    ),
                    columns: [
                      CommonGridColumn(
                        label: 'Client Application',
                        sortKey: 'name',
                        width: 220,
                        cellBuilder: (c) => Text('${c['name']}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      CommonGridColumn(
                        label: 'Client Code',
                        sortKey: 'client_code',
                        width: 170,
                        cellBuilder: (c) => Text('${c['client_code']}',
                            style: GoogleFonts.jetBrainsMono(fontSize: 11.5)),
                      ),
                      CommonGridColumn(
                        label: 'App Type',
                        sortKey: 'app_type',
                        width: 140,
                        cellBuilder: (c) => Text('${c['app_type']}',
                            style: TextStyle(
                                fontWeight: FontWeight.w600, color: cs.primary)),
                      ),
                      CommonGridColumn(
                        label: 'Status',
                        sortKey: 'is_active',
                        width: 110,
                        cellBuilder: (c) => PlatformStatusBadge(
                            c['is_active'] == true ? 'active' : 'inactive'),
                      ),
                      CommonGridColumn(
                        label: 'Created',
                        sortKey: 'created_at',
                        width: 120,
                        cellBuilder: (c) => Text(
                            '${c['created_at'] ?? ''}'.split('T').first),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 480,
                  child: CommonGrid<Map<String, dynamic>>(
                    title: 'Signed Webhook Outbox ($_outboxTotal)',
                    items: _outbox,
                    loading: _loading,
                    itemKey: (w) => '${w['id']}',
                    totalItemsOverride: _outboxTotal,
                    currentPageOverride: _outboxPage,
                    pageSizeOverride: _outboxPageSize,
                    onPageChanged: (p) {
                      setState(() => _outboxPage = p);
                      _reloadOutbox();
                    },
                    onPageSizeChanged: (ps) {
                      setState(() {
                        _outboxPageSize = ps;
                        _outboxPage = 0;
                      });
                      _reloadOutbox();
                    },
                    onSortChanged: (colIdx, sortKey, asc) {
                      if (sortKey == null) return;
                      setState(() {
                        _outboxSortBy = sortKey;
                        _outboxSortDir = asc ? 'ASC' : 'DESC';
                        _outboxPage = 0;
                      });
                      _reloadOutbox();
                    },
                    searchHint: 'Search event, target URL, org...',
                    onSearchChanged: (q) {
                      setState(() {
                        _outboxSearch = q;
                        _outboxPage = 0;
                      });
                      _reloadOutbox();
                    },
                    onFilterChanged: (label, val) {
                      setState(() {
                        if (label == 'Status') _outboxStatusFilter = val;
                        if (label == 'Service') _outboxServiceFilter = val;
                        _outboxPage = 0;
                      });
                      _reloadOutbox();
                    },
                    hasActiveFilters: _outboxSearch.isNotEmpty ||
                        _outboxOrgFilter != 'all' ||
                        _outboxStatusFilter != 'All' ||
                        _outboxServiceFilter != 'All' ||
                        _outboxSortBy != 'created_at' ||
                        _outboxSortDir != 'DESC',
                    onResetFilters: () {
                      setState(() {
                        _outboxSearch = '';
                        _outboxOrgFilter = 'all';
                        _outboxStatusFilter = 'All';
                        _outboxServiceFilter = 'All';
                        _outboxSortBy = 'created_at';
                        _outboxSortDir = 'DESC';
                        _outboxPage = 0;
                      });
                      _reloadOutbox();
                    },
                    extraCommandFilters: [
                      SizedBox(
                        width: 205,
                        child:
                            AppSearchableDropdownFormField<String>.fromMenuItems(
                          value: _allOrgsForDropdown.any((o) =>
                                  o['id']?.toString() == _outboxOrgFilter)
                              ? _outboxOrgFilter
                              : 'all',
                          labelText: 'Organization',
                          items: [
                            const DropdownMenuItem(
                                value: 'all', child: Text('All Organizations')),
                            ..._allOrgsForDropdown.map((o) => DropdownMenuItem(
                                  value: o['id'].toString(),
                                  child: Text('${o['name']}'),
                                )),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _outboxOrgFilter = v;
                                _outboxPage = 0;
                              });
                              _reloadOutbox();
                            }
                          },
                        ),
                      ),
                    ],
                    mobileCardBuilder: (_, w) => ListTile(
                      title: Text('${w['event_type']}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          '${w['status']} (${w['attempts']}/${w['max_attempts']}) • ${w['target_url']}'),
                      trailing: _canUpdateIdentity
                          ? IconButton(
                              icon: const Icon(Icons.replay_rounded),
                              onPressed: () => _replayWebhook('${w['id']}'))
                          : null,
                    ),
                    onRefresh: _reloadOutbox,
                    filters: [
                      CommonGridFilter<Map<String, dynamic>>(
                        label: 'Status',
                        options: whStatuses.isNotEmpty
                            ? whStatuses
                            : const [
                                'PENDING',
                                'DELIVERED',
                                'RETRYING',
                                'DEAD_LETTER'
                              ],
                        filterFn: (w, opt) =>
                            '${w['status']}'.toUpperCase() ==
                            opt.toUpperCase(),
                      ),
                      CommonGridFilter<Map<String, dynamic>>(
                        label: 'Service',
                        options: const [
                          'edushamiit_backend',
                          'payment_bridge',
                          'sms_gateway'
                        ],
                        filterFn: (w, opt) =>
                            '${w['target_service']}'.toLowerCase() ==
                            opt.toLowerCase(),
                      ),
                    ],
                    columns: [
                      CommonGridColumn(
                        label: 'Event & Target',
                        sortKey: 'event_type',
                        width: 260,
                        cellBuilder: (w) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${w['event_type']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12)),
                            Text('${w['target_url']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      CommonGridColumn(
                        label: 'Organization',
                        sortKey: 'org_name',
                        width: 170,
                        cellBuilder: (w) => Text(
                            '${w['org_name'] ?? w['org_id'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      CommonGridColumn(
                        label: 'Service',
                        sortKey: 'target_service',
                        width: 140,
                        cellBuilder: (w) => Text('${w['target_service'] ?? '-'}',
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                      CommonGridColumn(
                        label: 'Status',
                        sortKey: 'status',
                        width: 115,
                        cellBuilder: (w) => PlatformStatusBadge('${w['status']}'),
                      ),
                      CommonGridColumn(
                        label: 'Attempts',
                        sortKey: 'attempts',
                        width: 95,
                        cellBuilder: (w) => Text(
                            '${w['attempts']}/${w['max_attempts']}',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      CommonGridColumn(
                        label: 'Created',
                        sortKey: 'created_at',
                        width: 115,
                        cellBuilder: (w) => Text(
                            '${w['created_at'] ?? ''}'.split('T').first,
                            style: const TextStyle(fontSize: 11.5)),
                      ),
                      CommonGridColumn(
                        label: 'Action',
                        width: 110,
                        cellBuilder: (w) => TextButton.icon(
                          onPressed: () => _replayWebhook('${w['id']}'),
                          icon: const Icon(Icons.replay_rounded, size: 16),
                          label: const Text('Replay'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
