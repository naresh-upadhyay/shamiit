import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../../screens/public/partner_onboarding/partner_onboarding_state.dart';

/// Integrated Master Admin Partner Management Hub (`/platform/partners/hub`).
class PlatformPartnerManagementScreen extends StatefulWidget {
  final int initialTab;
  final String? initialAppId;
  final String? initialLoanId;

  const PlatformPartnerManagementScreen({
    super.key,
    this.initialTab = 0,
    this.initialAppId,
    this.initialLoanId,
  });

  @override
  State<PlatformPartnerManagementScreen> createState() =>
      _PlatformPartnerManagementScreenState();
}

class _PlatformPartnerManagementScreenState
    extends State<PlatformPartnerManagementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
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
  List<Map<String, dynamic>> _planVersions = [];
  List<Map<String, dynamic>> _payments = [];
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

  // Zone filters
  final _zoneSearch = TextEditingController();
  String _zoneAvailFilter = 'all';

  // Payment filters
  String _paymentStatusFilter = 'all';

  // Activation filter
  String _activationFilter = 'pending'; // pending | active | all

  // Audit log filter
  final _auditSearch = TextEditingController();

  // Settings controllers
  final _vpaCtrl = TextEditingController(text: 'edushamiit.partner@upi');
  final _gstCtrl = TextEditingController(text: '18');
  final _slaCtrl = TextEditingController(text: '3');
  final _supportPhoneCtrl = TextEditingController(text: '+91 98765 43210');
  final _supportEmailCtrl = TextEditingController(text: 'partners@edushamiit.com');
  bool _savingSettings = false;

  static const _tabs = [
    (Icons.dashboard_rounded, 'Dashboard'),
    (Icons.assignment_ind_rounded, 'Applications'),
    (Icons.verified_user_rounded, 'KYC Verification'),
    (Icons.request_quote_rounded, 'Loan Reviews'),
    (Icons.map_rounded, 'Zone Management'),
    (Icons.workspace_premium_rounded, 'Plan Management'),
    (Icons.payments_rounded, 'Payments & Ledger'),
    (Icons.bolt_rounded, 'Activation'),
    (Icons.tune_rounded, 'Settings'),
    (Icons.history_rounded, 'Audit & Reports'),
  ];

  @override
  void initState() {
    super.initState();
    final idx = widget.initialTab.clamp(0, _tabs.length - 1);
    _tabCtrl = TabController(length: _tabs.length, vsync: this, initialIndex: idx);
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant PlatformPartnerManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      final idx = widget.initialTab.clamp(0, _tabs.length - 1);
      if (_tabCtrl.index != idx) {
        _tabCtrl.animateTo(idx);
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _appSearch.dispose();
    _kycSearch.dispose();
    _loanSearch.dispose();
    _zoneSearch.dispose();
    _auditSearch.dispose();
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

  void _applyPlansData(dynamic raw) {
    if (raw is Map) {
      final m = _castMap(raw);
      _plans = _castList(m['plans']);
      _planVersions = _castList(m['versions']);
    } else if (raw is List) {
      _plans = _castList(raw);
      _planVersions = [];
    }
  }

  void _applySettingsData(dynamic raw) {
    final map = <String, Map<String, dynamic>>{};
    final rows = <Map<String, dynamic>>[];

    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final row = Map<String, dynamic>.from(item);
        rows.add(row);
        final key = '${row['config_key'] ?? ''}'.trim();
        final val = row['config_value'];
        if (key.isNotEmpty) {
          map[key] = val is Map ? Map<String, dynamic>.from(val) : {'value': val};
        }
      }
    } else if (raw is Map) {
      for (final entry in raw.entries) {
        final key = '${entry.key}'.trim();
        final val = entry.value is Map
            ? Map<String, dynamic>.from(entry.value as Map)
            : <String, dynamic>{'value': entry.value};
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
    _supportPhoneCtrl.text = '${prereq['support_phone'] ?? '+91 98765 43210'}';
    _supportEmailCtrl.text = '${prereq['support_email'] ?? 'partners@edushamiit.com'}';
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
        _applyPlansData(data['plans']);
        _payments = _castList(data['payments']);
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
        _safeGet('plans', '/v1/admin/partners/plans'),
        _safeGet('payments', '/v1/admin/partners/payments'),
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
      if (results[5] != null) _applyPlansData(results[5]);
      if (results[6] != null) _payments = _castList(results[6]);
      if (results[7] != null) _outbox = _castList(results[7]);
      if (results[8] != null) _applySettingsData(results[8]);
      if (results[9] != null) _auditLogs = _castList(results[9]);
    }

    if (mounted) {
      setState(() => _loading = false);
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

  Future<void> _reloadPayments() async {
    try {
      final res = await ApiService().get(
        '/v1/admin/partners/payments',
        query: {
          if (_paymentStatusFilter != 'all') 'status': _paymentStatusFilter,
        },
        useCache: false,
      );
      if (!mounted) return;
      setState(() {
        _sectionErrors['payments'] = null;
        _payments = _castList(res['data']);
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'EduSHAMIIT Partner Management Hub',
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Applications, KYC review, financing approvals, territories, plans, billing reconciliation & audit logs.',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.go('/platform/institutes'),
                    icon: const Icon(Icons.apartment_rounded, size: 17),
                    label: const Text('Partner Directory'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/platform/subscriptions'),
                    icon: const Icon(Icons.receipt_long_rounded, size: 17),
                    label: const Text('Subscriptions & Invoices'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _loading ? null : _loadAll,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Refresh Hub'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: dark ? cs.surfaceContainerHighest : cs.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
            ),
            child: TabBar(
              controller: _tabCtrl,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: _tabs
                  .map((t) => Tab(
                        icon: Icon(t.$1, size: 17),
                        text: t.$2,
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildDashboardTab(cs),
                      _buildApplicationsTab(cs),
                      _buildKycTab(cs),
                      _buildLoansTab(cs),
                      _buildZonesTab(cs),
                      _buildPlansTab(cs),
                      _buildPaymentsTab(cs),
                      _buildActivationTab(cs),
                      _buildSettingsTab(cs),
                      _buildAuditReportsTab(cs),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Tab 0 — Dashboard KPIs & Charts
  // -------------------------------------------------------------------------
  Widget _buildDashboardTab(ColorScheme cs) {
    final kpis = _castMap(_dash['kpis']);
    final trend = _castList(_dash['trends'] ?? _dash['daily_trend']);
    final planDist = _castList(_dash['plan_distribution']);
    final geoDist =
        _castList(_dash['geographic_distribution'] ?? _dash['geo_distribution']);

    final metricCards = [
      ('Total Partners', '${kpis['total_partners'] ?? 0}', Icons.groups_rounded, Colors.indigo, null),
      ('Active Partners', '${kpis['active_partners'] ?? 0}', Icons.verified_rounded, Colors.green, 7),
      ('Suspended Partners', '${kpis['suspended_partners'] ?? 0}', Icons.pause_circle_outline, Colors.orange, null),
      ('Pending Applications', '${kpis['pending_applications'] ?? 0}', Icons.pending_actions_rounded, Colors.deepPurple, 1),
      ('Under KYC Review', '${kpis['under_kyc_verification'] ?? 0}', Icons.badge_outlined, Colors.teal, 2),
      ('Pending Loans', '${kpis['pending_loan_applications'] ?? 0}', Icons.account_balance_rounded, Colors.amber, 3),
      ('Approved Loans', '${kpis['approved_loans'] ?? 0}', Icons.check_circle_outline, Colors.lightGreen, 3),
      ('Rejected Apps', '${kpis['rejected_applications'] ?? 0}', Icons.cancel_outlined, Colors.redAccent, 1),
      ('Pending Payments', '${kpis['pending_payments'] ?? 0}', Icons.hourglass_top_rounded, Colors.cyan, 6),
      ('Partner Revenue', PartnerOnboardingSession.formatInr((kpis['total_partner_revenue'] as num?) ?? 0), Icons.currency_rupee_rounded, Colors.purple, 6),
      ('Zone Occupancy', '${kpis['zones_assigned'] ?? 0} / ${kpis['total_zones'] ?? 0}', Icons.map_outlined, Colors.blue, 4),
      ('Provisioning Failures', '${kpis['provisioning_failures'] ?? 0}', Icons.sync_problem_rounded, Colors.deepOrange, 7),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionBanner('dashboard', _loadAll),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: metricCards
                .map(
                  (m) => SizedBox(
                    width: 210,
                    child: Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: m.$5 == null ? null : () => _tabCtrl.animateTo(m.$5!),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Icon(m.$3, color: m.$4, size: 22),
                                  if (m.$5 != null)
                                    Icon(Icons.arrow_forward_rounded,
                                        size: 14, color: cs.onSurfaceVariant),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                m.$2,
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                m.$1,
                                style: TextStyle(
                                    fontSize: 12.5, color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              SizedBox(
                width: 560,
                height: 280,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              '14-Day Applications & Activations Trend',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Wrap(
                              spacing: 10,
                              children: [
                                _legendDot(cs.primary, 'Applications'),
                                _legendDot(Colors.green, 'Activations'),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: trend.isEmpty
                              ? const Center(child: Text('No trend data recorded yet.'))
                              : BarChart(
                                  BarChartData(
                                    gridData: const FlGridData(show: true),
                                    titlesData: FlTitlesData(
                                      topTitles: const AxisTitles(
                                          sideTitles: SideTitles(showTitles: false)),
                                      rightTitles: const AxisTitles(
                                          sideTitles: SideTitles(showTitles: false)),
                                      bottomTitles: AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: true,
                                          getTitlesWidget: (v, _) {
                                            final i = v.toInt();
                                            if (i < 0 ||
                                                i >= trend.length ||
                                                i % 3 != 0) {
                                              return const SizedBox.shrink();
                                            }
                                            return Text('${trend[i]['day'] ?? ''}',
                                                style: const TextStyle(fontSize: 10));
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
                                              toY: ((trend[i]['applications'] as num?) ??
                                                      0)
                                                  .toDouble(),
                                              color: cs.primary,
                                              width: 8,
                                            ),
                                            BarChartRodData(
                                              toY: ((trend[i]['activations'] as num?) ??
                                                      0)
                                                  .toDouble(),
                                              color: Colors.green,
                                              width: 8,
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 380,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Plan Distribution',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        if (planDist.isEmpty)
                          const Text('No plan selections recorded yet.')
                        else
                          for (final p in planDist)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${p['plan_code'] ?? 'unselected'}'),
                              trailing: Text(
                                '${p['count'] ?? 0} (${PartnerOnboardingSession.formatInr((p['pipeline_value'] as num?) ?? 0)})',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                        const Divider(),
                        const Text('Geographic Distribution',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        if (geoDist.isEmpty)
                          const Text('No regional distribution recorded yet.')
                        else
                          for (final g in geoDist.take(6))
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${g['region'] ?? 'Unassigned'}'),
                              trailing: Text('${g['count'] ?? 0}',
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('applications', () => _reloadApps()),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _appSearch,
                onSubmitted: (_) => _reloadApps(page: 1),
                decoration: const InputDecoration(
                  hintText: 'Search code, applicant, email...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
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
            AppSearchableDropdown<String>.fromMenuItems(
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
            AppSearchableDropdown<String>.fromMenuItems(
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
            ElevatedButton.icon(
              onPressed: () => _reloadApps(page: 1),
              icon: const Icon(Icons.filter_alt_rounded, size: 16),
              label: const Text('Apply'),
            ),
            Text(
              'Showing ${_apps.length} of $_appsTotal',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _apps.isEmpty
              ? const Center(child: Text('No partner applications match filters.'))
              : ListView.separated(
                  itemCount: _apps.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final a = _apps[i];
                    final appId = '${a['id'] ?? ''}';
                    final isHighlighted = widget.initialAppId != null &&
                        widget.initialAppId == appId;
                    return Card(
                      shape: isHighlighted
                          ? RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: cs.primary, width: 1.8),
                            )
                          : null,
                      child: ListTile(
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${a['application_code']} • ${a['applicant_name']}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            _statusChip('${a['status'] ?? 'DRAFT'}'),
                          ],
                        ),
                        subtitle: Text(
                          '${a['registration_type']} • ${a['funding_type']} • ${a['plan_code'] ?? 'No Plan'} • ${a['zone_summary'] ?? 'No Zone'}\n'
                          '${a['email'] ?? ''} • KYC: ${a['kyc_status'] ?? 'pending'} • Payable: ${PartnerOnboardingSession.formatInr((a['total_payable'] as num?) ?? 0)}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _openAppDetailDialog(appId),
                              icon: const Icon(Icons.visibility_outlined, size: 16),
                              label: const Text('Inspect'),
                            ),
                            OutlinedButton(
                              onPressed: () => _openAppReviewDialog(a),
                              child: const Text('Review / Notes'),
                            ),
                            if ('${a['partner_id'] ?? ''}'.isNotEmpty)
                              TextButton(
                                onPressed: () => context
                                    .go('/platform/institutes/${a['partner_id']}'),
                                child: const Text('Open Partner'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_appsTotal > _appsPageSize)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed:
                      _appsPage > 1 ? () => _reloadApps(page: _appsPage - 1) : null,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('kyc', _reloadKyc),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _kycSearch,
                onSubmitted: (_) => _reloadKyc(),
                decoration: const InputDecoration(
                  hintText: 'Search code, applicant, PAN...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _kycStatusFilter,
              compact: true,
              hint: 'KYC Status',
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All KYC Statuses')),
                DropdownMenuItem(value: 'pending', child: Text('Pending')),
                DropdownMenuItem(value: 'verified', child: Text('Verified')),
                DropdownMenuItem(
                    value: 'resubmit_required', child: Text('Resubmit Required')),
                DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
              ],
              onChanged: (v) {
                setState(() => _kycStatusFilter = v ?? 'all');
                _reloadKyc();
              },
            ),
            ElevatedButton.icon(
              onPressed: _reloadKyc,
              icon: const Icon(Icons.search_rounded, size: 16),
              label: const Text('Filter'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _kycRows.isEmpty
              ? const Center(child: Text('No KYC verification records found.'))
              : ListView.separated(
                  itemCount: _kycRows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final k = _kycRows[i];
                    return Card(
                      child: ListTile(
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${k['application_code']} • ${k['applicant_name']} (${k['registration_type']})',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            _statusChip('${k['verification_status'] ?? 'pending'}'),
                          ],
                        ),
                        subtitle: Text(
                          'PAN: ${k['pan_masked'] ?? 'N/A'} • Aadhaar: XXXX-${k['aadhaar_last4'] ?? '****'} • GSTIN: ${k['gstin'] ?? 'N/A'} • Reg#: ${k['business_reg_number'] ?? 'N/A'}\n'
                          'Notes: ${k['public_notes'] ?? 'None'}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () =>
                                  _openAppDetailDialog('${k['application_id'] ?? ''}'),
                              child: const Text('Docs'),
                            ),
                            OutlinedButton(
                              onPressed: () => _openKycDecisionDialog(k),
                              child: const Text('Decision / Notes'),
                            ),
                            ElevatedButton(
                              onPressed: () => _decideKyc('${k['id']}', 'approve'),
                              child: const Text('Approve KYC'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('loans', _reloadLoans),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _loanSearch,
                onSubmitted: (_) => _reloadLoans(),
                decoration: const InputDecoration(
                  hintText: 'Search loan ref, app code, name...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _loanStatusFilter,
              compact: true,
              hint: 'Loan Status',
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All Loan Statuses')),
                DropdownMenuItem(value: 'SUBMITTED', child: Text('Submitted')),
                DropdownMenuItem(value: 'UNDER_REVIEW', child: Text('Under Review')),
                DropdownMenuItem(
                    value: 'DOCUMENTS_REQUIRED', child: Text('Documents Required')),
                DropdownMenuItem(value: 'APPROVED', child: Text('Approved')),
                DropdownMenuItem(value: 'REJECTED', child: Text('Rejected')),
              ],
              onChanged: (v) {
                setState(() => _loanStatusFilter = v ?? 'all');
                _reloadLoans();
              },
            ),
            ElevatedButton.icon(
              onPressed: _reloadLoans,
              icon: const Icon(Icons.search_rounded, size: 16),
              label: const Text('Filter'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _loans.isEmpty
              ? const Center(child: Text('No partner loan applications submitted.'))
              : ListView.separated(
                  itemCount: _loans.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final l = _loans[i];
                    final isHighlighted = widget.initialLoanId != null &&
                        (widget.initialLoanId == '${l['id'] ?? ''}' ||
                            widget.initialLoanId == '${l['loan_reference'] ?? ''}');
                    return Card(
                      shape: isHighlighted
                          ? RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: cs.primary, width: 1.8),
                            )
                          : null,
                      child: ListTile(
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${l['loan_reference']} • ${l['applicant_name']}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            _statusChip('${l['status'] ?? 'SUBMITTED'}'),
                          ],
                        ),
                        subtitle: Text(
                          'App: ${l['application_code'] ?? ''} • Plan: ${l['plan_code']} • Zone: ${l['zone_summary']}\n'
                          'Financing: ${PartnerOnboardingSession.formatInr((l['requested_financing_amount'] as num?) ?? 0)} • Income/Turnover: ${l['annual_income_or_turnover'] ?? 'N/A'} • Budget: ${l['investment_budget'] ?? 'N/A'}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () =>
                                  _openAppDetailDialog('${l['application_id'] ?? ''}'),
                              child: const Text('Inspect'),
                            ),
                            OutlinedButton(
                              onPressed: () => _openLoanDecisionDialog(l),
                              child: const Text('Review'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  _openLoanDecisionDialog(l, presetAction: 'approve'),
                              child: const Text('Approve Loan'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
    final q = _zoneSearch.text.trim().toLowerCase();
    final filteredZones = _zones.where((z) {
      if (_zoneAvailFilter != 'all' &&
          '${z['availability_status'] ?? ''}'.toLowerCase() !=
              _zoneAvailFilter.toLowerCase()) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${z['zone_code'] ?? ''} ${z['zone_name'] ?? ''} ${z['state'] ?? ''} ${z['city'] ?? ''} ${z['pincode'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('zones', _loadAll),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _zoneSearch,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Filter code, name, state, pincode...',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                AppSearchableDropdown<String>.fromMenuItems(
                  value: _zoneAvailFilter,
                  compact: true,
                  hint: 'Availability',
                  items: _lookupMenuItems(
                    'PARTNER_ZONE_AVAILABILITY',
                    'All Zones',
                    const [
                      DropdownMenuItem(value: 'available', child: Text('Available')),
                      DropdownMenuItem(value: 'reserved', child: Text('Reserved')),
                      DropdownMenuItem(value: 'assigned', child: Text('Assigned')),
                      DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
                    ],
                  ),
                  onChanged: (v) => setState(() => _zoneAvailFilter = v ?? 'all'),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: () => _openZoneDialog(),
              icon: const Icon(Icons.add_location_alt_rounded, size: 17),
              label: const Text('Create / Edit Zone'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: filteredZones.isEmpty
              ? const Center(child: Text('No partner territories configured.'))
              : ListView.separated(
                  itemCount: filteredZones.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final z = filteredZones[i];
                    final assignedName = '${z['assigned_partner_name'] ?? ''}'.trim();
                    return Card(
                      child: ListTile(
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${z['zone_code']} • ${z['zone_name']}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            _statusChip('${z['availability_status'] ?? 'available'}'),
                          ],
                        ),
                        subtitle: Text(
                          '${z['zone_type']} • ${z['country']}, ${z['state']} ${z['city'] ?? ''} ${z['pincode']} • Radius: ${z['coverage_radius_km'] ?? 50}km'
                          '${assignedName.isNotEmpty ? '\nAssigned Partner: $assignedName' : ''}',
                        ),
                        isThreeLine: assignedName.isNotEmpty,
                        trailing: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              PartnerOnboardingSession.formatInr(
                                  (z['zone_surcharge'] as num?) ?? 0),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            OutlinedButton(
                              onPressed: () => _openZoneDialog(existing: z),
                              child: const Text('Edit'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
  // Tab 5 — Plan Management & Version History
  // -------------------------------------------------------------------------
  Widget _buildPlansTab(ColorScheme cs) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionBanner('plans', _loadAll),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Active & Configured Partner Plans',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ElevatedButton.icon(
                onPressed: () => _openPlanDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Create / Version Plan'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_plans.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('No partner plans configured yet.'),
            )
          else
            for (final p in _plans)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${p['name']} (${p['code']}) • v${p['version_number'] ?? 1}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      _statusChip(p['is_active'] == false ? 'INACTIVE' : 'ACTIVE'),
                    ],
                  ),
                  subtitle: Text(
                    'One-Time: ${PartnerOnboardingSession.formatInr((p['one_time_fee'] as num?) ?? 0)} • '
                    'Monthly: ${PartnerOnboardingSession.formatInr((p['monthly_fee'] as num?) ?? 0)} • '
                    'GST: ${p['tax_rate_pct'] ?? 18}% • Rev Share: ${p['default_revenue_share_pct']}% • '
                    'Limits: ${p['max_institutes']} inst / ${p['max_students'] ?? 5000} students',
                  ),
                  trailing: OutlinedButton(
                    onPressed: () => _openPlanDialog(existing: p),
                    child: const Text('Edit Version'),
                  ),
                ),
              ),
          const SizedBox(height: 18),
          const Text('Immutable Plan Version History',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (_planVersions.isEmpty)
            const Text('No version snapshots recorded yet.')
          else
            for (final v in _planVersions.take(20))
              ListTile(
                dense: true,
                leading: const Icon(Icons.history_rounded, size: 18),
                title: Text('${v['plan_code']} • v${v['version_number']}'),
                subtitle: Text('${v['change_summary'] ?? ''} • ${v['created_at']}'),
              ),
        ],
      ),
    );
  }

  Future<void> _openPlanDialog({Map<String, dynamic>? existing}) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PlanUpsertDialog(existing: existing),
    );
    if (payload == null) return;
    try {
      await ApiService().post('/v1/admin/partners/plans', payload);
      if (!mounted) return;
      showMasterToast(context, 'Plan version saved.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 6 — Payments & Reconciliation
  // -------------------------------------------------------------------------
  Widget _buildPaymentsTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('payments', _reloadPayments),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppSearchableDropdown<String>.fromMenuItems(
              value: _paymentStatusFilter,
              compact: true,
              hint: 'Payment Status',
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All Payments')),
                DropdownMenuItem(value: 'pending', child: Text('Pending')),
                DropdownMenuItem(
                    value: 'pending_verification',
                    child: Text('Pending Verification')),
                DropdownMenuItem(value: 'successful', child: Text('Successful')),
                DropdownMenuItem(value: 'failed', child: Text('Failed')),
                DropdownMenuItem(value: 'refunded', child: Text('Refunded')),
                DropdownMenuItem(
                    value: 'partially_refunded',
                    child: Text('Partially Refunded')),
              ],
              onChanged: (v) {
                setState(() => _paymentStatusFilter = v ?? 'all');
                _reloadPayments();
              },
            ),
            ElevatedButton.icon(
              onPressed: _reloadPayments,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Reload'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _payments.isEmpty
              ? const Center(child: Text('No partner payment transactions logged yet.'))
              : ListView.separated(
                  itemCount: _payments.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = _payments[i];
                    final status = '${p['status'] ?? 'pending'}';
                    final refId = '${p['gateway_payment_id'] ?? p['gateway_order_id'] ?? p['upi_reference'] ?? 'N/A'}';
                    return Card(
                      child: ListTile(
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${p['transaction_ref']} • ${PartnerOnboardingSession.formatInr((p['total_amount'] as num?) ?? 0)}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            _statusChip(status),
                          ],
                        ),
                        subtitle: Text(
                          '${p['application_code']} (${p['applicant_name'] ?? ''}) • ${p['payment_method']} (${p['gateway_name']}) • Ref: $refId\n'
                          'Base: ${PartnerOnboardingSession.formatInr((p['base_amount'] as num?) ?? 0)} • Tax: ${PartnerOnboardingSession.formatInr((p['tax_amount'] as num?) ?? 0)} • Refunded: ${PartnerOnboardingSession.formatInr((p['refund_amount'] as num?) ?? 0)}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            if (status != 'successful' && status != 'refunded') ...[
                              OutlinedButton(
                                onPressed: () =>
                                    _openPaymentReconcileDialog(p, 'fail'),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.red),
                                child: const Text('Mark Failed'),
                              ),
                              ElevatedButton(
                                onPressed: () =>
                                    _openPaymentReconcileDialog(p, 'verify'),
                                child: const Text('Verify & Activate'),
                              ),
                            ] else if (status == 'successful')
                              OutlinedButton(
                                onPressed: () =>
                                    _openPaymentReconcileDialog(p, 'refund'),
                                child: const Text('Record Refund'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openPaymentReconcileDialog(
    Map<String, dynamic> payment,
    String initialAction,
  ) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PaymentReconcileDialog(
        payment: payment,
        initialAction: initialAction,
      ),
    );
    if (res == null) return;
    try {
      await ApiService().post(
        '/v1/admin/partners/payments/${payment['id']}/reconcile',
        res,
      );
      if (!mounted) return;
      showMasterToast(context, 'Payment action (${res['action']}) processed.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 7 — Partner Activation Console & Provisioning Outbox
  // -------------------------------------------------------------------------
  Widget _buildActivationTab(ColorScheme cs) {
    final ready = _apps.where((a) {
      final st = '${a['status'] ?? ''}';
      if (st == 'DRAFT') return false;
      if (_activationFilter == 'pending') return st != 'ACTIVE';
      if (_activationFilter == 'active') return st == 'ACTIVE';
      return true;
    }).toList();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionBanner('outbox', _reloadOutbox),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'pending', label: Text('Awaiting Activation')),
                  ButtonSegment(value: 'active', label: Text('Active Partners')),
                  ButtonSegment(value: 'all', label: Text('All Non-Draft')),
                ],
                selected: {_activationFilter},
                onSelectionChanged: (s) =>
                    setState(() => _activationFilter = s.first),
              ),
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
                          final processed =
                              (res['data']?['processed'] ?? 0).toString();
                          showMasterToast(
                            context,
                            'Provisioning outbox processed $processed item(s).',
                          );
                          await _reloadOutbox();
                        } catch (e) {
                          if (mounted) {
                            showMasterToast(context, e.toString(), isError: true);
                          }
                        } finally {
                          if (mounted) setState(() => _retryingOutbox = false);
                        }
                      },
                icon: const Icon(Icons.replay_rounded, size: 17),
                label: Text(_retryingOutbox
                    ? 'Retrying Outbox...'
                    : 'Retry Provisioning Outbox'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ready.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                    child: Text('No applications match the selected activation filter.')),
              ),
            )
          else
            for (final a in ready)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${a['application_code']} • ${a['applicant_name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      _statusChip('${a['status'] ?? ''}'),
                    ],
                  ),
                  subtitle: Text(
                    'Email Verified: ${a['email_verified']} • Mobile Verified: ${a['phone_verified']} • '
                    'KYC: ${a['kyc_status'] ?? 'pending'} • Funding: ${a['funding_type']}',
                  ),
                  trailing: '${a['status']}' == 'ACTIVE'
                      ? ElevatedButton(
                          onPressed: () =>
                              context.go('/platform/institutes/${a['partner_id']}'),
                          child: const Text('Manage Partner'),
                        )
                      : ElevatedButton.icon(
                          onPressed: () async {
                            try {
                              await ApiService().post(
                                '/v1/admin/partners/activation/${a['id']}',
                                {},
                              );
                              if (!mounted) return;
                              showMasterToast(
                                  context, 'Partner activated idempotently.');
                              _loadAll();
                            } catch (e) {
                              if (mounted) {
                                showMasterToast(context, e.toString(),
                                    isError: true);
                              }
                            }
                          },
                          icon: const Icon(Icons.bolt_rounded, size: 17),
                          label: const Text('Activate Now'),
                        ),
                ),
              ),
          const SizedBox(height: 18),
          const Text(
            'Provisioning Outbox Queue',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_outbox.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No provisioning outbox tasks recorded.'),
              ),
            )
          else
            for (final o in _outbox.take(30))
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${o['task_type'] ?? 'sync'} • Partner ${o['partner_id'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      _statusChip('${o['status'] ?? 'pending'}'),
                    ],
                  ),
                  subtitle: Text(
                    'Attempts: ${o['attempts'] ?? 0} • ${o['last_error'] ?? 'OK'} • ${o['updated_at'] ?? o['created_at'] ?? ''}',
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionBanner('settings', _loadAll),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Partner Activation Prerequisites & Payment Config',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _vpaCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Merchant UPI VPA',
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
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _supportEmailCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Partner Desk Support Email',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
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
                                  'gst_rate_pct':
                                      double.tryParse(_gstCtrl.text.trim()) ?? 18,
                                  'loan_review_sla_days':
                                      int.tryParse(_slaCtrl.text.trim()) ?? 3,
                                  'support_phone': _supportPhoneCtrl.text.trim(),
                                  'support_email': _supportEmailCtrl.text.trim(),
                                },
                              );
                              if (!mounted) return;
                              showMasterToast(context, 'Settings saved.');
                              _loadAll();
                            } catch (e) {
                              if (mounted) {
                                showMasterToast(context, e.toString(),
                                    isError: true);
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _savingSettings = false);
                              }
                            }
                          },
                    icon: const Icon(Icons.save_rounded, size: 17),
                    label: Text(
                        _savingSettings ? 'Saving...' : 'Save Onboarding Config'),
                  ),
                ],
              ),
            ),
          ),
          if (_settingsRows.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'All Stored Partner Configuration Keys',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            for (final row in _settingsRows)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${row['config_key']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${row['description'] ?? ''}\n${jsonEncode(row['config_value'])}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  trailing: OutlinedButton(
                    onPressed: () => _openJsonSettingDialog(row),
                    child: const Text('Edit JSON'),
                  ),
                ),
              ),
          ],
        ],
      ),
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
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 9 — Audit Logs & Authenticated CSV Reports Export
  // -------------------------------------------------------------------------
  Widget _buildAuditReportsTab(ColorScheme cs) {
    final q = _auditSearch.text.trim().toLowerCase();
    final filteredLogs = _auditLogs.where((log) {
      if (q.isEmpty) return true;
      return '${log['application_code'] ?? ''} ${log['actor_email'] ?? ''} ${log['new_status'] ?? ''} ${log['reason'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionBanner('audit', _loadAll),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                controller: _auditSearch,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Filter by app code, actor, status...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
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
                        showMasterToast(
                            context, 'Partner applications CSV downloaded.');
                      } catch (e) {
                        if (mounted) {
                          showMasterToast(context, e.toString(), isError: true);
                        }
                      } finally {
                        if (mounted) setState(() => _exportingCsv = false);
                      }
                    },
              icon: const Icon(Icons.download_rounded, size: 17),
              label: Text(_exportingCsv
                  ? 'Downloading CSV...'
                  : 'Download Applications CSV'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: filteredLogs.isEmpty
              ? const Center(child: Text('No partner status audit transitions yet.'))
              : ListView.separated(
                  itemCount: filteredLogs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final log = filteredLogs[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.history_rounded),
                        title: Text(
                          '${log['application_code']} • ${log['previous_status'] ?? 'INIT'} → ${log['new_status']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${log['actor_email']} (${log['actor_role']}) • ${log['reason']}\n${log['created_at']}',
                        ),
                        isThreeLine: true,
                      ),
                    );
                  },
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
                              leading: const Icon(Icons.description_outlined, size: 18),
                              title: Text('${d['document_type'] ?? d['file_name'] ?? 'Document'}'),
                              subtitle: Text('${d['file_name'] ?? ''} • ${d['verification_status'] ?? ''}'),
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

class _PlanUpsertDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _PlanUpsertDialog({this.existing});

  @override
  State<_PlanUpsertDialog> createState() => _PlanUpsertDialogState();
}

class _PlanUpsertDialogState extends State<_PlanUpsertDialog> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _oneTimeCtrl;
  late final TextEditingController _monthlyCtrl;
  late final TextEditingController _annualCtrl;
  late final TextEditingController _taxCtrl;
  late final TextEditingController _revCtrl;
  late final TextEditingController _instCtrl;
  late final TextEditingController _studCtrl;
  late final TextEditingController _supportCtrl;
  late final TextEditingController _summaryCtrl;
  late String _tier;
  late bool _isRecommended;
  late bool _isActive;
  late bool _exclusiveZoneEligible;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _codeCtrl = TextEditingController(text: '${e?['code'] ?? ''}');
    _nameCtrl = TextEditingController(text: '${e?['name'] ?? ''}');
    _descCtrl = TextEditingController(text: '${e?['description'] ?? ''}');
    _oneTimeCtrl = TextEditingController(text: '${e?['one_time_fee'] ?? 99000}');
    _monthlyCtrl = TextEditingController(text: '${e?['monthly_fee'] ?? 4999}');
    _annualCtrl = TextEditingController(text: '${e?['annual_fee'] ?? 49990}');
    _taxCtrl = TextEditingController(text: '${e?['tax_rate_pct'] ?? 18}');
    _revCtrl = TextEditingController(
        text: '${e?['default_revenue_share_pct'] ?? 15}');
    _instCtrl = TextEditingController(text: '${e?['max_institutes'] ?? 25}');
    _studCtrl = TextEditingController(text: '${e?['max_students'] ?? 15000}');
    _supportCtrl = TextEditingController(
        text: '${e?['support_level'] ?? 'Priority Support'}');
    _summaryCtrl =
        TextEditingController(text: 'Updated pricing/limits by Admin');
    _tier = '${e?['plan_tier'] ?? 'standard'}';
    _isRecommended = e?['is_recommended'] == true;
    _isActive = e?['is_active'] != false;
    _exclusiveZoneEligible = e?['exclusive_zone_eligible'] != false;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _oneTimeCtrl.dispose();
    _monthlyCtrl.dispose();
    _annualCtrl.dispose();
    _taxCtrl.dispose();
    _revCtrl.dispose();
    _instCtrl.dispose();
    _studCtrl.dispose();
    _supportCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Create Partner Plan'
          : 'Update & Version Plan'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: _codeCtrl,
                  enabled: widget.existing == null,
                  decoration: const InputDecoration(labelText: 'Plan Code *')),
              const SizedBox(height: 8),
              TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Plan Name *')),
              const SizedBox(height: 8),
              TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(labelText: 'Description')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                        controller: _oneTimeCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'One-Time Fee (INR) *')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: _taxCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'GST %')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                        controller: _monthlyCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Monthly Fee (INR)')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: _annualCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Annual Fee (INR)')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                        controller: _revCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Revenue Share %')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: _instCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Max Institutes')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                        controller: _studCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Max Students')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                  controller: _supportCtrl,
                  decoration: const InputDecoration(labelText: 'Support Level')),
              const SizedBox(height: 8),
              TextField(
                  controller: _summaryCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Version Change Summary *')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Exclusive Zone Eligible'),
                value: _exclusiveZoneEligible,
                onChanged: (v) => setState(() => _exclusiveZoneEligible = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Recommended Plan'),
                value: _isRecommended,
                onChanged: (v) => setState(() => _isRecommended = v),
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
              'code': _codeCtrl.text.trim(),
              'name': _nameCtrl.text.trim(),
              'description': _descCtrl.text.trim(),
              'plan_tier': _tier,
              'one_time_fee': double.tryParse(_oneTimeCtrl.text.trim()) ?? 99000.0,
              'monthly_fee': double.tryParse(_monthlyCtrl.text.trim()) ?? 4999.0,
              'annual_fee': double.tryParse(_annualCtrl.text.trim()) ?? 49990.0,
              'tax_rate_pct': double.tryParse(_taxCtrl.text.trim()) ?? 18.0,
              'default_revenue_share_pct':
                  double.tryParse(_revCtrl.text.trim()) ?? 15.0,
              'max_institutes': int.tryParse(_instCtrl.text.trim()) ?? 25,
              'max_students': int.tryParse(_studCtrl.text.trim()) ?? 15000,
              'support_level': _supportCtrl.text.trim(),
              'exclusive_zone_eligible': _exclusiveZoneEligible,
              'is_recommended': _isRecommended,
              'is_active': _isActive,
              'change_summary': _summaryCtrl.text.trim(),
            });
          },
          child: const Text('Save Version'),
        ),
      ],
    );
  }
}

class _PaymentReconcileDialog extends StatefulWidget {
  final Map<String, dynamic> payment;
  final String initialAction;
  const _PaymentReconcileDialog({
    required this.payment,
    required this.initialAction,
  });

  @override
  State<_PaymentReconcileDialog> createState() =>
      _PaymentReconcileDialogState();
}

class _PaymentReconcileDialogState extends State<_PaymentReconcileDialog> {
  late String _action;
  late final TextEditingController _refCtrl;
  late final TextEditingController _amtCtrl;
  final _reasonCtrl =
      TextEditingController(text: 'Admin reconciliation from Partner Hub');

  @override
  void initState() {
    super.initState();
    _action = widget.initialAction;
    _refCtrl = TextEditingController(
      text:
          '${widget.payment['gateway_payment_id'] ?? widget.payment['transaction_ref'] ?? ''}',
    );
    _amtCtrl = TextEditingController(
      text: '${widget.payment['total_amount'] ?? 0}',
    );
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    _amtCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Reconcile ${widget.payment['transaction_ref']}'),
      content: SizedBox(
        width: 450,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSearchableDropdownFormField<String>.fromMenuItems(
              initialValue: _action,
              decoration: const InputDecoration(labelText: 'Action'),
              items: const [
                DropdownMenuItem(
                    value: 'verify', child: Text('Verify & Activate Partner')),
                DropdownMenuItem(value: 'fail', child: Text('Mark Failed')),
                DropdownMenuItem(value: 'refund', child: Text('Full Refund')),
                DropdownMenuItem(
                    value: 'partial_refund', child: Text('Partial Refund')),
              ],
              onChanged: (v) => setState(() => _action = v ?? 'verify'),
            ),
            const SizedBox(height: 10),
            if (_action == 'verify') ...[
              TextField(
                controller: _refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Gateway / UTR Reference',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (_action == 'partial_refund') ...[
              TextField(
                controller: _amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Partial Refund Amount (INR)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Audit Reason',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, {
            'action': _action,
            if (_refCtrl.text.trim().isNotEmpty)
              'reference': _refCtrl.text.trim(),
            if (_action == 'partial_refund')
              'refund_amount': double.tryParse(_amtCtrl.text.trim()) ?? 0.0,
            'reason': _reasonCtrl.text.trim(),
          }),
          child: const Text('Submit'),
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
