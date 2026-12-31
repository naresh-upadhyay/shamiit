import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';
import 'platform_data_backups_dialogs.dart';

class PlatformDataBackupsScreen extends ConsumerStatefulWidget {
  final int initialTab;
  final String? initialRequestId;
  const PlatformDataBackupsScreen({super.key, this.initialTab = 0, this.initialRequestId});

  @override
  ConsumerState<PlatformDataBackupsScreen> createState() =>
      _PlatformDataBackupsScreenState();
}

class _PlatformDataBackupsScreenState
    extends ConsumerState<PlatformDataBackupsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  bool _busyAction = false;
  String? _error;

  Map<String, dynamic> _kpis = {};
  Map<String, dynamic> _drPolicy = {};
  List<Map<String, dynamic>> _institutes = [];
  List<Map<String, dynamic>> _storage = [];
  List<Map<String, dynamic>> _backups = [];
  List<Map<String, dynamic>> _deletions = [];
  Map<String, dynamic> _integrity = {};

  // Tab filters
  String _storageSearch = '';
  String _storageFilter = 'all';
  String _backupSearch = '';
  String _backupFilter = 'all';
  String _deletionFilter = 'all';
  String _integrityFilter = 'all';

  static const _tabRoutes = [
    '/platform/data-management',
    '/platform/backups',
    '/platform/data-management/deletions',
    '/platform/data-management/integrity',
  ];

  static const _dataTabKeys = [
    'platform.data.tab.storage.view',
    'platform.data.tab.backups.view',
    'platform.data.tab.deletions.view',
    'platform.data.tab.integrity.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewDataTab(int idx) {
    if (idx < 0 || idx >= _dataTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_dataTabKeys[idx]);
  }

  List<int> _visibleDataTabs() => [
        for (int i = 0; i < _dataTabKeys.length; i++)
          if (_canViewDataTab(i)) i,
      ];

  int _resolveDataTab(int preferred) {
    final clamped = preferred.clamp(0, _tabRoutes.length - 1);
    if (_canViewDataTab(clamped)) return clamped;
    final visible = _visibleDataTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateData => ref.read(platformAuthProvider).canCreateModule('data');
  bool get _canUpdateData => ref.read(platformAuthProvider).canUpdateModule('data');
  bool get _canDeleteData => ref.read(platformAuthProvider).canDeleteModule('data');

  @override
  void initState() {
    super.initState();
    final startTab = _resolveDataTab(widget.initialTab);
    _tabCtrl = TabController(
      length: _tabRoutes.length,
      vsync: this,
      initialIndex: startTab,
    );
    if (startTab != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.go(_tabRoutes[startTab]);
      });
    }
    _tabSyncSub = listenTabSyncForPaths(
      const [
        '/platform/data-management',
        '/platform/backups',
        '/platform/data-management/deletions',
        '/platform/data-management/integrity',
      ],
      (tab) {
        if (!mounted) return;
        final target = _resolveDataTab(tab);
        if (_tabCtrl.index != target) _tabCtrl.animateTo(target);
      },
    );
    _load();
  }

  @override
  void didUpdateWidget(PlatformDataBackupsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabCtrl.animateTo(_resolveDataTab(widget.initialTab));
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

  double _num(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? 0}') ?? 0.0;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res =
          await ApiService().get('/platform/data-storage', useCache: false);
      if (res['success'] == true && res['data'] is Map) {
        final d = res['data'] as Map;
        if (!mounted) return;
        setState(() {
          _kpis = Map<String, dynamic>.from(d['kpis'] as Map? ?? {});
          _drPolicy = Map<String, dynamic>.from(d['dr_policy'] as Map? ?? {});
          _institutes = _mapList(d['institutes']);
          _storage = _mapList(d['institute_storage']);
          _backups = _mapList(d['backups']);
          _deletions = _mapList(d['deletion_requests']);
          _integrity =
              Map<String, dynamic>.from(d['tenant_integrity'] as Map? ?? {});
          _loading = false;
        });
        final targetReq = widget.initialRequestId?.trim() ?? '';
        if (targetReq.isNotEmpty) {
          final match = _deletions.where((r) => '${r['id'] ?? ''}' == targetReq).firstOrNull;
          if (match != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (_tabCtrl.index != 2) _tabCtrl.animateTo(2);
              showPlatformConfirmDialog(
                context,
                title: 'Approve Deletion (${match['request_code'] ?? match['id']})?',
                message: 'Scope: ${match['target_scope'] ?? ''} • ${match['target_email'] ?? ''}\nReason: ${match['reason'] ?? ''}',
                confirmLabel: 'Approve',
                confirmColor: const Color(0xFF10B981),
              ).then((ok) {
                if (ok && mounted) _processDeletion(match, 'approve');
              });
            });
          }
        }
      } else {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Unexpected data governance payload received.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _recalculateStorage() async {
    setState(() => _busyAction = true);
    try {
      final res =
          await ApiService().post('/platform/data-storage/recalculate', {});
      final d = res['data'] as Map? ?? {};
      if (mounted) {
        showPlatformToast(
          context,
          'Telemetry recalculated for ${d['institutes_updated'] ?? _storage.length} institute(s).',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _deleteBackup(String id) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Backup Record?',
      message: 'Remove this backup snapshot entry from the DR ledger?',
      confirmLabel: 'Delete Backup',
      confirmColor: const Color(0xFFEF4444),
    );
    if (!ok) return;
    setState(() => _busyAction = true);
    try {
      await ApiService().delete('/platform/data-storage/backups/$id');
      if (mounted) showPlatformToast(context, 'Backup record deleted.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _bulkDataStorageAction(
    String action,
    List<Map<String, dynamic>> selected, {
    bool useInstituteId = false,
  }) async {
    if (selected.isEmpty) return;
    if (action == 'delete_backups') {
      final ok = await showPlatformConfirmDialog(
        context,
        title: 'Delete ${selected.length} Backup Snapshot(s)?',
        message: 'Permanently delete the selected backup records from the ledger?',
        confirmLabel: 'Delete Selected',
        confirmColor: const Color(0xFFEF4444),
      );
      if (!ok) return;
    }
    setState(() => _busyAction = true);
    try {
      await ApiService().post('/platform/data-storage/bulk-action', {
        'action': action,
        'ids': selected
            .map((e) => (useInstituteId ? e['institute_id'] : e['id']) ?? e['id'])
            .toList(),
      });
      if (mounted) {
        showPlatformToast(
          context,
          'Applied "${action.replaceAll('_', ' ')}" to ${selected.length} item(s).',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _triggerBackup() async {
    final ok = await showTriggerBackupDialog(context, institutes: _institutes);
    if (ok && mounted) {
      showPlatformToast(context, 'Encrypted backup snapshot created.');
      await _load();
    }
  }

  Future<void> _editPolicy() async {
    final ok = await showEditBackupPolicyDialog(context, policy: _drPolicy);
    if (ok && mounted) {
      showPlatformToast(context, 'Automated DR & PITR policy updated.');
      await _load();
    }
  }

  Future<void> _verifyBackup(String id) async {
    setState(() => _busyAction = true);
    try {
      final res =
          await ApiService().post('/platform/data-storage/backups/$id/verify', {});
      final d = res['data'] as Map? ?? {};
      if (mounted) {
        showPlatformToast(
          context,
          'SHA-256 checksum verified for ${d['backup_code'] ?? 'snapshot'}.',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _runDrDrill(String id) async {
    setState(() => _busyAction = true);
    try {
      final res =
          await ApiService().post('/platform/data-storage/backups/$id/drill', {});
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      await _load();
      if (mounted) {
        await showDrDrillResultDialog(context, result: d);
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _runIntegrityScan() async {
    setState(() => _busyAction = true);
    try {
      final res = await ApiService().post('/platform/data-storage/integrity-scan', {});
      final scan = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      setState(() => _integrity = scan);
      if (mounted) {
        showPlatformToast(
          context,
          'Scanned ${scan['tables_checked'] ?? 0} tables • RLS ${scan['rls_coverage_pct'] ?? 100}% • ${scan['issues_count'] ?? 0} issue(s).',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _createDeletionRequest() async {
    final ok = await showCreateDeletionRequestDialog(context, institutes: _institutes);
    if (ok && mounted) {
      showPlatformToast(context, 'DPDP right-to-erasure request queued.');
      await _load();
    }
  }

  Future<void> _processDeletion(
    Map<String, dynamic> req,
    String action, {
    bool legalHold = false,
  }) async {
    String? reason;
    if (legalHold) {
      reason = await showLegalHoldReasonDialog(context);
      if (reason == null || reason.isEmpty) return;
    } else if (action == 'reject') {
      reason = await showDeletionRejectReasonDialog(context);
      if (reason == null || reason.isEmpty) return;
    } else if (action == 'execute') {
      final confirmed =
          await showConfirmExecuteErasureDialog(context, req: req);
      if (!confirmed) return;
    }

    setState(() => _busyAction = true);
    try {
      await ApiService().post(
        '/platform/data-storage/deletion-requests/${req['id']}/process',
        {
          'action': action,
          'legal_hold': legalHold,
          if (reason != null) 'legal_hold_reason': reason,
        },
      );
      if (mounted) {
        showPlatformToast(
          context,
          'Erasure workflow updated (${action.replaceAll('_', ' ')}).',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  void _exportCsv() {
    final buf = StringBuffer();
    buf.writeln('SHAMIIT Platform Data, Storage, DR Backups & Isolation Export');
    buf.writeln('Total Storage Used MB,${_kpis['total_used_mb'] ?? 0}');
    buf.writeln('Total Quota MB,${_kpis['total_quota_mb'] ?? 0}');
    buf.writeln('RLS Coverage %,${_kpis['rls_coverage_pct'] ?? 100}');
    buf.writeln('');
    buf.writeln('INSTITUTE STORAGE TELEMETRY');
    buf.writeln('Institute,Code,Plan,Used MB,DB MB,File MB,Quota MB,Utilization %,Status');
    for (final s in _storage) {
      buf.writeln(
        '"${s['institute_name']}","${s['institute_code']}","${s['plan_name']}",${s['used_mb']},${s['db_size_mb']},${s['file_storage_mb']},${s['quota_mb']},${s['utilization_pct']},"${s['status']}"',
      );
    }
    buf.writeln('');
    buf.writeln('BACKUP LEDGER');
    buf.writeln('Code,Scope,Type,Size MB,Status,SHA256,Retention Until');
    for (final b in _backups) {
      buf.writeln(
        '"${b['backup_code']}","${b['scope']}","${b['backup_type']}",${b['size_mb']},"${b['status']}","${b['checksum_sha256'] ?? ''}","${b['retention_until']}"',
      );
    }
    downloadFile(buf.toString(), 'shamiit_data_backup_governance.csv');
    showPlatformToast(context, 'Data & Backup governance CSV exported.');
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final totalUsedMb = _num(_kpis['total_used_mb']);
    final totalQuotaMb = _num(_kpis['total_quota_mb']);
    final utilPct = _num(_kpis['overall_utilization_pct']);
    final ageMins = _kpis['last_backup_age_minutes'];
    final rpoMins = _kpis['rpo_target_minutes'] ?? 60;
    final rpoOk = _kpis['rpo_compliant'] == true;
    final drillSec = _kpis['last_drill_rto_seconds'] ?? 0;
    final rtoMins = _kpis['rto_target_minutes'] ?? 45;
    final verifiedCnt = _kpis['backups_verified'] ?? 0;
    final totalBkpCnt = _kpis['backups_total'] ?? _backups.length;
    final delPending = _kpis['deletions_pending'] ?? 0;
    final delHold = _kpis['deletions_legal_hold'] ?? 0;
    final rlsCov = _kpis['rls_coverage_pct'] ?? 100.0;
    final tablesChecked = _kpis['tables_checked'] ?? _integrity['tables_checked'] ?? 0;
    final issuesCnt = _kpis['isolation_issues_count'] ?? _integrity['issues_count'] ?? 0;

    return PlatformTabbedScaffold(
      loading: _loading && _kpis.isEmpty && _storage.isEmpty,
      error: (_kpis.isEmpty && _storage.isEmpty) ? _error : null,
      onRetry: _load,
      headerWidgets: [
                PlatformPageHeader(
                  eyebrow: 'Partner Telemetry & Recovery',
                  title: 'Partner Data, Storage & Backup Operations',
                  subtitle:
                      'Partner storage quota governance, RPO/RTO disaster recovery drills, DPDP erasure workflows, and multi-tenant RLS isolation.',
                  icon: Icons.storage_rounded,
                  isLoading: _loading || _busyAction,
                  onRefresh: _load,
                  actions: [
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: _exportCsv,
                      icon: Icons.download_rounded,
                      label: 'Export CSV',
                    ),
                    if (_canUpdateData)
                      PlatformPageHeader.secondaryButton(
                        context: context,
                        onPressed: _busyAction ? null : _recalculateStorage,
                        icon: Icons.calculate_outlined,
                        label: 'Recalculate',
                      ),
                    if (_canCreateData) ...[
                      PlatformPageHeader.secondaryButton(
                        context: context,
                        onPressed: _createDeletionRequest,
                        icon: Icons.delete_sweep_outlined,
                        label: 'New Erasure',
                      ),
                      PlatformPageHeader.primaryButton(
                        onPressed: _triggerBackup,
                        icon: Icons.backup_rounded,
                        label: 'Trigger Backup',
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (ctx, c) {
                    final w = c.maxWidth;
                    final cols = w >= 1220 ? 6 : (w >= 760 ? 3 : 2);
                    final cardW = (w - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Storage Consumed',
                            value: '${totalUsedMb.toStringAsFixed(1)} MB',
                            sublabel:
                                'of ${(totalQuotaMb / 1024).toStringAsFixed(1)} GB (${utilPct.toStringAsFixed(1)}%)',
                            icon: Icons.pie_chart_rounded,
                            color: primary,
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Recovery Point (RPO)',
                            value: ageMins == null
                                ? 'No Snapshot'
                                : '${ageMins}m ago',
                            sublabel:
                                'Target <= ${rpoMins}m • ${rpoOk ? 'Compliant' : 'Attention'}',
                            icon: Icons.schedule_rounded,
                            color: rpoOk
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Recovery Time (RTO)',
                            value: '${drillSec}s Drill',
                            sublabel: 'SLA Target: ${rtoMins}m max',
                            icon: Icons.speed_rounded,
                            color: const Color(0xFF3B82F6),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Verified Snapshots',
                            value: '$verifiedCnt / $totalBkpCnt',
                            sublabel:
                                '${_num(_kpis['total_backup_mb']).toStringAsFixed(1)} MB archived',
                            icon: Icons.verified_user_rounded,
                            color: const Color(0xFF10B981),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'DPDP Erasure Queue',
                            value: '$delPending Pending',
                            sublabel: '$delHold legal hold(s) active',
                            icon: Icons.gavel_rounded,
                            color: delHold > 0
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF8B5CF6),
                          ),
                        ),
                        SizedBox(
                          width: cardW,
                          child: PlatformKpiCard(
                            label: 'Tenant Isolation RLS',
                            value: '$rlsCov% Protected',
                            sublabel:
                                '$tablesChecked tables • $issuesCnt issue(s)',
                            icon: Icons.security_rounded,
                            color: issuesCnt == 0
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
      ],
      tabBar: Builder(builder: (context) {
        final visibleTabs = _visibleDataTabs();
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
            PlatformTabItem('Storage Utilization', icon: Icons.storage_outlined),
            PlatformTabItem('Backup & DR Console', icon: Icons.backup_outlined),
            PlatformTabItem('Deletion Workflows',
                icon: Icons.delete_sweep_outlined),
            PlatformTabItem('Tenant Isolation Monitor',
                icon: Icons.verified_user_outlined),
          ],
        );
      }),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _tabCtrl,
        children: [
          _buildStorageTab(primary),
          _buildBackupTab(primary),
          _buildDeletionTab(primary),
          _buildIntegrityTab(primary),
        ],
      ),
    );
  }

  Widget _buildStorageTab(Color primary) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _storage.where((s) {
      final q = _storageSearch.trim().toLowerCase();
      if (q.isNotEmpty) {
        final name = '${s['institute_name'] ?? ''}'.toLowerCase();
        final code = '${s['institute_code'] ?? ''}'.toLowerCase();
        if (!name.contains(q) && !code.contains(q)) return false;
      }
      if (_storageFilter != 'all' &&
          '${s['status'] ?? 'healthy'}' != _storageFilter) {
        return false;
      }
      return true;
    }).toList();

    final dbMb = _storage.fold<double>(
      0,
      (sum, s) => sum + _num(s['db_size_mb']),
    );
    final fileMb = _storage.fold<double>(
      0,
      (sum, s) => sum + _num(s['file_storage_mb']),
    );
    final quotaMb = _storage.fold<double>(
      0,
      (sum, s) => sum + _num(s['quota_mb']),
    );
    final dbRatio = quotaMb > 0 ? (dbMb / quotaMb).clamp(0.0, 1.0) : 0.0;
    final fileRatio = quotaMb > 0 ? (fileMb / quotaMb).clamp(0.0, 1.0) : 0.0;

    return Column(
      children: [
        PlatformSectionCard(
          title: 'Cluster Storage Burn-Down & Pool Allocation',
          subtitle:
              'Database Records: ${dbMb.toStringAsFixed(2)} MB • File Objects: ${fileMb.toStringAsFixed(2)} MB • Provisioned Pool: ${(quotaMb / 1024).toStringAsFixed(1)} GB',
          trailing: [
            SizedBox(
              width: 220,
              height: 36,
              child: TextField(
                onChanged: (v) => setState(() => _storageSearch = v),
                decoration: const InputDecoration(
                  hintText: 'Filter institute or code...',
                  prefixIcon: Icon(Icons.search, size: 16),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                ),
              ),
            ),
            for (final chip in const [
              ('all', 'All'),
              ('healthy', 'Healthy'),
              ('warning', 'Warning >=75%'),
              ('critical', 'Critical >=90%'),
            ])
              ChoiceChip(
                label: Text(chip.$2),
                selected: _storageFilter == chip.$1,
                onSelected: (_) => setState(() => _storageFilter = chip.$1),
              ),
          ],
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 12,
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              child: Row(
                children: [
                  if (dbRatio > 0)
                    Expanded(
                      flex: (dbRatio * 1000).round().clamp(1, 1000),
                      child: Container(color: primary),
                    ),
                  if (fileRatio > 0)
                    Expanded(
                      flex: (fileRatio * 1000).round().clamp(1, 1000),
                      child: Container(color: const Color(0xFF3B82F6)),
                    ),
                  Expanded(
                    flex: ((1.0 - (dbRatio + fileRatio).clamp(0.0, 1.0)) * 1000)
                        .round()
                        .clamp(1, 1000),
                    child: const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Per-Institute Storage & Quota Governance',
            items: filtered,
            itemKey: (s) => '${s['institute_id'] ?? s['institute_code']}',
            enableSelection: true,
            onRefresh: _load,
            searchMatcher: (s) => '${s['institute_name']} ${s['institute_code']} ${s['plan_name']} ${s['status']}',
            filters: [
              CommonGridFilter<Map<String, dynamic>>(
                label: 'Health',
                options: const ['healthy', 'warning', 'critical'],
                filterFn: (s, opt) => '${s['status'] ?? 'healthy'}'.toLowerCase() == opt,
              ),
              CommonGridFilter<Map<String, dynamic>>(
                label: 'Plan',
                options: _storage
                    .map((s) => '${s['plan_name'] ?? ''}'.trim())
                    .where((p) => p.isNotEmpty)
                    .toSet()
                    .toList()
                  ..sort(),
                filterFn: (s, opt) => '${s['plan_name'] ?? ''}'.trim().toLowerCase() == opt.toLowerCase(),
              ),
            ],
            bulkActions: (bCtx, selected) => [
              PlatformPageHeader.secondaryButton(
                context: bCtx,
                onPressed: _busyAction
                    ? null
                    : () => _bulkDataStorageAction('backup', selected, useInstituteId: true),
                icon: Icons.backup_outlined,
                label: 'Snapshot (${selected.length})',
              ),
              PlatformPageHeader.secondaryButton(
                context: bCtx,
                onPressed: _busyAction
                    ? null
                    : () => _bulkDataStorageAction('recalculate', selected, useInstituteId: true),
                icon: Icons.refresh_rounded,
                label: 'Recalculate',
              ),
            ],
            onRowTap: (s) => context.go('/platform/institutes/${s['institute_id']}'),
            columns: [
              CommonGridColumn(
                label: 'Institute Tenant',
                width: 240,
                compare: (a, b) => '${a['institute_name'] ?? ''}'.toLowerCase().compareTo('${b['institute_name'] ?? ''}'.toLowerCase()),
                cellBuilder: (s) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${s['institute_name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${s['institute_code'] ?? ''} • ${s['plan_name'] ?? 'Standard'}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'DB / Files',
                width: 150,
                compare: (a, b) => (_num(a['db_size_mb']) + _num(a['file_storage_mb'])).compareTo(_num(b['db_size_mb']) + _num(b['file_storage_mb'])),
                cellBuilder: (s) => Text(
                  '${s['db_size_mb']} MB / ${s['file_storage_mb']} MB',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              CommonGridColumn(
                label: 'Rows / Objects',
                width: 130,
                compare: (a, b) => (_num(a['db_rows_estimate']) + _num(a['files_count'])).compareTo(_num(b['db_rows_estimate']) + _num(b['files_count'])),
                cellBuilder: (s) => Text(
                  '${s['db_rows_estimate'] ?? 0} / ${s['files_count'] ?? 0}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              CommonGridColumn(
                label: 'Used vs Quota',
                width: 210,
                compare: (a, b) => _num(a['utilization_pct']).compareTo(_num(b['utilization_pct'])),
                cellBuilder: (s) {
                  final pct = (_num(s['utilization_pct']) / 100).clamp(0.0, 1.0);
                  final barColor = pct >= 0.9
                      ? const Color(0xFFEF4444)
                      : (pct >= 0.75 ? const Color(0xFFF59E0B) : primary);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${s['used_mb']} / ${s['quota_mb']} MB (${s['utilization_pct']}%)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 6,
                          color: barColor,
                        ),
                      ),
                    ],
                  );
                },
              ),
              CommonGridColumn(
                label: 'Health',
                width: 110,
                compare: (a, b) => '${a['status'] ?? 'healthy'}'.compareTo('${b['status'] ?? 'healthy'}'),
                cellBuilder: (s) => PlatformStatusBadge('${s['status'] ?? 'healthy'}'),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 120,
                cellBuilder: (s) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_canUpdateData)
                      IconButton(
                        tooltip: 'Adjust Storage Quota',
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        onPressed: () async {
                          final updated = await showAdjustQuotaDialog(
                            context,
                            instituteStorage: s,
                          );
                          if (updated && mounted) {
                            showPlatformToast(
                                context, 'Institute quota updated.');
                            await _load();
                          }
                        },
                      ),
                    if (ref.read(platformAuthProvider).canReadModule('institutes'))
                      IconButton(
                        tooltip: 'Open Institute Tenant 360',
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        onPressed: () =>
                            context.go('/platform/institutes/${s['institute_id']}'),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, s) => Card(
              child: ListTile(
                title: Text('${s['institute_name']}'),
                subtitle: Text(
                  '${s['used_mb']} / ${s['quota_mb']} MB • DB ${s['db_rows_estimate'] ?? 0} rows',
                ),
                trailing: PlatformStatusBadge('${s['status'] ?? 'healthy'}'),
                onTap: () => context.go('/platform/institutes/${s['institute_id']}'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBackupTab(Color primary) {
    final autoEnabled = _drPolicy['auto_backup_enabled'] != false;
    final pitrEnabled = _drPolicy['pitr_wal_enabled'] != false;
    final freq = '${_drPolicy['schedule_frequency'] ?? 'daily'}'.toUpperCase();
    final windowIst = '${_drPolicy['schedule_time_ist'] ?? '02:00 IST'}';
    final alg = '${_drPolicy['encryption_algorithm'] ?? 'AES-256-GCM'}';
    final drillStatus = '${_drPolicy['last_drill_status'] ?? 'passed'}';

    final filtered = _backups.where((b) {
      final q = _backupSearch.trim().toLowerCase();
      if (q.isNotEmpty) {
        final code = '${b['backup_code'] ?? ''}'.toLowerCase();
        final institute = '${b['institute_name'] ?? ''}'.toLowerCase();
        if (!code.contains(q) && !institute.contains(q)) return false;
      }
      if (_backupFilter == 'verified' && '${b['status']}' != 'verified') {
        return false;
      }
      if (_backupFilter == 'completed' && '${b['status']}' != 'completed') {
        return false;
      }
      if (_backupFilter == 'single_institute' &&
          '${b['scope']}' != 'single_institute') {
        return false;
      }
      return true;
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = MediaQuery.sizeOf(context).width < 700 ||
            (constraints.hasBoundedHeight && constraints.maxHeight < 650);
        final topCard = PlatformSectionCard(
          title: 'Automated DR Schedule, Encryption & PITR Policy',
          subtitle:
              'Schedule: $freq @ $windowIst • Encryption: $alg • Last Drill: $drillStatus (${_drPolicy['last_drill_rto_seconds'] ?? 0}s)',
          trailing: [
            PlatformStatusBadge(autoEnabled ? 'ACTIVE' : 'PAUSED'),
            if (_canUpdateData)
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _editPolicy,
                icon: Icons.tune_rounded,
                label: 'Configure DR Policy',
              ),
          ],
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              Chip(
                avatar: Icon(
                  pitrEnabled ? Icons.check_circle_rounded : Icons.pause_circle,
                  size: 16,
                  color: pitrEnabled ? primary : Colors.grey,
                ),
                label: Text('PITR WAL Streaming: ${pitrEnabled ? 'Enabled' : 'Disabled'}'),
              ),
              Chip(
                avatar: const Icon(Icons.lock_rounded, size: 15),
                label: Text('Cipher: $alg'),
              ),
              Chip(
                avatar: const Icon(Icons.timer_outlined, size: 15),
                label: Text('RPO SLA: ${_drPolicy['rpo_target_minutes'] ?? 60}m'),
              ),
              Chip(
                avatar: const Icon(Icons.bolt_rounded, size: 15),
                label: Text('RTO SLA: ${_drPolicy['rto_target_minutes'] ?? 45}m'),
              ),
              Chip(
                avatar: const Icon(Icons.history_rounded, size: 15),
                label: Text('Default Retention: ${_drPolicy['default_retention_days'] ?? 30}d'),
              ),
            ],
          ),
        );
        final searchBar = Row(
          children: [
            SizedBox(
              width: 240,
              height: 36,
              child: TextField(
                onChanged: (v) => setState(() => _backupSearch = v),
                decoration: const InputDecoration(
                  hintText: 'Search backup code or institute...',
                  prefixIcon: Icon(Icons.search, size: 16),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final chip in const [
                      ('all', 'All Snapshots'),
                      ('verified', 'Checksum Verified'),
                      ('completed', 'Completed'),
                      ('single_institute', 'Single Institute'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(chip.$2),
                          selected: _backupFilter == chip.$1,
                          onSelected: (_) =>
                              setState(() => _backupFilter = chip.$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
        final grid = CommonGrid<Map<String, dynamic>>(
          title: 'Immutable Backup & DR Snapshot Ledger',
          items: filtered,
          itemKey: (b) => '${b['id'] ?? b['backup_code']}',
          enableSelection: true,
          disableVerticalScroll: compact,
          onRefresh: _load,
          searchMatcher: (b) => '${b['backup_code']} ${b['scope']} ${b['institute_name'] ?? ''} ${b['backup_type']} ${b['status']}',
          filters: [
            CommonGridFilter<Map<String, dynamic>>(
              label: 'Status',
              options: const ['verified', 'completed', 'pending', 'failed'],
              filterFn: (b, opt) => '${b['status']}'.toLowerCase() == opt,
            ),
            CommonGridFilter<Map<String, dynamic>>(
              label: 'Type',
              options: _backups
                  .map((b) => '${b['backup_type'] ?? ''}'.trim())
                  .where((t) => t.isNotEmpty)
                  .toSet()
                  .toList(),
              filterFn: (b, opt) => '${b['backup_type'] ?? ''}'.trim().toLowerCase() == opt.toLowerCase(),
            ),
            CommonGridFilter<Map<String, dynamic>>(
              label: 'Scope',
              options: _backups
                  .map((b) => '${b['scope'] ?? ''}'.trim())
                  .where((sc) => sc.isNotEmpty)
                  .toSet()
                  .toList(),
              filterFn: (b, opt) => '${b['scope'] ?? ''}'.trim().toLowerCase() == opt.toLowerCase(),
            ),
          ],
          bulkActions: (bCtx, selected) => [
            if (_canUpdateData) ...[
              PlatformPageHeader.secondaryButton(
                context: bCtx,
                onPressed: _busyAction ? null : () => _bulkDataStorageAction('verify', selected),
                icon: Icons.verified_outlined,
                label: 'Verify (${selected.length})',
              ),
              PlatformPageHeader.secondaryButton(
                context: bCtx,
                onPressed: _busyAction ? null : () => _bulkDataStorageAction('drill', selected),
                icon: Icons.play_circle_outline_rounded,
                label: 'DR Drill',
              ),
            ],
            if (_canDeleteData)
              PlatformPageHeader.primaryButton(
                onPressed: _busyAction ? null : () => _bulkDataStorageAction('delete_backups', selected),
                icon: Icons.delete_outline,
                label: 'Delete (${selected.length})',
                color: const Color(0xFFEF4444),
              ),
          ],
            columns: [
              CommonGridColumn(
                label: 'Snapshot Code',
                width: 185,
                compare: (a, b) => '${a['backup_code']}'.compareTo('${b['backup_code']}'),
                cellBuilder: (b) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${b['backup_code']}',
                      style: GoogleFonts.jetBrainsMono(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${b['triggered_by_name'] ?? 'Automated'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Scope / Target',
                width: 170,
                compare: (a, b) => '${a['scope']} ${a['institute_name'] ?? ''}'.compareTo('${b['scope']} ${b['institute_name'] ?? ''}'),
                cellBuilder: (b) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${b['scope']}'.replaceAll('_', ' ').toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (b['institute_name'] != null)
                      Text(
                        '${b['institute_name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Type / Size',
                width: 130,
                compare: (a, b) => _num(a['size_mb']).compareTo(_num(b['size_mb'])),
                cellBuilder: (b) =>
                    Text('${b['backup_type']} • ${b['size_mb']} MB'),
              ),
              CommonGridColumn(
                label: 'SHA-256 Digest',
                width: 145,
                compare: (a, b) => '${a['checksum_sha256'] ?? ''}'.compareTo('${b['checksum_sha256'] ?? ''}'),
                cellBuilder: (b) {
                  final sha = '${b['checksum_sha256'] ?? ''}';
                  final shortSha = sha.length > 12 ? '${sha.substring(0, 12)}...' : (sha.isEmpty ? 'N/A' : sha);
                  return InkWell(
                    onTap: sha.isEmpty
                        ? null
                        : () {
                            Clipboard.setData(ClipboardData(text: sha));
                            showPlatformToast(context, 'SHA-256 checksum copied.');
                          },
                    child: Text(
                      shortSha,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11.5,
                        color: primary,
                      ),
                    ),
                  );
                },
              ),
              CommonGridColumn(
                label: 'Status',
                width: 120,
                compare: (a, b) => '${a['status']}'.compareTo('${b['status']}'),
                cellBuilder: (b) => PlatformStatusBadge('${b['status']}'),
              ),
              CommonGridColumn(
                label: 'Retention / Drill',
                width: 145,
                compare: (a, b) => _num(a['retention_days_left']).compareTo(_num(b['retention_days_left'])),
                cellBuilder: (b) {
                  final rto = b['rto_drill_seconds'];
                  final daysLeft = b['retention_days_left'] ?? '-';
                  return Text(
                    rto != null ? '${daysLeft}d left • ${rto}s RTO' : '${daysLeft}d left',
                    style: const TextStyle(fontSize: 12),
                  );
                },
              ),
              CommonGridColumn(
                label: 'DR Actions',
                width: 160,
                cellBuilder: (b) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_canUpdateData) ...[
                      IconButton(
                        tooltip: 'Verify SHA-256 Checksum',
                        icon: const Icon(Icons.verified_outlined, size: 18),
                        onPressed: _busyAction
                            ? null
                            : () => _verifyBackup('${b['id']}'),
                      ),
                      IconButton(
                        tooltip: 'Run DR Sandbox Restore Drill',
                        icon: const Icon(Icons.play_circle_outline_rounded,
                            size: 18),
                        onPressed:
                            _busyAction ? null : () => _runDrDrill('${b['id']}'),
                      ),
                    ],
                    if (_canDeleteData)
                      IconButton(
                        tooltip: 'Delete Backup Snapshot',
                        icon: const Icon(Icons.delete_outline,
                            size: 18, color: Color(0xFFEF4444)),
                        onPressed:
                            _busyAction ? null : () => _deleteBackup('${b['id']}'),
                      ),
                  ],
                ),
              ),
            ],
            mobileCardBuilder: (ctx, b) => Card(
              child: ListTile(
                title: Text('${b['backup_code']}'),
                subtitle: Text('${b['scope']} • ${b['size_mb']} MB'),
                trailing: PlatformStatusBadge('${b['status']}'),
              ),
            ),
          );
        if (compact) {
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                topCard,
                const SizedBox(height: 10),
                searchBar,
                const SizedBox(height: 10),
                grid,
              ],
            ),
          );
        }
        return Column(
          children: [
            topCard,
            const SizedBox(height: 10),
            searchBar,
            const SizedBox(height: 10),
            Expanded(child: grid),
          ],
        );
      },
    );
  }

  Widget _buildDeletionTab(Color primary) {
    final counts = <String, int>{
      'all': _deletions.length,
      'pending_review': 0,
      'dependency_checked': 0,
      'legal_hold': 0,
      'approved': 0,
      'completed': 0,
    };
    for (final d in _deletions) {
      final st = '${d['status'] ?? 'pending_review'}'.toLowerCase();
      if (counts.containsKey(st)) counts[st] = counts[st]! + 1;
    }

    final filtered = _deletions.where((d) {
      if (_deletionFilter == 'all') return true;
      return '${d['status'] ?? ''}'.toLowerCase() == _deletionFilter;
    }).toList();

    return SingleChildScrollView(
      child: Column(
        children: [
        PlatformSectionCard(
          title: 'DPDP Right-to-Erasure & Tenant Purge Pipeline',
          subtitle:
              'Automated pre-flight dependency checks, statutory legal hold guardrails, dual approval, and 30-day DPDP SLA tracking.',
          trailing: [
            if (_canCreateData)
              PlatformPageHeader.primaryButton(
                onPressed: _createDeletionRequest,
                icon: Icons.add_rounded,
                label: 'New Erasure Request',
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final st in const [
                ('all', 'All Requests'),
                ('pending_review', 'Pending Review'),
                ('dependency_checked', 'Deps Checked'),
                ('legal_hold', 'Legal Hold'),
                ('approved', 'Approved'),
                ('completed', 'Completed'),
              ])
                ChoiceChip(
                  label: Text('${st.$2} (${counts[st.$1] ?? 0})'),
                  selected: _deletionFilter == st.$1,
                  onSelected: (_) => setState(() => _deletionFilter = st.$1),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          PlatformSectionCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_user_outlined,
                        size: 42, color: primary),
                    const SizedBox(height: 10),
                    Text(
                      'No deletion workflows match this stage',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Submit a DPDP Act Section 12/17 erasure request to run dependency mapping and legal hold verification.',
                      textAlign: TextAlign.center,
                    ),
                    if (_canCreateData) ...[
                      const SizedBox(height: 14),
                      PlatformPageHeader.primaryButton(
                        onPressed: _createDeletionRequest,
                        icon: Icons.delete_sweep_rounded,
                        label: 'Submit Erasure Request',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final d = filtered[i];
                    final status = '${d['status'] ?? 'pending_review'}';
                    final isHold = d['legal_retention_exception'] == true ||
                        status == 'legal_hold';
                    final isDone = status == 'completed' || status == 'rejected';
                    final dep = Map<String, dynamic>.from(
                        d['dependency_report'] as Map? ?? {});
                    final receipt = '${dep['erasure_receipt_sha256'] ?? ''}';
                    final slaLeft = d['sla_days_left'] ?? 30;

                    return PlatformSectionCard(
                      title:
                          '${d['request_code']} • ${d['institute_name'] ?? d['target_email'] ?? 'Platform Subject'}',
                      subtitle:
                          'Scope: ${'${d['target_scope']}'.toUpperCase()} • Subject: ${d['target_email'] ?? '-'} • Requester: ${d['requester_name']}',
                      trailing: [
                        if (!isDone)
                          Chip(
                            avatar: Icon(
                              Icons.timer_outlined,
                              size: 15,
                              color: (slaLeft is num && slaLeft <= 5)
                                  ? const Color(0xFFEF4444)
                                  : primary,
                            ),
                            label: Text('${slaLeft}d SLA left'),
                          ),
                        PlatformStatusBadge(status),
                      ],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reason: ${d['reason']}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Chip(
                                avatar: const Icon(Icons.people_outline, size: 15),
                                label: Text(
                                    'Users: ${dep['institute_users_count'] ?? 'Unscanned'}'),
                              ),
                              Chip(
                                avatar: const Icon(Icons.receipt_long_outlined, size: 15),
                                label: Text(
                                    'Paid Invoices: ${dep['paid_invoices_count'] ?? 'Unscanned'}'),
                              ),
                              Chip(
                                avatar: const Icon(Icons.support_agent_outlined, size: 15),
                                label: Text(
                                    'Open Tickets: ${dep['open_tickets_count'] ?? '-'}'),
                              ),
                              Chip(
                                avatar: const Icon(Icons.storage_outlined, size: 15),
                                label: Text(
                                    'Storage: ${dep['storage_used_mb'] ?? 0} MB'),
                              ),
                            ],
                          ),
                          if (isHold) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.gavel_rounded,
                                      color: Color(0xFFF59E0B), size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Legal Hold Active: ${d['legal_hold_reason'] ?? 'Statutory retention active'}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (receipt.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Chip(
                              avatar: const Icon(Icons.verified_rounded,
                                  color: Color(0xFF10B981), size: 16),
                              label: Text(
                                'Cryptographic Receipt: ${receipt.length > 24 ? receipt.substring(0, 24) : receipt}...',
                                style: GoogleFonts.jetBrainsMono(fontSize: 11.5),
                              ),
                            ),
                          ],
                          if (!isDone) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (_canUpdateData) ...[
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.fact_check_outlined,
                                        size: 16),
                                    label: const Text('Check Dependencies'),
                                    onPressed: _busyAction
                                        ? null
                                        : () => _processDeletion(
                                            d, 'check_dependencies'),
                                  ),
                                  if (!isHold)
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.gavel_rounded,
                                          size: 16, color: Color(0xFFF59E0B)),
                                      label: const Text('Place Legal Hold'),
                                      onPressed: _busyAction
                                          ? null
                                          : () => _processDeletion(
                                              d, 'legal_hold',
                                              legalHold: true),
                                    )
                                  else
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.lock_open_rounded,
                                          size: 16),
                                      label: const Text('Release Hold'),
                                      onPressed: _busyAction
                                          ? null
                                          : () => _processDeletion(
                                              d, 'release_hold'),
                                    ),
                                  if (!isHold && status != 'approved')
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.thumb_up_outlined,
                                          size: 16, color: Color(0xFF10B981)),
                                      label: const Text('Approve'),
                                      onPressed: _busyAction
                                          ? null
                                          : () => _processDeletion(d, 'approve'),
                                    ),
                                ],
                                if (!isHold && status == 'approved' && _canDeleteData)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFEF4444),
                                      foregroundColor: Colors.white,
                                    ),
                                    icon: const Icon(Icons.delete_forever_rounded,
                                        size: 16),
                                    label: const Text('Execute Erasure'),
                                    onPressed: _busyAction
                                        ? null
                                        : () => _processDeletion(d, 'execute'),
                                  ),
                                if (_canUpdateData)
                                  TextButton(
                                    onPressed: _busyAction
                                        ? null
                                        : () => _processDeletion(d, 'reject'),
                                    child: const Text('Reject'),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  Widget _buildIntegrityTab(Color primary) {
    final tables = _mapList(_integrity['tables']);
    final filtered = tables.where((t) {
      if (_integrityFilter == 'pass') return t['status'] == 'pass';
      if (_integrityFilter == 'attention') return t['status'] != 'pass';
      return true;
    }).toList();

    return Column(
      children: [
        PlatformSectionCard(
          title: 'Multi-Tenant RLS Coverage & Foreign-Key Probe',
          subtitle:
              'Checked ${_integrity['tables_checked'] ?? 0} tenant tables • RLS Enabled: ${_integrity['rls_enabled_count'] ?? 0} (${_integrity['rls_coverage_pct'] ?? 100}%) • Active Policies: ${_integrity['total_policies_count'] ?? 0} • Orphan Issues: ${_integrity['issues_count'] ?? 0}',
          trailing: [
            if (_canUpdateData)
              PlatformPageHeader.primaryButton(
                onPressed: _busyAction ? null : _runIntegrityScan,
                icon: Icons.radar_rounded,
                label: 'Run Live Integrity & RLS Scan',
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in [
                ('all', 'All Tables (${tables.length})'),
                ('pass', 'Healthy & RLS Protected'),
                ('attention', 'Attention Needed'),
              ])
                ChoiceChip(
                  label: Text(f.$2),
                  selected: _integrityFilter == f.$1,
                  onSelected: (_) => setState(() => _integrityFilter = f.$1),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'PostgreSQL Tenant Isolation Audit Matrix',
            items: filtered,
            onRefresh: _runIntegrityScan,
            searchMatcher: (t) => '${t['table_name']} ${t['status']} ${t['rls_enabled'] == true ? 'rls protected' : 'unprotected'}',
            filters: [
              CommonGridFilter<Map<String, dynamic>>(
                label: 'RLS Shield',
                options: const ['protected', 'warning'],
                filterFn: (t, opt) => (t['rls_enabled'] == true ? 'protected' : 'warning') == opt,
              ),
              CommonGridFilter<Map<String, dynamic>>(
                label: 'Probe Status',
                options: const ['pass', 'attention'],
                filterFn: (t, opt) => opt == 'pass' ? t['status'] == 'pass' : t['status'] != 'pass',
              ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Tenant Table',
                width: 240,
                compare: (a, b) => '${a['table_name']}'.compareTo('${b['table_name']}'),
                cellBuilder: (t) => Text(
                  '${t['table_name']}',
                  style: GoogleFonts.jetBrainsMono(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
              CommonGridColumn(
                label: 'Live Rows',
                width: 100,
                compare: (a, b) => _num(a['live_rows']).compareTo(_num(b['live_rows'])),
                cellBuilder: (t) => Text('${t['live_rows'] ?? 0}'),
              ),
              CommonGridColumn(
                label: 'RLS Shield',
                width: 125,
                compare: (a, b) => '${a['rls_enabled'] == true}'.compareTo('${b['rls_enabled'] == true}'),
                cellBuilder: (t) {
                  final rls = t['rls_enabled'] == true;
                  return PlatformStatusBadge(rls ? 'healthy' : 'warning');
                },
              ),
              CommonGridColumn(
                label: 'Policies',
                width: 90,
                compare: (a, b) => _num(a['policy_count']).compareTo(_num(b['policy_count'])),
                cellBuilder: (t) => Text('${t['policy_count'] ?? 0}'),
              ),
              CommonGridColumn(
                label: 'Null / Orphan Rows',
                width: 150,
                compare: (a, b) => (_num(a['null_institute_id_count']) + _num(a['orphaned_institute_id_count'])).compareTo(_num(b['null_institute_id_count']) + _num(b['orphaned_institute_id_count'])),
                cellBuilder: (t) => Text(
                  '${t['null_institute_id_count'] ?? 0} / ${t['orphaned_institute_id_count'] ?? 0}',
                ),
              ),
              CommonGridColumn(
                label: 'Probe Status',
                width: 125,
                compare: (a, b) => '${a['status'] ?? 'pass'}'.compareTo('${b['status'] ?? 'pass'}'),
                cellBuilder: (t) {
                  final st = '${t['status'] ?? 'pass'}';
                  return PlatformStatusBadge(st == 'pass' ? 'verified' : st);
                },
              ),
            ],
            mobileCardBuilder: (ctx, t) => Card(
              child: ListTile(
                title: Text('${t['table_name']}'),
                subtitle: Text(
                  'Rows: ${t['live_rows']} • Policies: ${t['policy_count']} • Orphans: ${t['orphaned_institute_id_count']}',
                ),
                trailing: PlatformStatusBadge(
                  t['status'] == 'pass' ? 'verified' : '${t['status']}',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
