import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';


import '../platform_providers.dart';

import 'platform_compliance_dialogs.dart';

class PlatformComplianceScreen extends ConsumerStatefulWidget {
  final int initialTab;
  final int? initialSubTab;
  const PlatformComplianceScreen({super.key, this.initialTab = 0, this.initialSubTab});

  @override
  ConsumerState<PlatformComplianceScreen> createState() =>
      _PlatformComplianceScreenState();
}

class _PlatformComplianceScreenState
    extends ConsumerState<PlatformComplianceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _kpis = {};
  List<Map<String, dynamic>> _agreements = [];
  List<Map<String, dynamic>> _acceptances = [];
  List<Map<String, dynamic>> _instituteMatrix = [];
  List<Map<String, dynamic>> _dpdpRequests = [];
  List<Map<String, dynamic>> _deletionRequests = [];
  List<Map<String, dynamic>> _retention = [];
  List<Map<String, dynamic>> _retentionExecutions = [];
  List<Map<String, dynamic>> _breaches = [];
  List<Map<String, dynamic>> _subprocessors = [];
  List<Map<String, dynamic>> _ropaRecords = [];
  Map<String, dynamic> _grievanceOfficer = {};
  List<Map<String, dynamic>> _institutes = [];

  // Selection & sub-view state
  String? _selectedAgreementId;
  String? _selectedVersionId;
  int _acceptanceView = 0; // 0: Matrix, 1: Signed Ledger
  int _dpdpView = 0; // 0: DSARs, 1: Erasure Queue
  int _retentionView = 0; // 0: Breaches (72h), 1: Retention Policies, 2: Execution History
  int _govView = 0; // 0: Sub-processors, 1: RoPA

  static const _tabRoutes = [
    '/platform/compliance/documents',
    '/platform/compliance/agreements',
    '/platform/compliance/data-requests',
    '/platform/compliance/retention',
    '/platform/compliance/governance',
  ];

  static const _complianceTabKeys = [
    'platform.compliance.tab.documents.view',
    'platform.compliance.tab.agreements.view',
    'platform.compliance.tab.data_requests.view',
    'platform.compliance.tab.retention.view',
    'platform.compliance.tab.governance.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewComplianceTab(int idx) {
    if (idx < 0 || idx >= _complianceTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_complianceTabKeys[idx]);
  }

  List<int> _visibleComplianceTabs() => [
        for (int i = 0; i < _complianceTabKeys.length; i++)
          if (_canViewComplianceTab(i)) i,
      ];

  int _resolveComplianceTab(int preferred) {
    final clamped = preferred.clamp(0, _tabRoutes.length - 1);
    if (_canViewComplianceTab(clamped)) return clamped;
    final visible = _visibleComplianceTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateCompliance =>
      ref.read(platformAuthProvider).canCreateModule('compliance');
  bool get _canUpdateCompliance =>
      ref.read(platformAuthProvider).canUpdateModule('compliance');
  bool get _canDeleteCompliance =>
      ref.read(platformAuthProvider).canDeleteModule('compliance');

  void _applySubTabSelection(int tab, int? sub) {
    if (sub == null) return;
    switch (tab) {
      case 1:
        _acceptanceView = sub.clamp(0, 1);
        break;
      case 2:
        _dpdpView = sub.clamp(0, 1);
        break;
      case 3:
        _retentionView = sub.clamp(0, 2);
        break;
      case 4:
        _govView = sub.clamp(0, 1);
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    final safeTab = _resolveComplianceTab(widget.initialTab);
    _tabCtrl = TabController(
      length: _tabRoutes.length,
      vsync: this,
      initialIndex: safeTab,
    );
    _applySubTabSelection(safeTab, widget.initialSubTab);
    if (safeTab != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.go(_tabRoutes[safeTab]);
      });
    }
    _tabSyncSub = listenTabSyncForPath('/platform/compliance', (tab) {
      if (!mounted) return;
      final target = _resolveComplianceTab(tab);
      if (_tabCtrl.index != target) _tabCtrl.animateTo(target);
    });
    _load();
  }

  @override
  void didUpdateWidget(PlatformComplianceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final safeTab = _resolveComplianceTab(widget.initialTab);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabCtrl.animateTo(safeTab);
    }
    if (oldWidget.initialSubTab != widget.initialSubTab ||
        oldWidget.initialTab != widget.initialTab) {
      setState(() => _applySubTabSelection(safeTab, widget.initialSubTab));
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    return (raw as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService().get('/platform/compliance', useCache: false);
      if (res['success'] == true && res['data'] is Map) {
        final d = res['data'] as Map;
        final ags = _mapList(d['agreements']);
        String? nextAgId = _selectedAgreementId;
        if (ags.isEmpty) {
          nextAgId = null;
        } else if (nextAgId == null || !ags.any((a) => '${a['id']}' == nextAgId)) {
          nextAgId = '${ags.first['id']}';
        }
        setState(() {
          _kpis = Map<String, dynamic>.from(d['kpis'] as Map? ?? {});
          _agreements = ags;
          _acceptances = _mapList(d['acceptances']);
          _instituteMatrix = _mapList(d['institute_compliance_matrix']);
          _dpdpRequests = _mapList(d['data_access_requests']);
          _deletionRequests = _mapList(d['data_deletion_requests']);
          _retention = _mapList(d['retention_policies']);
          _retentionExecutions = _mapList(d['retention_executions']);
          _breaches = _mapList(d['breach_incidents']);
          _subprocessors = _mapList(d['subprocessors']);
          _ropaRecords = _mapList(d['ropa_records']);
          _grievanceOfficer = Map<String, dynamic>.from(d['grievance_officer'] as Map? ?? {});
          _institutes = _mapList(d['institutes']);
          _selectedAgreementId = nextAgId;
          _selectedVersionId = null;
          _loading = false;
        });
      } else {
        setState(() {
          _loading = false;
          _error = 'Unexpected compliance payload received.';
        });
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _exportCsvPack(String section) async {
    try {
      final buf = StringBuffer();
      buf.writeln('SHAMIIT Platform Legal, DPDP Act 2023 & Governance Compliance Export');
      buf.writeln('Score,${_kpis['compliance_score'] ?? 0}%');
      buf.writeln('Institute Acceptance Rate,${_kpis['institute_acceptance_rate'] ?? 0}%');
      buf.writeln('DPDP Open Requests,${_kpis['dpdp_open_count'] ?? 0}');
      buf.writeln('72h Urgent Breaches,${_kpis['breaches_72h_urgent_count'] ?? 0}');
      buf.writeln('');
      buf.writeln('INSTITUTE COMPLIANCE MATRIX');
      buf.writeln('Institute,Code,Owner Email,Status,Accepted,Required,Pending');
      for (final m in _instituteMatrix) {
        buf.writeln('"${m['institute_name']}","${m['institute_code']}","${m['owner_email']}","${m['compliance_status']}",${m['accepted_mandatory_count']},${m['total_mandatory_count']},${m['pending_count']}');
      }
      buf.writeln('');
      buf.writeln('DPDP DATA RIGHTS (DSAR)');
      buf.writeln('Code,Institute,Subject Email,Subject Type,Right,Guardian Verification,Status,Days Left');
      for (final r in _dpdpRequests) {
        buf.writeln('"${r['request_code']}","${r['institute_name']}","${r['subject_email']}","${r['subject_type']}","${r['request_type']}","${r['guardian_verification_status']}","${r['status']}",${r['days_remaining']}');
      }
      downloadFile(buf.toString(), 'shamiit_dpdp_compliance_$section.csv');
      if (mounted) showPlatformToast(context, 'Compliance audit CSV downloaded.');
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Export failed: $e', isError: true);
    }
  }

  Future<void> _sendReminder(String instituteId, String instituteName, {String? agreementId}) async {
    try {
      final res = await ApiService().post('/platform/compliance/acceptances/remind', {
        'institute_id': instituteId,
        if (agreementId != null) 'agreement_id': agreementId,
      });
      final cnt = res['data']?['missing_count'] ?? 0;
      if (mounted) {
        showPlatformToast(
          context,
          cnt == 0
              ? '$instituteName is already compliant with current agreements.'
              : 'DPDP compliance reminder dispatched to $instituteName ($cnt pending doc(s)).',
        );
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _executeRetention(Map<String, dynamic> policy, {required bool dryRun}) async {
    if (!dryRun) {
      final confirm = await showPlatformConfirmDialog(
        context,
        title: 'Execute Retention Sweep (${policy['policy_code']})',
        message: 'Enforce ${policy['post_expiry_action']} policy on eligible records older than ${policy['retention_days']} days under legal basis "${policy['legal_basis']}"?',
        confirmLabel: 'Execute Sweep',
      );
      if (!confirm) return;
    }
    try {
      final res = await ApiService().post(
        '/platform/compliance/retention-policies/${policy['id']}/execute',
        {'dry_run': dryRun},
      );
      if (mounted) {
        showPlatformToast(context, '${res['data']?['summary'] ?? 'Execution recorded.'}');
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _notifySubprocessorChange(Map<String, dynamic> sp) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Dispatch ${sp['notice_period_days']}-Day Sub-processor Notice',
      message: 'Notify all active institutes of upcoming sub-processor change / review for ${sp['vendor_name']} (${sp['data_region']}) per DPDP DPA Section 8?',
      confirmLabel: 'Send Notice',
      confirmColor: Theme.of(context).colorScheme.primary,
    );
    if (!confirm) return;
    try {
      await ApiService().post('/platform/compliance/subprocessors/${sp['id']}/notify-change', {});
      if (mounted) showPlatformToast(context, 'Sub-processor notice sent to active institutes.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteResource(String title, String message, String endpoint) async {
    final ok = await showPlatformConfirmDialog(context, title: title, message: message, confirmLabel: 'Delete');
    if (!ok) return;
    try {
      await ApiService().delete(endpoint);
      if (mounted) showPlatformToast(context, '$title completed.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkComplianceAction(
    String entity,
    String action,
    List<Map<String, dynamic>> selected, {
    String idField = 'id',
  }) async {
    if (selected.isEmpty) return;
    if (action == 'delete') {
      final ok = await showPlatformConfirmDialog(
        context,
        title: 'Delete ${selected.length} Record(s)?',
        message: 'Permanently delete the selected compliance records?',
        confirmLabel: 'Delete Selected',
        confirmColor: const Color(0xFFEF4444),
      );
      if (!ok) return;
    }
    try {
      await ApiService().post('/platform/compliance/bulk-action', {
        'entity': entity,
        'action': action,
        'ids': selected.map((e) => e[idField] ?? e['id']).toList(),
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} item(s).');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lookups = ref.watch(platformLookupsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final urgentBreaches = (_kpis['breaches_72h_urgent_count'] as num?)?.toInt() ?? 0;

    return PlatformTabbedScaffold(
      loading: _loading && _kpis.isEmpty,
      error: _kpis.isEmpty ? _error : null,
      onRetry: _load,
      headerWidgets: [
                PlatformPageHeader(
                  eyebrow: 'INDIA DPDP ACT 2023 & PARTNER GOVERNANCE',
                  title: 'Partner Legal, Agreements & DPDP Compliance',
                  subtitle:
                      'Reseller clickwrap versioning, partner compliance coverage, DPDP data rights & verifiable consent, 72-hr DPBI breach SLA, retention, RoPA & sub-processors.',
                  icon: Icons.gavel_rounded,
                  onRefresh: _load,
                  isLoading: _loading,
                  actions: [
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: () => _exportCsvPack('overview'),
                      icon: Icons.download_rounded,
                      label: 'Export Trust CSV',
                    ),
                    if (_canCreateCompliance) ...[
                      PlatformPageHeader.secondaryButton(
                        context: context,
                        onPressed: () async {
                          if (await showBreachIncidentDialog(context,
                              lookups: lookups, institutes: _institutes)) {
                            await _load();
                          }
                        },
                        icon: Icons.warning_amber_rounded,
                        label: 'Log Incident',
                      ),
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showDpdpRequestDialog(context,
                              lookups: lookups, institutes: _institutes)) {
                            await _load();
                          }
                        },
                        icon: Icons.privacy_tip_rounded,
                        label: 'New DSAR',
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                _buildKpiStrip(context, primary, isDark),
                if (urgentBreaches > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color:
                              const Color(0xFFDC2626).withValues(alpha: 0.45)),
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(Icons.timer_outlined,
                            color: Color(0xFFDC2626), size: 20),
                        Text(
                          'ACTION REQUIRED (DPDP Sec. 8(6)): $urgentBreaches open incident(s) require Data Protection Board of India (DPBI) & Data Principal notification within the mandatory 72-hour SLA window.',
                          style: GoogleFonts.dmSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFB91C1C)),
                        ),
                        if (_canViewComplianceTab(3))
                          TextButton(
                            onPressed: () =>
                                context.go('/platform/compliance/retention'),
                            child: const Text('Inspect 72h Desk →'),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
      ],
      tabBar: Builder(builder: (context) {
        final visibleTabs = _visibleComplianceTabs();
        if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabCtrl.index)) {
          final fallback = visibleTabs.first;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _tabCtrl.index != fallback) {
              context.go(_tabRoutes[fallback]);
            }
          });
        }
        return PlatformTabBar(
          controller: _tabCtrl,
          visibleIndices: visibleTabs,
          onTap: (idx) {
            if (idx >= 0 && idx < _tabRoutes.length) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) context.go(_tabRoutes[idx]);
              });
            }
          },
          tabs: const [
            PlatformTabItem('Legal Documents & Versions'),
            PlatformTabItem('Partner Acceptances'),
            PlatformTabItem('DPDP & Data Rights'),
            PlatformTabItem('Retention & 72h Breaches'),
            PlatformTabItem('Sub-processors, RoPA & DPO'),
          ],
        );
      }),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _tabCtrl,
        children: [
          _buildDocumentsTab(lookups, isDark, primary),
          _buildAcceptancesTab(lookups, isDark, primary),
          _buildDpdpTab(lookups, isDark, primary),
          _buildRetentionAndBreachTab(lookups, isDark, primary),
          _buildGovernanceTab(lookups, isDark, primary),
        ],
      ),
    );
  }

  Widget _buildKpiStrip(BuildContext context, Color primary, bool isDark) {
    final score = (_kpis['compliance_score'] as num?)?.toInt() ?? 0;
    final acceptanceRate = (_kpis['institute_acceptance_rate'] as num?)?.toDouble() ?? 0.0;
    final acceptedPairs = (_kpis['accepted_pairs'] as num?)?.toInt() ?? 0;
    final requiredPairs = (_kpis['total_required_pairs'] as num?)?.toInt() ?? 0;
    final dpdpOpen = (_kpis['dpdp_open_count'] as num?)?.toInt() ?? 0;
    final dpdpOverdue = (_kpis['dpdp_overdue_count'] as num?)?.toInt() ?? 0;
    final minorsPending = (_kpis['dpdp_minors_pending_consent'] as num?)?.toInt() ?? 0;
    final openBreaches = (_kpis['open_breaches_count'] as num?)?.toInt() ?? 0;
    final urgent72h = (_kpis['breaches_72h_urgent_count'] as num?)?.toInt() ?? 0;
    final subCount = (_kpis['active_subprocessors_count'] as num?)?.toInt() ?? 0;
    final ropaCount = (_kpis['active_ropa_count'] as num?)?.toInt() ?? 0;
    final retCount = (_kpis['active_retention_count'] as num?)?.toInt() ?? 0;

    final scoreColor = score >= 85
        ? const Color(0xFF10B981)
        : score >= 65
            ? const Color(0xFFF59E0B)
            : const Color(0xFFEF4444);

    return LayoutBuilder(
      builder: (ctx, c) {
        final cols = c.maxWidth >= 1150
            ? 5
            : c.maxWidth >= 720
                ? 3
                : 1;
        final width = cols == 1 ? c.maxWidth : (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            SizedBox(
              width: width,
              child: PlatformKpiCard(
                label: 'DPDP Readiness Score',
                value: '$score / 100',
                sublabel: '${_kpis['active_agreements_count'] ?? 0} active agreements',
                icon: Icons.verified_user_rounded,
                color: scoreColor,
              ),
            ),
            SizedBox(
              width: width,
              child: PlatformKpiCard(
                label: 'Institute Acceptance Rate',
                value: '${acceptanceRate.toStringAsFixed(1)}%',
                sublabel: '$acceptedPairs / $requiredPairs mandatory sign-offs',
                icon: Icons.fact_check_rounded,
                color: primary,
              ),
            ),
            SizedBox(
              width: width,
              child: PlatformKpiCard(
                label: 'DPDP Data Rights (30d)',
                value: '$dpdpOpen Open',
                sublabel: '$dpdpOverdue overdue • $minorsPending minor consent',
                icon: Icons.privacy_tip_rounded,
                color: dpdpOverdue > 0 ? const Color(0xFFEF4444) : const Color(0xFF3B82F6),
              ),
            ),
            SizedBox(
              width: width,
              child: PlatformKpiCard(
                label: '72-Hr Breach SLA',
                value: '$openBreaches Active',
                sublabel: urgent72h > 0 ? '$urgent72h DPBI SLA urgent' : '0 DPBI SLA overdue',
                icon: Icons.shield_outlined,
                color: urgent72h > 0 ? const Color(0xFFEF4444) : const Color(0xFF10B981),
              ),
            ),
            SizedBox(
              width: width,
              child: PlatformKpiCard(
                label: 'Trust & RoPA Registry',
                value: '$subCount Vendors',
                sublabel: '$ropaCount RoPA • $retCount retention rules',
                icon: Icons.account_tree_rounded,
                color: const Color(0xFF8B5CF6),
              ),
            ),
          ],
        );
      },
    );
  }

  // --------------------------------------------------------------------------
  // TAB 0: Legal Documents & Version Control (Split Master-Detail)
  // --------------------------------------------------------------------------
  Widget _buildDocumentsTab(PlatformLookupsState lookups, bool isDark, Color primary) {
    Map<String, dynamic>? selected;
    for (final a in _agreements) {
      if ('${a['id']}' == _selectedAgreementId) {
        selected = a;
        break;
      }
    }
    selected ??= _agreements.isNotEmpty ? _agreements.first : null;

    final grid = CommonGrid<Map<String, dynamic>>(
      title: 'Platform Legal Documents & Agreements',
      items: _agreements,
      itemKey: (a) => '${a['id'] ?? a['code']}',
      enableSelection: true,
      onRefresh: _load,
      searchMatcher: (a) => '${a['code']} ${a['title']} ${a['agreement_type']} ${a['summary']}',
      bulkActions: (bCtx, selected) => [
        if (_canDeleteCompliance)
          PlatformPageHeader.primaryButton(
            onPressed: () =>
                _bulkComplianceAction('agreements', 'delete', selected),
            icon: Icons.delete_outline,
            label: 'Delete (${selected.length})',
            color: const Color(0xFFEF4444),
          ),
      ],
      extraCommandActions: [
        if (_canCreateCompliance)
          PlatformPageHeader.primaryButton(
            onPressed: () async {
              if (await showAgreementUpsertDialog(context, lookups: lookups)) {
                await _load();
              }
            },
            icon: Icons.add_rounded,
            label: 'New Agreement',
          ),
      ],
      filters: [
        CommonGridFilter<Map<String, dynamic>>(
          label: 'Mandatory',
          options: const ['Mandatory Only', 'Optional Only'],
          filterFn: (a, opt) => opt == 'Mandatory Only' ? a['is_mandatory'] == true : a['is_mandatory'] != true,
        ),
        CommonGridFilter<Map<String, dynamic>>(
          label: 'Status',
          options: const ['active', 'draft', 'archived'],
          filterFn: (a, opt) => '${a['status']}'.toLowerCase() == opt,
        ),
        CommonGridFilter<Map<String, dynamic>>(
          label: 'Type',
          options: _agreements
              .map((a) => '${a['agreement_type'] ?? ''}'.trim())
              .where((t) => t.isNotEmpty)
              .toSet()
              .toList()
            ..sort(),
          filterFn: (a, opt) => '${a['agreement_type'] ?? ''}'.trim().toLowerCase() == opt.toLowerCase(),
        ),
      ],
      columns: [
        CommonGridColumn(
          label: 'Agreement Title',
          width: 240,
          compare: (a, b) => '${a['title']}'.compareTo('${b['title']}'),
          cellBuilder: (a) {
            final isSel = '${a['id']}' == '${selected?['id']}';
            return InkWell(
              onTap: () => setState(() {
                _selectedAgreementId = '${a['id']}';
                _selectedVersionId = null;
              }),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${a['title']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      fontWeight: FontWeight.w700,
                      color: isSel ? primary : null,
                    ),
                  ),
                  Text(
                    '${a['code']} • ${a['agreement_type']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            );
          },
        ),
        CommonGridColumn(
          label: 'Version',
          width: 100,
          compare: (a, b) => '${(a['current_version'] as Map?)?['version_number'] ?? '1.0.0'}'.compareTo('${(b['current_version'] as Map?)?['version_number'] ?? '1.0.0'}'),
          cellBuilder: (a) {
            final cur = a['current_version'] as Map<String, dynamic>?;
            return _pill('v${cur?['version_number'] ?? '1.0.0'}', primary);
          },
        ),
        CommonGridColumn(
          label: 'Coverage',
          width: 115,
          compare: (a, b) => ((a['acceptances_count'] as num?) ?? 0).compareTo((b['acceptances_count'] as num?) ?? 0),
          cellBuilder: (a) => Text(
            '${a['acceptances_count'] ?? 0} signed / ${a['pending_institutes_count'] ?? 0} pending',
            style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        CommonGridColumn(
          label: 'Status',
          width: 105,
          compare: (a, b) => '${a['status'] ?? 'active'}'.compareTo('${b['status'] ?? 'active'}'),
          cellBuilder: (a) => PlatformStatusBadge('${a['status'] ?? 'active'}'),
        ),
        CommonGridColumn(
          label: 'Actions',
          width: 195,
          cellBuilder: (a) => Wrap(
            spacing: 2,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Inspect Version Text',
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.visibility_outlined, size: 17, color: primary),
                onPressed: () => setState(() {
                  _selectedAgreementId = '${a['id']}';
                  _selectedVersionId = null;
                }),
              ),
              if (_canUpdateCompliance) ...[
                IconButton(
                  tooltip: 'Publish New Version',
                  constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.publish_rounded, size: 17),
                  onPressed: () async {
                    if (await showPublishVersionDialog(context, a)) {
                      await _load();
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Edit Metadata',
                  constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () async {
                    if (await showAgreementUpsertDialog(context,
                        lookups: lookups, existing: a)) {
                      await _load();
                    }
                  },
                ),
              ],
              if (_canDeleteCompliance)
                IconButton(
                  tooltip: 'Delete Agreement',
                  constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.delete_outline,
                      size: 17, color: Color(0xFFEF4444)),
                  onPressed: () => _deleteResource(
                    'Delete Legal Agreement',
                    'Permanently delete ${a['title']} and its version history?',
                    '/platform/compliance/agreements/${a['id']}',
                  ),
                ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (ctx, a) => PlatformSectionCard(
        title: '${a['title']}',
        subtitle: '${a['code']} • ${a['summary'] ?? ''}',
        trailing: [PlatformStatusBadge('${a['status'] ?? 'active'}')],
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PlatformPageHeader.secondaryButton(
              context: ctx,
              onPressed: () => setState(() {
                _selectedAgreementId = '${a['id']}';
                _selectedVersionId = null;
              }),
              icon: Icons.visibility_outlined,
              label: 'View Text',
            ),
            if (_canUpdateCompliance)
              PlatformPageHeader.primaryButton(
                onPressed: () async {
                  if (await showPublishVersionDialog(context, a)) await _load();
                },
                icon: Icons.publish_rounded,
                label: 'Publish Version',
              ),
          ],
        ),
      ),
    );

    final inspector = _buildAgreementInspector(selected, isDark, primary);

    return LayoutBuilder(
      builder: (ctx, constraints) {
        if (constraints.maxWidth < 1050) {
          return SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(height: 440, child: grid),
                const SizedBox(height: 12),
                inspector,
              ],
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 6, child: grid),
            const SizedBox(width: 14),
            Expanded(
              flex: 5,
              child: SingleChildScrollView(child: inspector),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAgreementInspector(Map<String, dynamic>? ag, bool isDark, Color primary) {
    if (ag == null) {
      return const PlatformEmptyState(
        title: 'No Agreement Selected',
        subtitle: 'Create a legal agreement or pick one from the left table to inspect its version history and full DPDP clauses.',
      );
    }
    final versions = _mapList(ag['versions']);
    Map<String, dynamic>? activeVer;
    if (_selectedVersionId != null) {
      for (final v in versions) {
        if ('${v['id']}' == _selectedVersionId) {
          activeVer = v;
          break;
        }
      }
    }
    activeVer ??= versions.isNotEmpty ? versions.first : null;

    return PlatformSectionCard(
      title: '${ag['title']}',
      subtitle: '${ag['code']} • ${ag['is_mandatory'] == true ? 'Mandatory Institute Acceptance' : 'Informational / Optional'}',
      trailing: [
        PlatformPageHeader.primaryButton(
          onPressed: () async {
            if (await showPublishVersionDialog(context, ag)) await _load();
          },
          icon: Icons.publish_rounded,
          label: 'Publish Version',
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (versions.isNotEmpty) ...[
            Text('Published Version History (${versions.length})', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: versions.map((v) {
                final isSelected = '${v['id']}' == '${activeVer?['id']}';
                return ChoiceChip(
                  selected: isSelected,
                  label: Text('v${v['version_number']}${v['is_current'] == true ? ' (Current)' : ''}'),
                  onSelected: (_) => setState(() => _selectedVersionId = '${v['id']}'),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ],
          if (activeVer != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _pill('${activeVer['jurisdiction'] ?? 'India (DPDP Act 2023)'}', const Color(0xFF3B82F6)),
                _pill('Effective: ${'${activeVer['effective_from'] ?? ''}'.split('T').first}', const Color(0xFF64748B)),
              ],
            ),
            if ('${activeVer['change_summary'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Change Note: ${activeVer['change_summary']}',
                style: GoogleFonts.dmSans(fontSize: 12, fontStyle: FontStyle.italic, color: primary),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 220, maxHeight: 360),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  '${activeVer['content_markdown'] ?? ''}',
                  style: GoogleFonts.dmSans(fontSize: 13, height: 1.55),
                ),
              ),
            ),
          ] else
            const PlatformEmptyState(
              title: 'No Published Version Yet',
              subtitle: 'Publish an initial version so subscribing institutes can accept it.',
            ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // TAB 1: Institute Acceptances & Readiness Matrix
  // --------------------------------------------------------------------------
  Widget _buildAcceptancesTab(PlatformLookupsState lookups, bool isDark, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              selected: _acceptanceView == 0,
              label: Text('Institute Readiness Matrix (${_instituteMatrix.length})'),
              onSelected: (_) => setState(() => _acceptanceView = 0),
            ),
            ChoiceChip(
              selected: _acceptanceView == 1,
              label: Text('Signed Execution Ledger (${_acceptances.length})'),
              onSelected: (_) => setState(() => _acceptanceView = 1),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _acceptanceView == 0
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'Institute Mandatory Agreement Readiness',
                  items: _instituteMatrix,
                  itemKey: (m) => '${m['institute_id'] ?? m['institute_code']}',
                  enableSelection: true,
                  onRefresh: _load,
                  searchMatcher: (m) => '${m['institute_name']} ${m['institute_code']} ${m['owner_email']} ${m['compliance_status']}',
                  extraCommandActions: [
                    if (_canCreateCompliance || _canUpdateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showRecordAcceptanceDialog(context,
                              institutes: _institutes,
                              agreements: _agreements)) {
                            await _load();
                          }
                        },
                        icon: Icons.verified_rounded,
                        label: 'Record Sign-Off',
                      ),
                  ],
                  bulkActions: (ctx, selected) => [
                    PlatformPageHeader.primaryButton(
                      onPressed: () async {
                        int count = 0;
                        for (final m in selected) {
                          if ('${m['compliance_status']}' != 'compliant') {
                            await ApiService().post('/platform/compliance/acceptances/remind', {'institute_id': m['institute_id']});
                            count++;
                          }
                        }
                        if (mounted) showPlatformToast(context, 'Sent reminders to $count non-compliant institute(s).');
                      },
                      icon: Icons.notifications_active_rounded,
                      label: 'Send Bulk Reminders',
                    ),
                  ],
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['compliant', 'outdated', 'pending'],
                      filterFn: (m, opt) => '${m['compliance_status']}'.toLowerCase() == opt,
                    ),
                  ],
                  columns: [
                    CommonGridColumn(
                      label: 'Institute',
                      width: 220,
                      compare: (a, b) => '${a['institute_name']}'.compareTo('${b['institute_name']}'),
                      cellBuilder: (m) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${m['institute_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontWeight: FontWeight.w700)),
                          Text('${m['institute_code']} • ${m['owner_email']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Compliance Status',
                      width: 135,
                      compare: (a, b) => '${a['compliance_status']}'.compareTo('${b['compliance_status']}'),
                      cellBuilder: (m) {
                        final s = '${m['compliance_status']}'.toLowerCase();
                        return PlatformStatusBadge(s == 'compliant' ? 'verified' : s);
                      },
                    ),
                    CommonGridColumn(
                      label: 'Mandatory Signed',
                      width: 145,
                      compare: (a, b) => ((a['accepted_mandatory_count'] as num?) ?? 0).compareTo((b['accepted_mandatory_count'] as num?) ?? 0),
                      cellBuilder: (m) {
                        final acc = (m['accepted_mandatory_count'] as num?)?.toInt() ?? 0;
                        final tot = (m['total_mandatory_count'] as num?)?.toInt() ?? 1;
                        final ratio = tot > 0 ? (acc / tot).clamp(0.0, 1.0) : 1.0;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$acc / $tot signed', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 5,
                                color: ratio >= 1 ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    CommonGridColumn(
                      label: 'Missing / Outdated Docs',
                      width: 240,
                      compare: (a, b) => _mapList(a['missing_agreements']).length.compareTo(_mapList(b['missing_agreements']).length),
                      cellBuilder: (m) {
                        final missing = _mapList(m['missing_agreements']);
                        if (missing.isEmpty) {
                          return Text('All mandatory versions signed', style: GoogleFonts.dmSans(fontSize: 12, color: const Color(0xFF10B981), fontWeight: FontWeight.w600));
                        }
                        return Text(
                          missing.map((x) => '${x['code']} v${x['version_number']}').join(', '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(fontSize: 11.5, color: const Color(0xFFF59E0B), fontWeight: FontWeight.w600),
                        );
                      },
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 235,
                      cellBuilder: (m) => Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () => _sendReminder('${m['institute_id']}', '${m['institute_name']}'),
                            icon: const Icon(Icons.send_rounded, size: 15),
                            label: const Text('Remind'),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              if (await showRecordAcceptanceDialog(context, institutes: _institutes, agreements: _agreements, preselectedInstituteId: '${m['institute_id']}')) {
                                await _load();
                              }
                            },
                            icon: const Icon(Icons.check_rounded, size: 15),
                            label: const Text('Sign'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (ctx, m) => PlatformSectionCard(
                    title: '${m['institute_name']}',
                    subtitle: '${m['owner_email']} • Signed ${m['accepted_mandatory_count']}/${m['total_mandatory_count']}',
                    trailing: [PlatformStatusBadge('${m['compliance_status']}' == 'compliant' ? 'verified' : '${m['compliance_status']}')],
                    child: Wrap(
                      spacing: 8,
                      children: [
                        PlatformPageHeader.secondaryButton(
                          context: ctx,
                          onPressed: () => _sendReminder('${m['institute_id']}', '${m['institute_name']}'),
                          icon: Icons.send_rounded,
                          label: 'Send Reminder',
                        ),
                      ],
                    ),
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Cryptographic & Audit Execution Ledger',
                  items: _acceptances,
                  onRefresh: _load,
                  searchMatcher: (ac) => '${ac['institute_name']} ${ac['agreement_title']} ${ac['accepted_by_name']} ${ac['accepted_by_email']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Version',
                      options: const ['Current Version', 'Superseded'],
                      filterFn: (ac, opt) => opt == 'Current Version' ? ac['is_current_version'] == true : ac['is_current_version'] != true,
                    ),
                  ],
                  extraCommandActions: [
                    if (_canCreateCompliance || _canUpdateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showRecordAcceptanceDialog(context,
                              institutes: _institutes,
                              agreements: _agreements)) {
                            await _load();
                          }
                        },
                        icon: Icons.verified_rounded,
                        label: 'Record Sign-Off',
                      ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Institute', width: 200, compare: (a, b) => '${a['institute_name'] ?? ''}'.compareTo('${b['institute_name'] ?? ''}'), cellBuilder: (ac) => Text('${ac['institute_name']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    CommonGridColumn(label: 'Agreement', width: 210, compare: (a, b) => '${a['agreement_title'] ?? ''}'.compareTo('${b['agreement_title'] ?? ''}'), cellBuilder: (ac) => Text('${ac['agreement_title']}')),
                    CommonGridColumn(label: 'Version', width: 110, compare: (a, b) => '${a['version_number'] ?? ''}'.compareTo('${b['version_number'] ?? ''}'), cellBuilder: (ac) => _pill('v${ac['version_number']}', ac['is_current_version'] == true ? const Color(0xFF10B981) : const Color(0xFFF59E0B))),
                    CommonGridColumn(
                      label: 'Authorized Signer',
                      width: 210,
                      compare: (a, b) => '${a['accepted_by_name'] ?? ''}'.compareTo('${b['accepted_by_name'] ?? ''}'),
                      cellBuilder: (ac) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${ac['accepted_by_name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${ac['accepted_by_email']} (${ac['accepted_by_role']})', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(label: 'IP Address', width: 130, compare: (a, b) => '${a['ip_address'] ?? ''}'.compareTo('${b['ip_address'] ?? ''}'), cellBuilder: (ac) => Text('${ac['ip_address'] ?? '-'}')),
                    CommonGridColumn(label: 'Signed At', width: 130, compare: (a, b) => '${a['accepted_at'] ?? ''}'.compareTo('${b['accepted_at'] ?? ''}'), cellBuilder: (ac) => Text('${ac['accepted_at'] ?? ''}'.split('T').first)),
                  ],
                  mobileCardBuilder: (ctx, ac) => PlatformSectionCard(
                    title: '${ac['institute_name']} • ${ac['agreement_title']}',
                    subtitle: 'v${ac['version_number']} signed by ${ac['accepted_by_name']} (${ac['accepted_at'] ?? ''})'.split('T').first,
                    child: Text('Email: ${ac['accepted_by_email']} • IP: ${ac['ip_address']}'),
                  ),
                ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------------------
  // TAB 2: DPDP & Data Rights (DSAR 30d SLA + Guardian Consent + Deletion Queue)
  // --------------------------------------------------------------------------
  Widget _buildDpdpTab(PlatformLookupsState lookups, bool isDark, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              selected: _dpdpView == 0,
              label: Text('Data Principal Requests / DSAR (${_dpdpRequests.length})'),
              onSelected: (_) => setState(() => _dpdpView = 0),
            ),
            ChoiceChip(
              selected: _dpdpView == 1,
              label: Text('Account & Tenant Erasure Queue (${_deletionRequests.length})'),
              onSelected: (_) => setState(() => _dpdpView = 1),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _dpdpView == 0
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'DPDP Data Principal Rights & Verifiable Parental Consent (30-Day SLA)',
                  items: _dpdpRequests,
                  itemKey: (r) => '${r['id'] ?? r['request_code']}',
                  enableSelection: true,
                  onRefresh: _load,
                  bulkActions: (bCtx, selected) => [
                    if (_canDeleteCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _bulkComplianceAction(
                            'dpdp_requests', 'delete', selected),
                        icon: Icons.delete_outline,
                        label: 'Delete (${selected.length})',
                        color: const Color(0xFFEF4444),
                      ),
                  ],
                  searchMatcher: (r) => '${r['request_code']} ${r['subject_email']} ${r['institute_name']} ${r['request_type']} ${r['status']}',
                  extraCommandActions: [
                    if (_canCreateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showDpdpRequestDialog(context,
                              lookups: lookups, institutes: _institutes)) {
                            await _load();
                          }
                        },
                        icon: Icons.add_rounded,
                        label: 'New DSAR Request',
                      ),
                  ],
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Right',
                      options: const ['access', 'correction', 'portability', 'consent_withdrawal', 'erasure'],
                      filterFn: (r, opt) => '${r['request_type']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['submitted', 'verifying', 'in_progress', 'completed', 'rejected'],
                      filterFn: (r, opt) => '${r['status']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Guardian Consent',
                      options: const ['verified', 'pending', 'rejected', 'not_required'],
                      filterFn: (r, opt) => '${r['guardian_verification_status'] ?? 'not_required'}'.toLowerCase() == opt,
                    ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Code', width: 115, compare: (a, b) => '${a['request_code']}'.compareTo('${b['request_code']}'), cellBuilder: (r) => Text('${r['request_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                    CommonGridColumn(
                      label: 'Data Principal',
                      width: 225,
                      compare: (a, b) => '${a['subject_email'] ?? ''}'.compareTo('${b['subject_email'] ?? ''}'),
                      cellBuilder: (r) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${r['subject_email']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${r['institute_name']} • ${'${r['subject_type']}'.toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(label: 'Right Type', width: 135, compare: (a, b) => '${a['request_type']}'.compareTo('${b['request_type']}'), cellBuilder: (r) => _pill('${r['request_type']}'.toUpperCase(), const Color(0xFF3B82F6))),
                    CommonGridColumn(
                      label: 'Guardian Consent (Sec. 9)',
                      width: 170,
                      compare: (a, b) => '${a['guardian_verification_status'] ?? 'not_required'}'.compareTo('${b['guardian_verification_status'] ?? 'not_required'}'),
                      cellBuilder: (r) {
                        final g = '${r['guardian_verification_status'] ?? 'not_required'}';
                        final col = g == 'verified'
                            ? const Color(0xFF10B981)
                            : g == 'pending'
                                ? const Color(0xFFF59E0B)
                                : g == 'rejected'
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFF64748B);
                        return _pill(g.replaceAll('_', ' ').toUpperCase(), col);
                      },
                    ),
                    CommonGridColumn(
                      label: '30-Day SLA',
                      width: 115,
                      compare: (a, b) => ((a['days_remaining'] as num?) ?? 999).compareTo((b['days_remaining'] as num?) ?? 999),
                      cellBuilder: (r) {
                        final st = '${r['status']}'.toLowerCase();
                        if (st == 'completed' || st == 'rejected') return _pill('CLOSED', const Color(0xFF10B981));
                        final days = (r['days_remaining'] as num?)?.toInt() ?? 0;
                        final overdue = r['is_overdue'] == true || days < 0;
                        return _pill(
                          overdue ? 'OVERDUE (${days.abs()}d)' : '${days}d left',
                          overdue ? const Color(0xFFEF4444) : (days <= 7 ? const Color(0xFFF59E0B) : const Color(0xFF10B981)),
                        );
                      },
                    ),
                    CommonGridColumn(label: 'Status', width: 120, compare: (a, b) => '${a['status']}'.compareTo('${b['status']}'), cellBuilder: (r) => PlatformStatusBadge('${r['status']}')),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 150,
                      cellBuilder: (r) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_canUpdateCompliance)
                            TextButton(
                              onPressed: () async {
                                if (await showDpdpRequestDialog(context,
                                    lookups: lookups,
                                    institutes: _institutes,
                                    existing: r)) {
                                  await _load();
                                }
                              },
                              child: const Text('Process'),
                            ),
                          if (_canDeleteCompliance)
                            IconButton(
                              tooltip: 'Delete DSAR',
                              icon: const Icon(Icons.delete_outline,
                                  size: 18, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteResource(
                                'Delete DPDP Request',
                                'Remove request ${r['request_code']} from DPDP ledger?',
                                '/platform/compliance/dpdp-requests/${r['id']}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (ctx, r) => PlatformSectionCard(
                    title: '${r['request_code']} • ${r['subject_email']}',
                    subtitle: '${r['institute_name']} • Guardian: ${r['guardian_verification_status']}',
                    trailing: [PlatformStatusBadge('${r['status']}')],
                    child: _canUpdateCompliance
                        ? PlatformPageHeader.primaryButton(
                            onPressed: () async {
                              if (await showDpdpRequestDialog(context,
                                  lookups: lookups,
                                  institutes: _institutes,
                                  existing: r)) {
                                await _load();
                              }
                            },
                            icon: Icons.edit_rounded,
                            label: 'Verify & Update',
                          )
                        : const SizedBox.shrink(),
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Data Deletion & Right-to-Erasure Queue',
                  items: _deletionRequests,
                  onRefresh: _load,
                  searchMatcher: (d) => '${d['request_code']} ${d['institute_name']} ${d['target_email']} ${d['requester_email']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['pending_review', 'approved', 'legal_hold', 'completed', 'rejected'],
                      filterFn: (d, opt) => '${d['status']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Legal Hold',
                      options: const ['Legal Hold', 'Clear'],
                      filterFn: (d, opt) => opt == 'Legal Hold' ? d['legal_retention_exception'] == true : d['legal_retention_exception'] != true,
                    ),
                  ],
                  extraCommandActions: [
                    if (ref.read(platformAuthProvider).canViewTab('platform.data.tab.deletions.view'))
                      PlatformPageHeader.secondaryButton(
                        context: context,
                        onPressed: () =>
                            context.go('/platform/data-management/deletions'),
                        icon: Icons.open_in_new_rounded,
                        label: 'Open Erasure Runner',
                      ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Code', width: 120, compare: (a, b) => '${a['request_code']}'.compareTo('${b['request_code']}'), cellBuilder: (d) => Text('${d['request_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                    CommonGridColumn(label: 'Institute', width: 200, compare: (a, b) => '${a['institute_name'] ?? ''}'.compareTo('${b['institute_name'] ?? ''}'), cellBuilder: (d) => Text('${d['institute_name']}')),
                    CommonGridColumn(label: 'Scope', width: 120, compare: (a, b) => '${a['target_scope'] ?? ''}'.compareTo('${b['target_scope'] ?? ''}'), cellBuilder: (d) => _pill('${d['target_scope']}'.toUpperCase(), const Color(0xFF8B5CF6))),
                    CommonGridColumn(label: 'Target', width: 200, compare: (a, b) => '${a['target_email'] ?? a['requester_email'] ?? ''}'.compareTo('${b['target_email'] ?? b['requester_email'] ?? ''}'), cellBuilder: (d) => Text('${d['target_email'] ?? d['requester_email']}')),
                    CommonGridColumn(
                      label: 'Legal Hold',
                      width: 140,
                      compare: (a, b) => '${a['legal_retention_exception'] == true}'.compareTo('${b['legal_retention_exception'] == true}'),
                      cellBuilder: (d) => d['legal_retention_exception'] == true
                          ? _pill('LEGAL HOLD', const Color(0xFFF59E0B))
                          : Text('Clear', style: GoogleFonts.dmSans(fontSize: 12, color: const Color(0xFF10B981))),
                    ),
                    CommonGridColumn(label: 'Status', width: 140, compare: (a, b) => '${a['status']}'.compareTo('${b['status']}'), cellBuilder: (d) => PlatformStatusBadge('${d['status']}')),
                  ],
                  mobileCardBuilder: (ctx, d) => PlatformSectionCard(
                    title: '${d['request_code']} • ${d['institute_name']}',
                    subtitle: 'Target: ${d['target_email'] ?? d['requester_email']}',
                    trailing: [PlatformStatusBadge('${d['status']}')],
                    child: Text('${d['reason'] ?? ''}'),
                  ),
                ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------------------
  // TAB 3: Retention Policies & 72-Hr Breach Response
  // --------------------------------------------------------------------------
  Widget _buildRetentionAndBreachTab(PlatformLookupsState lookups, bool isDark, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              selected: _retentionView == 0,
              label: Text('72-Hr Breach Incidents (${_breaches.length})'),
              onSelected: (_) => setState(() => _retentionView = 0),
            ),
            ChoiceChip(
              selected: _retentionView == 1,
              label: Text('Retention Policies (${_retention.length})'),
              onSelected: (_) => setState(() => _retentionView = 1),
            ),
            ChoiceChip(
              selected: _retentionView == 2,
              label: Text('Execution Logs (${_retentionExecutions.length})'),
              onSelected: (_) => setState(() => _retentionView = 2),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _retentionView == 0
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'Personal Data Breach Register & 72-Hour DPBI Notification SLA',
                  items: _breaches,
                  itemKey: (b) => '${b['id'] ?? b['incident_code']}',
                  enableSelection: true,
                  onRefresh: _load,
                  bulkActions: (bCtx, selected) => [
                    if (_canDeleteCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _bulkComplianceAction(
                            'breach_incidents', 'delete', selected),
                        icon: Icons.delete_outline,
                        label: 'Delete (${selected.length})',
                        color: const Color(0xFFEF4444),
                      ),
                  ],
                  searchMatcher: (b) => '${b['incident_code']} ${b['title']} ${b['severity']} ${b['status']} ${b['summary']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Severity',
                      options: const ['critical', 'high', 'medium', 'low'],
                      filterFn: (b, opt) => '${b['severity']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['detected', 'contained', 'dpbi_notified', 'closed'],
                      filterFn: (b, opt) => '${b['status']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Minor Data',
                      options: const ['Yes (<18)', 'No'],
                      filterFn: (b, opt) => opt == 'Yes (<18)' ? b['includes_children_data'] == true : b['includes_children_data'] != true,
                    ),
                  ],
                  extraCommandActions: [
                    if (_canCreateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showBreachIncidentDialog(context,
                              lookups: lookups, institutes: _institutes)) {
                            await _load();
                          }
                        },
                        icon: Icons.add_alert_rounded,
                      label: 'Log Breach Incident',
                      color: const Color(0xFFDC2626),
                    ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Incident', width: 225, compare: (a, b) => '${a['incident_code']}'.compareTo('${b['incident_code']}'), cellBuilder: (b) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${b['incident_code']} • ${b['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${b['affected_institutes_count'] ?? 0} institutes • ${b['affected_records_estimate'] ?? 0} est. records', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    )),
                    CommonGridColumn(label: 'Severity', width: 105, compare: (a, b) => '${a['severity']}'.compareTo('${b['severity']}'), cellBuilder: (b) => PlatformStatusBadge('${b['severity']}')),
                    CommonGridColumn(
                      label: '72-Hr DPBI SLA',
                      width: 145,
                      compare: (a, b) => ((a['hours_to_72h_deadline'] as num?) ?? 9999).compareTo((b['hours_to_72h_deadline'] as num?) ?? 9999),
                      cellBuilder: (b) {
                        if (b['dpdp_board_notified_at'] != null) {
                          return _pill('DPBI NOTIFIED', const Color(0xFF10B981));
                        }
                        if (b['dpbi_sla_overdue'] == true) {
                          return _pill('72H SLA OVERDUE', const Color(0xFFEF4444));
                        }
                        final left = b['hours_to_72h_deadline'];
                        return _pill(left != null ? '${left}h TO DEADLINE' : 'CLOSED', left != null ? const Color(0xFFF59E0B) : const Color(0xFF64748B));
                      },
                    ),
                    CommonGridColumn(
                      label: 'Minor Data',
                      width: 100,
                      compare: (a, b) => '${a['includes_children_data'] == true}'.compareTo('${b['includes_children_data'] == true}'),
                      cellBuilder: (b) => b['includes_children_data'] == true
                          ? _pill('YES (<18)', const Color(0xFFEF4444))
                          : const Text('No', style: TextStyle(fontSize: 12)),
                    ),
                    CommonGridColumn(label: 'Status', width: 125, compare: (a, b) => '${a['status']}'.compareTo('${b['status']}'), cellBuilder: (b) => PlatformStatusBadge('${b['status']}')),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 140,
                      cellBuilder: (b) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_canUpdateCompliance)
                            IconButton(
                              tooltip: 'Manage / Escalate',
                              icon: Icon(Icons.edit_outlined,
                                  size: 18, color: primary),
                              onPressed: () async {
                                if (await showBreachIncidentDialog(context,
                                    lookups: lookups,
                                    institutes: _institutes,
                                    existing: b)) {
                                  await _load();
                                }
                              },
                            ),
                          if (_canDeleteCompliance)
                            IconButton(
                              tooltip: 'Delete Incident',
                              icon: const Icon(Icons.delete_outline,
                                  size: 18, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteResource(
                                'Delete Breach Incident',
                                'Remove ${b['incident_code']} from breach register?',
                                '/platform/compliance/breach-incidents/${b['id']}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (ctx, b) => PlatformSectionCard(
                    title: '${b['incident_code']} • ${b['title']}',
                    subtitle: 'Severity: ${b['severity']} • Records: ${b['affected_records_estimate'] ?? 0}',
                    trailing: [PlatformStatusBadge('${b['status']}')],
                    child: _canUpdateCompliance
                        ? PlatformPageHeader.primaryButton(
                            onPressed: () async {
                              if (await showBreachIncidentDialog(context,
                                  lookups: lookups,
                                  institutes: _institutes,
                                  existing: b)) {
                                await _load();
                              }
                            },
                            icon: Icons.shield_rounded,
                            label: 'Manage Incident',
                          )
                        : const SizedBox.shrink(),
                  ),
                )
              : _retentionView == 1
                  ? CommonGrid<Map<String, dynamic>>(
                      title: 'Automated Data Retention & Minimization Schedules',
                      items: _retention,
                      itemKey: (rp) => '${rp['id'] ?? rp['policy_code']}',
                      enableSelection: true,
                      onRefresh: _load,
                      bulkActions: (bCtx, selected) => [
                        if (_canDeleteCompliance)
                          PlatformPageHeader.primaryButton(
                            onPressed: () => _bulkComplianceAction(
                                'retention_policies', 'delete', selected),
                            icon: Icons.delete_outline,
                            label: 'Delete (${selected.length})',
                            color: const Color(0xFFEF4444),
                          ),
                      ],
                      searchMatcher: (rp) => '${rp['policy_code']} ${rp['data_category']} ${rp['legal_basis']} ${rp['post_expiry_action']}',
                      filters: [
                        CommonGridFilter<Map<String, dynamic>>(
                          label: 'Action',
                          options: const ['anonymize', 'delete', 'archive'],
                          filterFn: (rp, opt) => '${rp['post_expiry_action']}'.toLowerCase() == opt,
                        ),
                        CommonGridFilter<Map<String, dynamic>>(
                          label: 'Status',
                          options: const ['active', 'suspended'],
                          filterFn: (rp, opt) => (rp['is_active'] == true ? 'active' : 'suspended') == opt,
                        ),
                        CommonGridFilter<Map<String, dynamic>>(
                          label: 'Minors',
                          options: const ['Minors', 'Adults Only'],
                          filterFn: (rp, opt) => opt == 'Minors' ? rp['applies_to_minors'] == true : rp['applies_to_minors'] != true,
                        ),
                      ],
                      extraCommandActions: [
                        if (_canCreateCompliance)
                          PlatformPageHeader.primaryButton(
                            onPressed: () async {
                              if (await showRetentionPolicyDialog(context,
                                  lookups: lookups)) {
                                await _load();
                              }
                            },
                            icon: Icons.add_rounded,
                            label: 'New Retention Policy',
                          ),
                      ],
                      columns: [
                        CommonGridColumn(label: 'Code', width: 170, compare: (a, b) => '${a['policy_code']}'.compareTo('${b['policy_code']}'), cellBuilder: (rp) => Text('${rp['policy_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                        CommonGridColumn(
                          label: 'Category & Legal Basis',
                          width: 260,
                          compare: (a, b) => '${a['data_category']}'.compareTo('${b['data_category']}'),
                          cellBuilder: (rp) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${rp['data_category']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text('${rp['legal_basis']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                            ],
                          ),
                        ),
                        CommonGridColumn(label: 'Window', width: 105, compare: (a, b) => ((a['retention_days'] as num?) ?? 0).compareTo((b['retention_days'] as num?) ?? 0), cellBuilder: (rp) => Text('${rp['retention_days']} days', style: const TextStyle(fontWeight: FontWeight.w600))),
                        CommonGridColumn(label: 'Expiry Action', width: 125, compare: (a, b) => '${a['post_expiry_action']}'.compareTo('${b['post_expiry_action']}'), cellBuilder: (rp) => _pill('${rp['post_expiry_action']}'.toUpperCase(), const Color(0xFF8B5CF6))),
                        CommonGridColumn(label: 'Minors', width: 85, compare: (a, b) => '${a['applies_to_minors'] == true}'.compareTo('${b['applies_to_minors'] == true}'), cellBuilder: (rp) => rp['applies_to_minors'] == true ? _pill('YES', const Color(0xFFF59E0B)) : const Text('No')),
                        CommonGridColumn(label: 'Status', width: 95, compare: (a, b) => '${a['is_active'] == true}'.compareTo('${b['is_active'] == true}'), cellBuilder: (rp) => PlatformStatusBadge(rp['is_active'] == true ? 'active' : 'suspended')),
                        CommonGridColumn(
                          label: 'Actions',
                          width: 220,
                          cellBuilder: (rp) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_canUpdateCompliance) ...[
                                IconButton(
                                  tooltip: 'Run Dry-Run Scan',
                                  icon: Icon(Icons.play_circle_outline_rounded,
                                      size: 19, color: primary),
                                  onPressed: () =>
                                      _executeRetention(rp, dryRun: true),
                                ),
                                IconButton(
                                  tooltip: 'Enforce Policy Sweep',
                                  icon: const Icon(Icons.bolt_rounded,
                                      size: 19, color: Color(0xFFF59E0B)),
                                  onPressed: () =>
                                      _executeRetention(rp, dryRun: false),
                                ),
                                IconButton(
                                  tooltip: 'Edit Policy',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () async {
                                    if (await showRetentionPolicyDialog(context,
                                        lookups: lookups, existing: rp)) {
                                      await _load();
                                    }
                                  },
                                ),
                              ],
                              if (_canDeleteCompliance)
                                IconButton(
                                  tooltip: 'Delete Policy',
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Color(0xFFEF4444)),
                                  onPressed: () => _deleteResource(
                                    'Delete Retention Policy',
                                    'Delete ${rp['policy_code']} schedule?',
                                    '/platform/compliance/retention-policies/${rp['id']}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      mobileCardBuilder: (ctx, rp) => PlatformSectionCard(
                        title: '${rp['policy_code']} • ${rp['data_category']}',
                        subtitle: '${rp['retention_days']} days • Action: ${rp['post_expiry_action']}',
                        trailing: [PlatformStatusBadge(rp['is_active'] == true ? 'active' : 'suspended')],
                        child: _canUpdateCompliance
                            ? PlatformPageHeader.secondaryButton(
                                context: ctx,
                                onPressed: () =>
                                    _executeRetention(rp, dryRun: true),
                                icon: Icons.play_arrow_rounded,
                                label: 'Dry-Run Scan',
                              )
                            : const SizedBox.shrink(),
                      ),
                    )
                  : CommonGrid<Map<String, dynamic>>(
                      title: 'Retention Sweep Execution Audit Log',
                      items: _retentionExecutions,
                      onRefresh: _load,
                      searchMatcher: (re) => '${re['policy_code']} ${re['execution_summary']}',
                      filters: [
                        CommonGridFilter<Map<String, dynamic>>(
                          label: 'Mode',
                          options: const ['DRY RUN', 'ENFORCED'],
                          filterFn: (re, opt) => (re['dry_run'] == true ? 'DRY RUN' : 'ENFORCED') == opt,
                        ),
                      ],
                      columns: [
                        CommonGridColumn(label: 'Policy', width: 180, compare: (a, b) => '${a['policy_code']}'.compareTo('${b['policy_code']}'), cellBuilder: (re) => Text('${re['policy_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700))),
                        CommonGridColumn(label: 'Mode', width: 115, compare: (a, b) => '${a['dry_run'] == true}'.compareTo('${b['dry_run'] == true}'), cellBuilder: (re) => _pill(re['dry_run'] == true ? 'DRY RUN' : 'ENFORCED', re['dry_run'] == true ? const Color(0xFF3B82F6) : const Color(0xFF10B981))),
                        CommonGridColumn(label: 'Affected', width: 100, compare: (a, b) => ((a['affected_records_count'] as num?) ?? 0).compareTo((b['affected_records_count'] as num?) ?? 0), cellBuilder: (re) => Text('${re['affected_records_count'] ?? 0}')),
                        CommonGridColumn(label: 'Summary', width: 380, compare: (a, b) => '${a['execution_summary']}'.compareTo('${b['execution_summary']}'), cellBuilder: (re) => Text('${re['execution_summary']}')),
                        CommonGridColumn(label: 'Executed At', width: 160, compare: (a, b) => '${a['executed_at'] ?? ''}'.compareTo('${b['executed_at'] ?? ''}'), cellBuilder: (re) => Text('${re['executed_at'] ?? ''}'.split('T').first)),
                      ],
                      mobileCardBuilder: (ctx, re) => PlatformSectionCard(
                        title: '${re['policy_code']}',
                        subtitle: '${re['execution_summary']}',
                        child: Text('Records: ${re['affected_records_count'] ?? 0}'),
                      ),
                    ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------------------
  // TAB 4: Sub-processors, RoPA & DPO Governance
  // --------------------------------------------------------------------------
  Widget _buildGovernanceTab(PlatformLookupsState lookups, bool isDark, Color primary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlatformSectionCard(
          title: 'DPO & Grievance Redressal Officer (DPDP Act Sec. 13)',
          subtitle: '${_grievanceOfficer['officer_name'] ?? 'Unassigned'} • ${_grievanceOfficer['email'] ?? 'dpo@shamiit.com'} • ${_grievanceOfficer['phone'] ?? ''}',
          trailing: [
            _pill('DPBI SLA: ${_grievanceOfficer['breach_sla_hours'] ?? 72}h', const Color(0xFF10B981)),
            _pill('DSAR SLA: ${_grievanceOfficer['dsar_sla_days'] ?? 30}d', const Color(0xFF3B82F6)),
            _pill('Minor <${_grievanceOfficer['minor_age_threshold'] ?? 18}', const Color(0xFFF59E0B)),
            if (_canUpdateCompliance)
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () async {
                  if (await showGrievanceOfficerDialog(
                      context, _grievanceOfficer)) {
                    await _load();
                  }
                },
                icon: Icons.edit_outlined,
                label: 'Edit DPO Config',
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (_grievanceOfficer['child_profiling_blocked'] != false)
                _pill('Zero Child Behavioral Profiling Enforced', const Color(0xFF10B981)),
              if (_grievanceOfficer['iso27001_certified'] != false)
                _pill('ISO/IEC 27001 Certified', const Color(0xFF3B82F6)),
              if (_grievanceOfficer['soc2_type2_attested'] != false)
                _pill('SOC 2 Type II Attested', const Color(0xFF8B5CF6)),
              if ('${_grievanceOfficer['office_address'] ?? ''}'.isNotEmpty)
                Text('Office: ${_grievanceOfficer['office_address']}', style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              selected: _govView == 0,
              label: Text('Authorized Sub-processors (${_subprocessors.length})'),
              onSelected: (_) => setState(() => _govView = 0),
            ),
            ChoiceChip(
              selected: _govView == 1,
              label: Text('Record of Processing Activities / RoPA (${_ropaRecords.length})'),
              onSelected: (_) => setState(() => _govView = 1),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _govView == 0
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'Third-Party Sub-processor Registry (DPDP DPA Sec. 8)',
                  items: _subprocessors,
                  itemKey: (sp) => '${sp['id'] ?? sp['vendor_name']}',
                  enableSelection: true,
                  onRefresh: _load,
                  bulkActions: (bCtx, selected) => [
                    if (_canDeleteCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _bulkComplianceAction(
                            'subprocessors', 'delete', selected),
                        icon: Icons.delete_outline,
                        label: 'Delete (${selected.length})',
                        color: const Color(0xFFEF4444),
                      ),
                  ],
                  searchMatcher: (sp) => '${sp['vendor_name']} ${sp['service_purpose']} ${sp['data_region']} ${sp['certifications']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Risk',
                      options: const ['low', 'medium', 'high'],
                      filterFn: (sp, opt) => '${sp['risk_level']}'.toLowerCase() == opt,
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['approved', 'under_review', 'suspended'],
                      filterFn: (sp, opt) => '${sp['status']}'.toLowerCase() == opt,
                    ),
                  ],
                  extraCommandActions: [
                    if (_canCreateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showSubprocessorDialog(context,
                              lookups: lookups)) {
                            await _load();
                          }
                        },
                        icon: Icons.add_rounded,
                        label: 'Add Sub-processor',
                      ),
                  ],
                  columns: [
                    CommonGridColumn(
                      label: 'Vendor',
                      width: 210,
                      compare: (a, b) => '${a['vendor_name']}'.compareTo('${b['vendor_name']}'),
                      cellBuilder: (sp) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${sp['vendor_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${sp['service_purpose']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(label: 'Data Region', width: 165, compare: (a, b) => '${a['data_region']}'.compareTo('${b['data_region']}'), cellBuilder: (sp) => Text('${sp['data_region']}')),
                    CommonGridColumn(label: 'Certifications', width: 170, compare: (a, b) => '${a['certifications']}'.compareTo('${b['certifications']}'), cellBuilder: (sp) => Text('${sp['certifications']}')),
                    CommonGridColumn(label: 'Risk', width: 100, compare: (a, b) => '${a['risk_level']}'.compareTo('${b['risk_level']}'), cellBuilder: (sp) => PlatformStatusBadge('${sp['risk_level']}')),
                    CommonGridColumn(label: 'Status', width: 110, compare: (a, b) => '${a['status']}'.compareTo('${b['status']}'), cellBuilder: (sp) => PlatformStatusBadge('${sp['status']}')),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 235,
                      cellBuilder: (sp) => Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (_canUpdateCompliance) ...[
                            TextButton.icon(
                              onPressed: () => _notifySubprocessorChange(sp),
                              icon: const Icon(Icons.campaign_rounded, size: 15),
                              label: Text('${sp['notice_period_days'] ?? 30}d Notice'),
                            ),
                            IconButton(
                              tooltip: 'Edit Vendor',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () async {
                                if (await showSubprocessorDialog(context,
                                    lookups: lookups, existing: sp)) {
                                  await _load();
                                }
                              },
                            ),
                          ],
                          if (_canDeleteCompliance)
                            IconButton(
                              tooltip: 'Delete Vendor',
                              icon: const Icon(Icons.delete_outline,
                                  size: 18, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteResource(
                                'Remove Sub-processor',
                                'Remove ${sp['vendor_name']} from sub-processor registry?',
                                '/platform/compliance/subprocessors/${sp['id']}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (ctx, sp) => PlatformSectionCard(
                    title: '${sp['vendor_name']}',
                    subtitle: '${sp['data_region']} • ${sp['certifications']}',
                    trailing: [PlatformStatusBadge('${sp['status']}')],
                    child: Text('${sp['service_purpose']}'),
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Record of Processing Activities (RoPA • Fiduciary & Processor Inventory)',
                  items: _ropaRecords,
                  onRefresh: _load,
                  searchMatcher: (r) => '${r['activity_code']} ${r['activity_name']} ${r['platform_role']} ${r['personal_data_categories']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'DPDP Role',
                      options: _ropaRecords
                          .map((r) => '${r['platform_role'] ?? ''}'.trim())
                          .where((v) => v.isNotEmpty)
                          .toSet()
                          .toList()
                        ..sort(),
                      filterFn: (r, opt) => '${r['platform_role'] ?? ''}'.trim().toLowerCase() == opt.toLowerCase(),
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Minors Data',
                      options: const ['Sec. 9 Minors', 'Adults Only'],
                      filterFn: (r, opt) => opt == 'Sec. 9 Minors' ? r['processes_children_data'] == true : r['processes_children_data'] != true,
                    ),
                  ],
                  extraCommandActions: [
                    if (_canCreateCompliance)
                      PlatformPageHeader.primaryButton(
                        onPressed: () async {
                          if (await showRopaEntryDialog(context,
                              lookups: lookups)) {
                            await _load();
                          }
                        },
                        icon: Icons.add_rounded,
                        label: 'Add RoPA Entry',
                      ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Code', width: 105, compare: (a, b) => '${a['activity_code']}'.compareTo('${b['activity_code']}'), cellBuilder: (r) => Text('${r['activity_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                    CommonGridColumn(
                      label: 'Processing Activity',
                      width: 240,
                      compare: (a, b) => '${a['activity_name']}'.compareTo('${b['activity_name']}'),
                      cellBuilder: (r) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${r['activity_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${r['personal_data_categories']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(label: 'DPDP Role', width: 145, compare: (a, b) => '${a['platform_role']}'.compareTo('${b['platform_role']}'), cellBuilder: (r) => _pill('${r['platform_role']}'.replaceAll('_', ' ').toUpperCase(), const Color(0xFF3B82F6))),
                    CommonGridColumn(
                      label: 'Minor Consent',
                      width: 125,
                      compare: (a, b) => '${a['processes_children_data'] == true}'.compareTo('${b['processes_children_data'] == true}'),
                      cellBuilder: (r) => r['processes_children_data'] == true
                          ? _pill(r['parental_consent_required'] == true ? 'SEC 9 GUARDED' : 'MINORS DATA', const Color(0xFFF59E0B))
                          : const Text('Adults Only', style: TextStyle(fontSize: 12)),
                    ),
                    CommonGridColumn(label: 'Residency', width: 165, compare: (a, b) => '${a['cross_border_transfer'] ?? 'India Only'}'.compareTo('${b['cross_border_transfer'] ?? 'India Only'}'), cellBuilder: (r) => Text('${r['cross_border_transfer'] ?? 'India Only'}')),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 115,
                      cellBuilder: (r) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_canUpdateCompliance)
                            IconButton(
                              tooltip: 'Edit RoPA Entry',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () async {
                                if (await showRopaEntryDialog(context,
                                    lookups: lookups, existing: r)) {
                                  await _load();
                                }
                              },
                            ),
                          if (_canDeleteCompliance)
                            IconButton(
                              tooltip: 'Delete RoPA Entry',
                              icon: const Icon(Icons.delete_outline,
                                  size: 18, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteResource(
                                'Delete RoPA Entry',
                                'Remove ${r['activity_code']} (${r['activity_name']})?',
                                '/platform/compliance/ropa/${r['id']}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  mobileCardBuilder: (ctx, r) => PlatformSectionCard(
                    title: '${r['activity_code']} • ${r['activity_name']}',
                    subtitle: '${r['platform_role']} • ${r['personal_data_categories']}',
                    child: Text('${r['purpose_of_processing']}'),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}
