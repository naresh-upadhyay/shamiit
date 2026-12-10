import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';


import '../platform_providers.dart';

import 'platform_school_detail_dialogs.dart';

class PlatformSchoolsScreen extends ConsumerStatefulWidget {
  const PlatformSchoolsScreen({super.key});

  @override
  ConsumerState<PlatformSchoolsScreen> createState() => _PlatformSchoolsScreenState();
}

class _PlatformSchoolsScreenState extends ConsumerState<PlatformSchoolsScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _schools = [];
  int _total = 0;
  int _page = 1;
  int _pageSize = 20;
  String _search = '';
  String _statusFilter = 'All';
  String _planFilter = 'All';
  String _sortBy = 'created_at';
  String _sortDir = 'desc';
  List<String> _planOptions = ['All', 'basic', 'premium', 'enterprise'];

  @override
  void initState() {
    super.initState();
    _load();
    _loadPlans();
  }

  Future<void> _loadPlans() async {
    try {
      final res = await ApiService().get('/platform/subscriptions', useCache: false);
      final plans = (res['data']?['plans'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => '${e['code']}')
          .where((c) => c.isNotEmpty)
          .toList();
      if (mounted && plans.isNotEmpty) {
        setState(() => _planOptions = ['All', ...plans]);
      }
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiService().get(
        '/platform/schools',
        query: {
          if (_search.isNotEmpty) 'search': _search,
          if (_statusFilter != 'All') 'status': _statusFilter,
          if (_planFilter != 'All') 'plan_code': _planFilter,
          'sort_by': _sortBy,
          'sort_dir': _sortDir,
          'page': _page,
          'page_size': _pageSize,
        },
        useCache: false,
      );
      if (res['success'] == true && res['data'] is Map) {
        final d = res['data'] as Map;
        setState(() {
          _schools = (d['items'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _total = (d['total'] as num?)?.toInt() ?? _schools.length;
          _loading = false;
        });
      }
    } catch (e) {
      setState(() => _loading = false);
      if (mounted) showPlatformToast(context, 'Failed to load partners: $e', isError: true);
    }
  }

  Future<void> _exportCsv() async {
    try {
      final csvText = await ApiService().getString('/platform/schools/export');
      downloadFile(csvText, 'shamiit_partners_directory.csv');
      if (mounted) showPlatformToast(context, 'Partners report exported.');
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Export failed: $e', isError: true);
    }
  }

  Future<void> _suspendOrReactivate(Map<String, dynamic> school) async {
    final isSuspended = '${school['status']}'.toLowerCase() == 'suspended';
    final reasonCtrl = TextEditingController();
    final lookups = ref.read(platformLookupsProvider).optionsFor('SUSPENSION_REASON');
    String selectedPreset = lookups.isNotEmpty ? lookups.first.label : 'Subscription Non-Payment';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(),
          title: Text(isSuspended ? 'Reactivate Partner' : 'Suspend Partner'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${school['name']} (${school['school_code'] ?? ''})'),
                  const SizedBox(height: 12),
                  if (!isSuspended && lookups.isNotEmpty) ...[
                    AppSearchableDropdownFormField<String>(
                      value: selectedPreset,
                      labelText: 'Suspension Reason Category',
                      items: lookups.map((e) => e.label).toList(),
                      onChanged: (v) {
                        if (v != null) setS(() => selectedPreset = v);
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: isSuspended ? 'Reactivation Note' : 'Detailed Reason *',
                      hintText: isSuspended ? 'Payment cleared / verified' : 'Specify reason for suspension...',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: isSuspended ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: Text(isSuspended ? 'Reactivate' : 'Suspend'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final reason = isSuspended
        ? (reasonCtrl.text.trim().isEmpty ? 'Reactivated by Platform Admin' : reasonCtrl.text.trim())
        : '$selectedPreset${reasonCtrl.text.trim().isNotEmpty ? " - ${reasonCtrl.text.trim()}" : ""}';

    try {
      await ApiService().post('/platform/schools/${school['id']}/status', {
        'action': isSuspended ? 'reactivate' : 'suspend',
        'reason': reason,
      });
      if (mounted) showPlatformToast(context, isSuspended ? 'Partner reactivated.' : 'Partner suspended.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkStatus(List<Map<String, dynamic>> selected, String action) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: '${action == 'suspend' ? 'Suspend' : 'Activate'} ${selected.length} Partners?',
      message: 'This will update partner portal access for all selected partners and record an audit entry.',
      confirmLabel: action == 'suspend' ? 'Suspend Selected' : 'Activate Selected',
      confirmColor: action == 'suspend' ? const Color(0xFFEF4444) : const Color(0xFF10B981),
    );
    if (!confirm) return;
    try {
      await ApiService().post('/platform/schools/bulk-status', {
        'school_ids': selected.map((e) => e['id']).toList(),
        'action': action,
        'reason': 'Bulk $action from Partner Directory',
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} partners.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lookups = ref.watch(platformLookupsProvider);
    final statusOpts = ['All', ...lookups.optionsFor('SCHOOL_STATUS').map((e) => e.code)];
    if (statusOpts.length == 1) {
      statusOpts.addAll(['active', 'trial', 'grace_period', 'suspended', 'inactive']);
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          PlatformPageHeader(
            eyebrow: 'Partner Ecosystem',
            title: 'Partner Directory',
            subtitle: 'Manage EduSHAMIIT B2B Partners, school licensing quotas, student capacity, revenue share terms, and custom domains.',
            icon: Icons.apartment_rounded,
            isLoading: _loading,
            onRefresh: _load,
            actions: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/domains'),
                icon: Icons.language_outlined,
                label: 'Custom Domains',
              ),
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: _exportCsv,
                icon: Icons.download_rounded,
                label: 'Export CSV',
              ),
              PlatformPageHeader.primaryButton(
                onPressed: () => context.go('/platform/schools/register'),
                icon: Icons.add_business_rounded,
                label: 'Onboard Partner',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AzureGrid<Map<String, dynamic>>(
              title: 'Registered B2B Partners',
              items: _schools,
              loading: _loading,
              enableSelection: true,
              onRowTap: (s) => context.go('/platform/schools/${s['id']}'),
              totalItemsOverride: _total,
              currentPageOverride: _page - 1,
              pageSizeOverride: _pageSize,
              onRefresh: _load,
              onPageChanged: (p) {
                setState(() => _page = p + 1);
                _load();
              },
              onPageSizeChanged: (ps) {
                setState(() {
                  _pageSize = ps;
                  _page = 1;
                });
                _load();
              },
              onSortChanged: (colIdx, sortKey, asc) {
                if (sortKey != null) {
                  setState(() {
                    _sortBy = sortKey;
                    _sortDir = asc ? 'asc' : 'desc';
                  });
                  _load();
                }
              },
              extraCommandFilters: [
                SizedBox(
                  width: 210,
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search name, code, email...',
                      prefixIcon: Icon(Icons.search, size: 16),
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      setState(() {
                        _search = v.trim();
                        _page = 1;
                      });
                      _load();
                    },
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: AppSearchableDropdown<String>(
                    value: _statusFilter,
                    label: 'Status',
                    items: statusOpts,
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _statusFilter = v;
                          _page = 1;
                        });
                        _load();
                      }
                    },
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: AppSearchableDropdown<String>(
                    value: _planOptions.contains(_planFilter) ? _planFilter : 'All',
                    label: 'Plan',
                    items: _planOptions,
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _planFilter = v;
                          _page = 1;
                        });
                        _load();
                      }
                    },
                  ),
                ),
              ],
              bulkActions: (ctx, selected) => [
                PlatformPageHeader.secondaryButton(
                  context: ctx,
                  onPressed: () => _bulkStatus(selected, 'activate'),
                  icon: Icons.check_circle_outline,
                  label: 'Activate (${selected.length})',
                ),
                PlatformPageHeader.primaryButton(
                  onPressed: () => _bulkStatus(selected, 'suspend'),
                  icon: Icons.pause_circle_outline,
                  label: 'Suspend (${selected.length})',
                  color: const Color(0xFFEF4444),
                ),
              ],
              columns: [
                AzureGridColumn(
                  label: 'Partner Organization',
                  width: 240,
                  sortKey: 'name',
                  cellBuilder: (s) => InkWell(
                    onTap: () => context.go('/platform/schools/${s['id']}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('${s['company_name'] ?? s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary)),
                        Text('${s['partner_code'] ?? s['school_code'] ?? ''} • ${s['region'] ?? s['board'] ?? 'IN-NORTH'} • ${s['primary_domain'] ?? s['custom_domain'] ?? 'No custom domain'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                      ],
                    ),
                  ),
                ),
                AzureGridColumn(
                  label: 'Status',
                  width: 130,
                  sortKey: 'status',
                  cellBuilder: (s) => PlatformStatusBadge('${s['status'] ?? 'active'}'),
                ),
                AzureGridColumn(
                  label: 'License & Billing',
                  width: 175,
                  cellBuilder: (s) => InkWell(
                    onTap: () => context.go('/platform/billing?school_id=${s['id']}'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        '${s['plan_name'] ?? s['plan_code'] ?? 'Growth Partner'} →',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                  ),
                ),
                AzureGridColumn(
                  label: 'Schools / Quota',
                  width: 120,
                  sortKey: 'schools_managed',
                  cellBuilder: (s) => Text('${s['schools_count_reported'] ?? s['schools_managed'] ?? 0} / ${s['max_schools_quota'] ?? 25}'),
                ),
                AzureGridColumn(
                  label: 'Students',
                  width: 95,
                  cellBuilder: (s) => Text('${s['students_count_reported'] ?? s['students_count'] ?? 0}'),
                ),
                AzureGridColumn(
                  label: 'Partner Owner',
                  width: 200,
                  cellBuilder: (s) => Text('${s['owner_email'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                AzureGridColumn(
                  label: 'Actions',
                  width: 245,
                  cellBuilder: (s) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Open Partner 360',
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        onPressed: () => context.go('/platform/schools/${s['id']}'),
                      ),
                      IconButton(
                        tooltip: 'Change Partner License',
                        icon: Icon(Icons.workspace_premium_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                        onPressed: () async {
                          if (await showChangeSubscriptionPlanDialog(
                            context,
                            schoolId: '${s['id']}',
                            currentPlanCode: '${s['plan_code'] ?? 'growth_partner'}',
                            currentCycle: '${s['billing_cycle'] ?? 'monthly'}',
                          )) {
                            await _load();
                          }
                        },
                      ),
                      IconButton(
                        tooltip: 'Custom Domain Setup',
                        icon: const Icon(Icons.language_rounded, size: 18, color: Color(0xFF06B6D4)),
                        onPressed: () => context.go('/platform/domains?school_id=${s['id']}'),
                      ),
                      IconButton(
                        tooltip: 'Start Support Session',
                        icon: const Icon(Icons.admin_panel_settings_outlined, size: 18, color: Color(0xFFF59E0B)),
                        onPressed: () => context.go('/platform/support-sessions?school_id=${s['id']}'),
                      ),
                      IconButton(
                        tooltip: '${s['status']}'.toLowerCase() == 'suspended' ? 'Reactivate Partner' : 'Suspend Partner',
                        icon: Icon(
                          '${s['status']}'.toLowerCase() == 'suspended' ? Icons.play_circle_outline : Icons.pause_circle_outline,
                          size: 18,
                          color: '${s['status']}'.toLowerCase() == 'suspended' ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                        ),
                        onPressed: () => _suspendOrReactivate(s),
                      ),
                    ],
                  ),
                ),
              ],
              mobileCardBuilder: (ctx, s) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text('${s['company_name'] ?? s['name']}', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
                  subtitle: Text('${s['partner_code'] ?? s['school_code'] ?? ''} • ${s['plan_name'] ?? ''} • ${s['schools_count_reported'] ?? 0}/${s['max_schools_quota'] ?? 25} schools'),
                  trailing: PlatformStatusBadge('${s['status'] ?? 'active'}'),
                  onTap: () => context.go('/platform/schools/${s['id']}'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
