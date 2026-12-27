import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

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
  String? _error;

  // Data stores
  Map<String, dynamic> _dash = {};
  List<Map<String, dynamic>> _apps = [];
  List<Map<String, dynamic>> _kycRows = [];
  List<Map<String, dynamic>> _loans = [];
  List<Map<String, dynamic>> _zones = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _planVersions = [];
  List<Map<String, dynamic>> _payments = [];
  Map<String, dynamic> _settings = {};
  List<Map<String, dynamic>> _auditLogs = [];

  // Application filters
  final _appSearch = TextEditingController();
  String _appRegFilter = 'all';
  String _appFundFilter = 'all';
  String _appStatusFilter = 'all';

  // Settings controllers
  final _vpaCtrl = TextEditingController(text: 'edushamiit.partner@upi');
  final _gstCtrl = TextEditingController(text: '18');
  final _slaCtrl = TextEditingController(text: '3');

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

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = MasterApiService();
    try {
      await SystemLookupService.instance
          .ensureLoaded(platformMode: true)
          .catchError((_) {});
      final results = await Future.wait([
        api.get('/api/v1/admin/partners/dashboard'),
        api.get('/api/v1/admin/partners/applications', query: {
          if (_appSearch.text.trim().isNotEmpty) 'search': _appSearch.text.trim(),
          if (_appRegFilter != 'all') 'registration_type': _appRegFilter,
          if (_appFundFilter != 'all') 'funding_type': _appFundFilter,
          if (_appStatusFilter != 'all') 'status': _appStatusFilter,
        }),
        api.get('/api/v1/admin/partners/kyc'),
        api.get('/api/v1/admin/partners/loans'),
        api.get('/api/v1/admin/partners/zones'),
        api.get('/api/v1/admin/partners/plans'),
        api.get('/api/v1/admin/partners/payments'),
        api.get('/api/v1/admin/partners/settings'),
        api.get('/api/v1/admin/partners/audit-logs'),
      ]);
      if (!mounted) return;
      _dash = (results[0]['data'] as Map?)?.cast<String, dynamic>() ?? {};
      final appData = (results[1]['data'] as Map?)?.cast<String, dynamic>() ?? {};
      _apps = _castList(appData['rows']);
      _kycRows = _castList(results[2]['data']);
      _loans = _castList(results[3]['data']);
      _zones = _castList(results[4]['data']);
      final plData = (results[5]['data'] as Map?)?.cast<String, dynamic>() ?? {};
      _plans = _castList(plData['plans']);
      _planVersions = _castList(plData['versions']);
      _payments = _castList(results[6]['data']);
      _settings = (results[7]['data'] as Map?)?.cast<String, dynamic>() ?? {};
      _auditLogs = _castList(results[8]['data']);
      final prereq =
          (_settings['activation_prerequisites'] as Map?)?.cast<String, dynamic>() ?? {};
      _vpaCtrl.text = '${prereq['upi_vpa'] ?? 'edushamiit.partner@upi'}';
      _gstCtrl.text = '${prereq['gst_rate_pct'] ?? 18}';
      _slaCtrl.text = '${prereq['loan_review_sla_days'] ?? 3}';
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _castList(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  Future<void> _reloadApps() async {
    try {
      final res = await MasterApiService().get(
        '/api/v1/admin/partners/applications',
        query: {
          if (_appSearch.text.trim().isNotEmpty) 'search': _appSearch.text.trim(),
          if (_appRegFilter != 'all') 'registration_type': _appRegFilter,
          if (_appFundFilter != 'all') 'funding_type': _appFundFilter,
          if (_appStatusFilter != 'all') 'status': _appStatusFilter,
        },
      );
      if (!mounted) return;
      final d = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
      setState(() => _apps = _castList(d['rows']));
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _appSearch.dispose();
    _vpaCtrl.dispose();
    _gstCtrl.dispose();
    _slaCtrl.dispose();
    super.dispose();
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
          // Header Strip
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
                : (_error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: TextStyle(color: cs.error)),
                            const SizedBox(height: 10),
                            ElevatedButton(
                                onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        ),
                      )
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
                      )),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Tab 0 — Dashboard KPIs & Charts
  // -------------------------------------------------------------------------
  Widget _buildDashboardTab(ColorScheme cs) {
    final kpis = (_dash['kpis'] as Map?)?.cast<String, dynamic>() ?? {};
    final trend = _castList(_dash['daily_trend']);
    final planDist = _castList(_dash['plan_distribution']);
    final geoDist = _castList(_dash['geo_distribution']);

    final metricCards = [
      ('Total Partners', '${kpis['total_partners'] ?? 0}', Icons.groups_rounded, Colors.indigo),
      ('Active Partners', '${kpis['active_partners'] ?? 0}', Icons.verified_rounded, Colors.green),
      ('Suspended Partners', '${kpis['suspended_partners'] ?? 0}', Icons.pause_circle_outline, Colors.orange),
      ('Pending Applications', '${kpis['pending_applications'] ?? 0}', Icons.pending_actions_rounded, Colors.deepPurple),
      ('Under KYC Review', '${kpis['under_kyc_verification'] ?? 0}', Icons.badge_outlined, Colors.teal),
      ('Pending Loans', '${kpis['pending_loan_applications'] ?? 0}', Icons.account_balance_rounded, Colors.amber),
      ('Approved Loans', '${kpis['approved_loans'] ?? 0}', Icons.check_circle_outline, Colors.lightGreen),
      ('Rejected Apps', '${kpis['rejected_applications'] ?? 0}', Icons.cancel_outlined, Colors.redAccent),
      ('Pending Payments', '${kpis['pending_payments'] ?? 0}', Icons.hourglass_top_rounded, Colors.cyan),
      ('Partner Revenue', PartnerOnboardingSession.formatInr((kpis['total_partner_revenue'] as num?) ?? 0), Icons.currency_rupee_rounded, Colors.purple),
      ('Zone Occupancy', '${kpis['zones_assigned'] ?? 0} / ${kpis['total_zones'] ?? 0}', Icons.map_outlined, Colors.blue),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: metricCards
                .map(
                  (m) => SizedBox(
                    width: 215,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(m.$3, color: m.$4, size: 22),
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
                height: 270,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '14-Day Applications & Activations Trend',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: BarChart(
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
                                      if (i < 0 || i >= trend.length || i % 3 != 0) {
                                        return const SizedBox.shrink();
                                      }
                                      return Text('${trend[i]['day']}',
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
                                        toY: ((trend[i]['applications'] as num?) ?? 0)
                                            .toDouble(),
                                        color: cs.primary,
                                        width: 8,
                                      ),
                                      BarChartRodData(
                                        toY: ((trend[i]['activations'] as num?) ?? 0)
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
                width: 360,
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
                              title: Text('${p['plan_code']}'),
                              trailing: Text(
                                '${p['count']} (${PartnerOnboardingSession.formatInr((p['pipeline_value'] as num?) ?? 0)})',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                        const Divider(),
                        const Text('Geographic Distribution',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        for (final g in geoDist.take(5))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${g['region']}'),
                            trailing: Text('${g['count']}'),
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

  // -------------------------------------------------------------------------
  // Tab 1 — Applications Queue + Review Dialog
  // -------------------------------------------------------------------------
  Widget _buildApplicationsTab(ColorScheme cs) {
    return Column(
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                controller: _appSearch,
                onSubmitted: (_) => _reloadApps(),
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
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Types')),
                ...SystemLookupService.instance
                    .cachedOptions('PARTNER_REG_TYPE', platformMode: true)
                    .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))),
              ],
              onChanged: (v) {
                setState(() => _appRegFilter = v ?? 'all');
                _reloadApps();
              },
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _appFundFilter,
              compact: true,
              hint: 'Funding Type',
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Funding')),
                ...SystemLookupService.instance
                    .cachedOptions('PARTNER_FUNDING_TYPE', platformMode: true)
                    .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))),
              ],
              onChanged: (v) {
                setState(() => _appFundFilter = v ?? 'all');
                _reloadApps();
              },
            ),
            AppSearchableDropdown<String>.fromMenuItems(
              value: _appStatusFilter,
              compact: true,
              hint: 'Application Status',
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Statuses')),
                ...SystemLookupService.instance
                    .cachedOptions('PARTNER_APPLICATION_STATUS', platformMode: true)
                    .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label))),
              ],
              onChanged: (v) {
                setState(() => _appStatusFilter = v ?? 'all');
                _reloadApps();
              },
            ),
            ElevatedButton(onPressed: _reloadApps, child: const Text('Apply Filters')),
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
                    return Card(
                      child: ListTile(
                        title: Text(
                          '${a['application_code']} • ${a['applicant_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${a['registration_type']} • ${a['funding_type']} • ${a['plan_code'] ?? 'No Plan'} • ${a['zone_summary'] ?? 'No Zone'}\n${a['email']} • Status: ${a['status']}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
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
      ],
    );
  }

  Future<void> _openAppReviewDialog(Map<String, dynamic> app) async {
    final commentCtrl =
        TextEditingController(text: '${app['public_review_comment'] ?? ''}');
    final notesCtrl =
        TextEditingController(text: '${app['internal_notes'] ?? ''}');
    final missingCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Review ${app['application_code']}'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: commentCtrl,
                decoration: const InputDecoration(
                    labelText: 'Public Comment (Visible to Applicant)',
                    border: OutlineInputBorder()),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                    labelText: 'Internal Reviewer Notes (Admin Only)',
                    border: OutlineInputBorder()),
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: missingCtrl,
                decoration: const InputDecoration(
                    labelText: 'Missing Info / Document Request (if requesting info)',
                    border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          TextButton(
            onPressed: () async {
              await _submitAppAction('${app['id']}', 'request_info',
                  commentCtrl.text, notesCtrl.text,
                  missing: missingCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Request Info'),
          ),
          TextButton(
            onPressed: () async {
              await _submitAppAction(
                  '${app['id']}', 'reject', commentCtrl.text, notesCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Reject'),
          ),
          ElevatedButton(
            onPressed: () async {
              await _submitAppAction(
                  '${app['id']}', 'approve', commentCtrl.text, notesCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Approve'),
          ),
        ],
      ),
    );
  }

  Future<void> _submitAppAction(
    String appId,
    String action,
    String pubComment,
    String intNotes, {
    String? missing,
  }) async {
    try {
      await MasterApiService().post('/api/v1/admin/partners/applications/$appId/review', {
        'action': action,
        'public_comment': pubComment.trim(),
        'internal_notes': intNotes.trim(),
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
    if (_kycRows.isEmpty) {
      return const Center(child: Text('No KYC verification records found.'));
    }
    return ListView.separated(
      itemCount: _kycRows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final k = _kycRows[i];
        return Card(
          child: ListTile(
            title: Text(
              '${k['application_code']} • ${k['applicant_name']} (${k['registration_type']})',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'PAN: ${k['pan_masked']} • Aadhaar: XXXX-${k['aadhaar_last4']} • GSTIN: ${k['gstin'] ?? 'N/A'}\nStatus: ${k['verification_status']}',
            ),
            isThreeLine: true,
            trailing: Wrap(
              spacing: 6,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      _decideKyc('${k['id']}', 'request_document'),
                  child: const Text('Request Doc'),
                ),
                OutlinedButton(
                  onPressed: () => _decideKyc('${k['id']}', 'reject'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Reject'),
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
    );
  }

  Future<void> _decideKyc(String kycId, String action) async {
    try {
      await MasterApiService().post('/api/v1/admin/partners/kyc/$kycId/decision', {
        'action': action,
        'public_notes': 'KYC updated ($action) by Admin',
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
    if (_loans.isEmpty) {
      return const Center(child: Text('No partner loan applications submitted.'));
    }
    return ListView.separated(
      itemCount: _loans.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final l = _loans[i];
        return Card(
          child: ListTile(
            title: Text(
              '${l['loan_reference']} • ${l['applicant_name']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Plan: ${l['plan_code']} • Zone: ${l['zone_summary']}\nFinancing: ${PartnerOnboardingSession.formatInr((l['requested_financing_amount'] as num?) ?? 0)} • Status: ${l['status']}',
            ),
            isThreeLine: true,
            trailing: Wrap(
              spacing: 6,
              children: [
                OutlinedButton(
                  onPressed: () => _decideLoan(l, 'request_documents'),
                  child: const Text('Req Docs'),
                ),
                OutlinedButton(
                  onPressed: () => _decideLoan(l, 'reject'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Reject'),
                ),
                ElevatedButton(
                  onPressed: () => _decideLoan(l, 'approve'),
                  child: const Text('Approve Loan'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _decideLoan(Map<String, dynamic> loan, String action) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Loan Action ($action): ${loan['loan_reference']}'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Public Comment / Document Request',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await MasterApiService().post('/api/v1/admin/partners/loans/${loan['id']}/decision', {
        'action': action,
        'public_comment': ctrl.text.trim().isNotEmpty
            ? ctrl.text.trim()
            : 'Loan decision: $action',
      });
      if (!mounted) return;
      showMasterToast(context, 'Loan updated ($action).');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 4 — Zone Management
  // -------------------------------------------------------------------------
  Widget _buildZonesTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: ElevatedButton.icon(
            onPressed: () => _openZoneDialog(),
            icon: const Icon(Icons.add_location_alt_rounded, size: 17),
            label: const Text('Create / Edit Zone'),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _zones.isEmpty
              ? const Center(child: Text('No partner territories configured.'))
              : ListView.separated(
                  itemCount: _zones.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final z = _zones[i];
                    return Card(
                      child: ListTile(
                        title: Text(
                          '${z['zone_code']} • ${z['zone_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${z['zone_type']} • ${z['country']}, ${z['state']} ${z['pincode']} • Radius: ${z['coverage_radius_km']}km • Status: ${z['availability_status']}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              PartnerOnboardingSession.formatInr(
                                  (z['zone_surcharge'] as num?) ?? 0),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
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
    final codeCtrl = TextEditingController(text: '${existing?['zone_code'] ?? ''}');
    final nameCtrl = TextEditingController(text: '${existing?['zone_name'] ?? ''}');
    final countryCtrl = TextEditingController(text: '${existing?['country'] ?? 'India'}');
    final stateCtrl = TextEditingController(text: '${existing?['state'] ?? ''}');
    final distCtrl = TextEditingController(text: '${existing?['district'] ?? ''}');
    final pinCtrl = TextEditingController(text: '${existing?['pincode'] ?? ''}');
    final surCtrl = TextEditingController(text: '${existing?['zone_surcharge'] ?? 0}');
    final reasonCtrl = TextEditingController();
    String zType = '${existing?['zone_type'] ?? 'domestic'}';
    String avail = '${existing?['availability_status'] ?? 'available'}';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Create Zone' : 'Edit Zone'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(labelText: 'Zone Code *')),
                  TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Zone Name *')),
                  AppSearchableDropdownFormField<String>.fromMenuItems(
                    initialValue: zType,
                    decoration: const InputDecoration(labelText: 'Zone Type'),
                    items: SystemLookupService.instance
                        .cachedOptions('PARTNER_ZONE_TYPE', platformMode: true)
                        .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label)))
                        .toList(),
                    onChanged: (v) => setD(() => zType = v ?? 'domestic'),
                  ),
                  TextField(
                      controller: countryCtrl,
                      decoration: const InputDecoration(labelText: 'Country')),
                  TextField(
                      controller: stateCtrl,
                      decoration: const InputDecoration(labelText: 'State / Region')),
                  TextField(
                      controller: distCtrl,
                      decoration: const InputDecoration(labelText: 'District / City')),
                  TextField(
                      controller: pinCtrl,
                      decoration: const InputDecoration(labelText: 'Pincode')),
                  TextField(
                      controller: surCtrl,
                      decoration: const InputDecoration(labelText: 'Surcharge INR')),
                  AppSearchableDropdownFormField<String>.fromMenuItems(
                    initialValue: avail,
                    decoration: const InputDecoration(labelText: 'Availability'),
                    items: SystemLookupService.instance
                        .cachedOptions('PARTNER_ZONE_AVAILABILITY', platformMode: true)
                        .map((o) => DropdownMenuItem(value: o.code, child: Text(o.label)))
                        .toList(),
                    onChanged: (v) => setD(() => avail = v ?? 'available'),
                  ),
                  TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Audit / Override Reason (Required for override)')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Zone')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await MasterApiService().post('/api/v1/admin/partners/zones', {
        if (existing?['id'] != null) 'zone_id': '${existing!['id']}',
        'zone_code': codeCtrl.text.trim(),
        'zone_name': nameCtrl.text.trim(),
        'zone_type': zType,
        'country': countryCtrl.text.trim(),
        'state': stateCtrl.text.trim(),
        'district': distCtrl.text.trim(),
        'pincode': pinCtrl.text.trim(),
        'availability_status': avail,
        'zone_surcharge': double.tryParse(surCtrl.text.trim()) ?? 0.0,
        if (reasonCtrl.text.trim().isNotEmpty)
          'override_reason': reasonCtrl.text.trim(),
      });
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
          for (final p in _plans)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  '${p['name']} (${p['code']}) • v${p['version_number'] ?? 1}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'One-Time: ${PartnerOnboardingSession.formatInr((p['one_time_fee'] as num?) ?? 0)} • Rev Share: ${p['default_revenue_share_pct']}% • Max Institutes: ${p['max_institutes']}',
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
          for (final v in _planVersions.take(15))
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
    final codeCtrl = TextEditingController(text: '${existing?['code'] ?? ''}');
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final feeCtrl = TextEditingController(text: '${existing?['one_time_fee'] ?? 99000}');
    final revCtrl = TextEditingController(text: '${existing?['default_revenue_share_pct'] ?? 15}');
    final instCtrl = TextEditingController(text: '${existing?['max_institutes'] ?? 25}');
    final summaryCtrl = TextEditingController(text: 'Updated pricing/limits by Admin');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Create Partner Plan' : 'Update & Version Plan'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Plan Code *')),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Plan Name *')),
              TextField(controller: feeCtrl, decoration: const InputDecoration(labelText: 'One-Time Fee (INR) *')),
              TextField(controller: revCtrl, decoration: const InputDecoration(labelText: 'Revenue Share %')),
              TextField(controller: instCtrl, decoration: const InputDecoration(labelText: 'Max Institutes')),
              TextField(controller: summaryCtrl, decoration: const InputDecoration(labelText: 'Version Change Summary *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Version')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await MasterApiService().post('/api/v1/admin/partners/plans', {
        'code': codeCtrl.text.trim(),
        'name': nameCtrl.text.trim(),
        'one_time_fee': double.tryParse(feeCtrl.text.trim()) ?? 99000.0,
        'default_revenue_share_pct': double.tryParse(revCtrl.text.trim()) ?? 15.0,
        'max_institutes': int.tryParse(instCtrl.text.trim()) ?? 25,
        'change_summary': summaryCtrl.text.trim(),
      });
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
    if (_payments.isEmpty) {
      return const Center(child: Text('No partner payment transactions logged yet.'));
    }
    return ListView.separated(
      itemCount: _payments.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final p = _payments[i];
        return Card(
          child: ListTile(
            title: Text(
              '${p['transaction_ref']} • ${PartnerOnboardingSession.formatInr((p['total_amount'] as num?) ?? 0)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${p['application_code']} • ${p['payment_method']} (${p['gateway_name']}) • UTR: ${p['upi_reference'] ?? 'N/A'}\nStatus: ${p['status']}',
            ),
            isThreeLine: true,
            trailing: p['status'] != 'successful'
                ? ElevatedButton(
                    onPressed: () => _reconcilePayment('${p['id']}', 'verify'),
                    child: const Text('Verify & Activate'),
                  )
                : OutlinedButton(
                    onPressed: () => _reconcilePayment('${p['id']}', 'refund'),
                    child: const Text('Record Refund'),
                  ),
          ),
        );
      },
    );
  }

  Future<void> _reconcilePayment(String paymentId, String action) async {
    try {
      await MasterApiService().post('/api/v1/admin/partners/payments/$paymentId/reconcile', {
        'action': action,
        'reason': 'Admin $action from Partner Management Hub',
      });
      if (!mounted) return;
      showMasterToast(context, 'Payment action ($action) processed.');
      _loadAll();
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    }
  }

  // -------------------------------------------------------------------------
  // Tab 7 — Partner Activation Console
  // -------------------------------------------------------------------------
  Widget _buildActivationTab(ColorScheme cs) {
    final ready = _apps.where((a) => '${a['status']}' != 'DRAFT').toList();
    if (ready.isEmpty) {
      return const Center(child: Text('No applications awaiting activation.'));
    }
    return ListView.separated(
      itemCount: ready.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final a = ready[i];
        final isActive = '${a['status']}' == 'ACTIVE';
        return Card(
          child: ListTile(
            title: Text(
              '${a['application_code']} • ${a['applicant_name']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Email Verified: ${a['email_verified']} • Mobile Verified: ${a['phone_verified']} • Funding: ${a['funding_type']} • Status: ${a['status']}',
            ),
            trailing: isActive
                ? ElevatedButton(
                    onPressed: () =>
                        context.go('/platform/institutes/${a['partner_id']}'),
                    child: const Text('Manage Partner'),
                  )
                : ElevatedButton.icon(
                    onPressed: () async {
                      try {
                        await MasterApiService().post(
                          '/api/v1/admin/partners/activation/${a['id']}',
                          {},
                        );
                        if (!mounted) return;
                        showMasterToast(context, 'Partner activated idempotently.');
                        _loadAll();
                      } catch (e) {
                        if (mounted) {
                          showMasterToast(context, e.toString(), isError: true);
                        }
                      }
                    },
                    icon: const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('Activate Now'),
                  ),
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------------
  // Tab 8 — Partner Onboarding Settings
  // -------------------------------------------------------------------------
  Widget _buildSettingsTab(ColorScheme cs) {
    final prereq =
        (_settings['activation_prerequisites'] as Map?)?.cast<String, dynamic>() ?? {};

    return SingleChildScrollView(
      child: Card(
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
                      labelText: 'Merchant UPI VPA', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(
                  controller: _gstCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Default GST Rate (%)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(
                  controller: _slaCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Loan Review SLA (Days)', border: OutlineInputBorder())),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await MasterApiService().put(
                      '/api/v1/admin/partners/settings/activation_prerequisites',
                      {
                        ...prereq,
                        'upi_vpa': _vpaCtrl.text.trim(),
                        'gst_rate_pct': double.tryParse(_gstCtrl.text.trim()) ?? 18,
                        'loan_review_sla_days': int.tryParse(_slaCtrl.text.trim()) ?? 3,
                      },
                    );
                    if (!mounted) return;
                    showMasterToast(context, 'Settings saved.');
                    _loadAll();
                  } catch (e) {
                    if (mounted) {
                      showMasterToast(context, e.toString(), isError: true);
                    }
                  }
                },
                child: const Text('Save Onboarding Config'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Tab 9 — Audit Logs & Reports CSV Export
  // -------------------------------------------------------------------------
  Widget _buildAuditReportsTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: ElevatedButton.icon(
            onPressed: () {
              final base = MasterConfig.baseUrl.replaceAll(RegExp(r'/+$'), '');
              launchUrl(
                Uri.parse('$base/api/v1/admin/partners/reports/export'),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.download_rounded, size: 17),
            label: const Text('Download Applications CSV'),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _auditLogs.isEmpty
              ? const Center(child: Text('No partner status audit transitions yet.'))
              : ListView.separated(
                  itemCount: _auditLogs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final log = _auditLogs[i];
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
