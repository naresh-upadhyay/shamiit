import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';


import '../platform_providers.dart';

import 'platform_institute_detail_dialogs.dart';

class PlatformInstitutesScreen extends ConsumerStatefulWidget {
  const PlatformInstitutesScreen({super.key});

  @override
  ConsumerState<PlatformInstitutesScreen> createState() => _PlatformInstitutesScreenState();
}

class _PlatformInstitutesScreenState extends ConsumerState<PlatformInstitutesScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _institutes = [];
  int _total = 0;
  int _page = 1;
  int _pageSize = 20;
  int _gridSelectionReset = 0;
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String _statusFilter = 'All';
  String _planFilter = 'All';
  String _regionFilter = 'All';
  String _sortBy = 'created_at';
  String _sortDir = 'desc';
  List<String> _planOptions = ['All', 'basic', 'premium', 'enterprise'];
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _resetFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _searchCtrl.clear();
      _search = '';
      _statusFilter = 'All';
      _planFilter = 'All';
      _regionFilter = 'All';
      _sortBy = 'created_at';
      _sortDir = 'desc';
      _page = 1;
      _gridSelectionReset++;
    });
    _load();
  }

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
        '/platform/institutes',
        query: {
          if (_search.isNotEmpty) 'search': _search,
          if (_statusFilter != 'All') 'status': _statusFilter,
          if (_planFilter != 'All') 'plan_code': _planFilter,
          if (_regionFilter != 'All') 'region': _regionFilter,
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
          _institutes = (d['items'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _total = (d['total'] as num?)?.toInt() ?? _institutes.length;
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
      final csvText = await ApiService().getString('/platform/institutes/export');
      downloadFile(csvText, 'shamiit_partners_directory.csv');
      if (mounted) showPlatformToast(context, 'Partners report exported.');
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Export failed: $e', isError: true);
    }
  }

  Future<void> _suspendOrReactivate(Map<String, dynamic> institute) async {
    final isSuspended = '${institute['status']}'.toLowerCase() == 'suspended';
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
                  Text('${institute['name']} (${institute['institute_code'] ?? ''})'),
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
      await ApiService().post('/platform/institutes/${institute['id']}/status', {
        'action': isSuspended ? 'reactivate' : 'suspend',
        'reason': reason,
      });
      if (mounted) showPlatformToast(context, isSuspended ? 'Partner reactivated.' : 'Partner suspended.');
      setState(() => _gridSelectionReset++);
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
      await ApiService().post('/platform/institutes/bulk-status', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'action': action,
        'reason': 'Bulk $action from Partner Directory',
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} partners.');
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkDelete(List<Map<String, dynamic>> selected) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Offboard ${selected.length} Partner(s)?',
      message: 'This will soft-delete and deactivate the selected B2B partner organizations and release custom domain mappings.',
      confirmLabel: 'Delete Selected',
      confirmColor: const Color(0xFFEF4444),
    );
    if (!confirm) return;
    try {
      await ApiService().post('/platform/partners/bulk-delete', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'reason': 'Bulk delete from Partner Directory',
      });
      if (mounted) showPlatformToast(context, 'Removed ${selected.length} partner(s).');
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkAssignPlan(List<Map<String, dynamic>> selected) async {
    final plans = _planOptions.where((p) => p != 'All').toList();
    if (plans.isEmpty) return;
    String selectedPlan = plans.first;
    final cycleOpts = ref.read(platformLookupsProvider).optionsFor('BILLING_CYCLE');
    final cycles = cycleOpts.isNotEmpty
        ? cycleOpts.map((e) => e.code).toList()
        : ['monthly', 'yearly', 'trial'];
    String selectedCycle = cycles.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 420),
          title: Text('Assign License Plan (${selected.length} Partners)',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSearchableDropdown<String>(
                label: 'License Plan Tier',
                value: selectedPlan,
                items: plans,
                compact: false,
                pinAllOption: false,
                onChanged: (v) {
                  if (v != null) setS(() => selectedPlan = v);
                },
              ),
              const SizedBox(height: 12),
              AppSearchableDropdown<String>(
                label: 'Billing Cycle',
                value: selectedCycle,
                items: cycles,
                compact: false,
                pinAllOption: false,
                onChanged: (v) {
                  if (v != null) setS(() => selectedCycle = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply Plan')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ApiService().post('/platform/partners/bulk-plan', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'plan_code': selectedPlan,
        'billing_cycle': selectedCycle,
      });
      if (mounted) showPlatformToast(context, 'Assigned $selectedPlan to ${selected.length} partner(s).');
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _quickEditPartner(Map<String, dynamic> partner) async {
    final nameCtrl = TextEditingController(text: '${partner['company_name'] ?? partner['name'] ?? ''}');
    final emailCtrl = TextEditingController(text: '${partner['institute_email'] ?? partner['owner_email'] ?? ''}');
    final phoneCtrl = TextEditingController(text: '${partner['phone'] ?? ''}');
    final addrCtrl = TextEditingController(text: '${partner['address'] ?? ''}');
    final domainCtrl = TextEditingController(text: '${partner['primary_domain'] ?? partner['custom_domain'] ?? ''}');
    final lookups = ref.read(platformLookupsProvider);
    final boardOpts = lookups.optionsFor('INSTITUTE_BOARD');
    final regionOpts = lookups.optionsFor('PARTNER_REGION');
    final boards = boardOpts.isNotEmpty
        ? boardOpts.map((e) => e.label).toList()
        : ['CBSE', 'ICSE', 'State Board', 'IB', 'Multi-Board'];
    final regions = regionOpts.isNotEmpty
        ? regionOpts.map((e) => e.code).toList()
        : ['IN-NORTH', 'IN-WEST', 'IN-SOUTH', 'IN-EAST', 'GLOBAL'];
    String selectedBoard = '${partner['board'] ?? boards.first}';
    if (!boards.contains(selectedBoard)) boards.insert(0, selectedBoard);
    String selectedRegion = '${partner['region'] ?? regions.first}';
    if (!regions.contains(selectedRegion)) regions.insert(0, selectedRegion);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 500),
          title: Text('Quick Edit Partner • ${partner['partner_code'] ?? partner['institute_code'] ?? ''}',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Partner Company Name *')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Contact Email'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppSearchableDropdown<String>(
                          label: 'Board / Focus',
                          value: selectedBoard,
                          items: boards,
                          compact: false,
                          pinAllOption: false,
                          onChanged: (v) {
                            if (v != null) setS(() => selectedBoard = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppSearchableDropdown<String>(
                          label: 'Region',
                          value: selectedRegion,
                          items: regions,
                          compact: false,
                          pinAllOption: false,
                          onChanged: (v) {
                            if (v != null) setS(() => selectedRegion = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: domainCtrl, decoration: const InputDecoration(labelText: 'Custom Domain (optional)')),
                  const SizedBox(height: 10),
                  TextField(controller: addrCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Office Address')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                try {
                  await ApiService().put('/platform/partners/${partner['id']}/profile', {
                    'name': nameCtrl.text.trim(),
                    'institute_email': emailCtrl.text.trim(),
                    'phone': phoneCtrl.text.trim(),
                    'address': addrCtrl.text.trim(),
                    'board': selectedBoard,
                    'custom_domain': domainCtrl.text.trim(),
                    'academic_config': {'region': selectedRegion},
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted) showPlatformToast(context, 'Partner details updated.');
      _load();
    }
  }

  Future<void> _deletePartner(Map<String, dynamic> partner) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Archive Partner Organization?',
      message: 'Archive "${partner['company_name'] ?? partner['name']}" and release its active custom domain bindings? All partner data is preserved and can be restored later from the Archived filter.',
      confirmLabel: 'Archive Partner',
      confirmColor: const Color(0xFFEF4444),
    );
    if (!confirm) return;
    try {
      await ApiService().delete('/platform/partners/${partner['id']}');
      if (mounted) showPlatformToast(context, 'Partner archived. You can restore it anytime from Status: Archived.');
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _restorePartner(Map<String, dynamic> partner) async {
    final prevDom = '${partner['archived_domain'] ?? partner['archived_primary_domain'] ?? ''}'.trim();
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Restore Archived Partner?',
      message: prevDom.isNotEmpty
          ? 'Recover "${partner['company_name'] ?? partner['name']}" and restore its access? Previous domain "$prevDom" will be re-bound automatically if still available.'
          : 'Recover "${partner['company_name'] ?? partner['name']}" from archive and reactivate access?',
      confirmLabel: 'Restore Partner',
      confirmColor: const Color(0xFF10B981),
    );
    if (!confirm) return;
    try {
      final res = await ApiService().post('/platform/partners/${partner['id']}/restore', {});
      final skipped = res['data']?['domain_conflict_skipped'] == true;
      if (mounted) {
        showPlatformToast(
          context,
          skipped
              ? 'Partner restored without previous domain (now assigned elsewhere).'
              : 'Partner restored successfully.',
        );
      }
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkRestore(List<Map<String, dynamic>> selected) async {
    final confirm = await showPlatformConfirmDialog(
      context,
      title: 'Restore ${selected.length} Archived Partner(s)?',
      message: 'This will recover the selected partners from archive and re-attach their previous domains if still unclaimed.',
      confirmLabel: 'Restore Selected',
      confirmColor: const Color(0xFF10B981),
    );
    if (!confirm) return;
    try {
      final res = await ApiService().post('/platform/partners/bulk-restore', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'reason': 'Bulk restore from Partner Directory',
      });
      final cnt = res['data']?['restored_count'] ?? selected.length;
      if (mounted) showPlatformToast(context, 'Restored $cnt partner(s).');
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lookups = ref.watch(platformLookupsProvider);
    final statusOpts = ['All', ...lookups.optionsFor('INSTITUTE_STATUS').map((e) => e.code)];
    if (statusOpts.length == 1) {
      statusOpts.addAll(['active', 'trial', 'grace_period', 'suspended', 'inactive', 'archived']);
    } else if (!statusOpts.any((s) => s.toLowerCase() == 'archived')) {
      statusOpts.add('archived');
    }
    final regionOpts = ['All', ...lookups.optionsFor('PARTNER_REGION').map((e) => e.code)];
    if (regionOpts.length == 1) {
      regionOpts.addAll(['IN-NORTH', 'IN-WEST', 'IN-SOUTH', 'IN-EAST', 'GLOBAL']);
    }
    final visibleInstitutes = _regionFilter == 'All'
        ? _institutes
        : _institutes
            .where((s) => '${s['region'] ?? s['board'] ?? ''}'.toUpperCase() == _regionFilter.toUpperCase())
            .toList();

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          PlatformPageHeader(
            eyebrow: 'Partner Ecosystem',
            title: 'Partner Directory',
            subtitle: 'Manage EduSHAMIIT B2B Partners, institute licensing quotas, student capacity, revenue share terms, and custom domains.',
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
                onPressed: () => context.go('/platform/institutes/register'),
                icon: Icons.add_business_rounded,
                label: 'Onboard Partner',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: CommonGrid<Map<String, dynamic>>(
              title: 'Registered B2B Partners',
              items: visibleInstitutes,
              itemKey: (s) => '${s['id'] ?? s['partner_code'] ?? s['institute_code']}',
              selectionResetVersion: _gridSelectionReset,
              loading: _loading,
              enableSelection: true,
              hasActiveFilters: _search.isNotEmpty ||
                  _statusFilter != 'All' ||
                  _planFilter != 'All' ||
                  _regionFilter != 'All' ||
                  _sortBy != 'created_at' ||
                  _sortDir != 'desc',
              onResetFilters: _resetFilters,
              onRowTap: (s) => context.go('/platform/institutes/${s['id']}'),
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
                    controller: _searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search name, code, email...',
                      prefixIcon: Icon(Icons.search, size: 16),
                      isDense: true,
                    ),
                    onChanged: (v) {
                      _searchDebounce?.cancel();
                      _searchDebounce = Timer(const Duration(milliseconds: 350), () {
                        if (!mounted) return;
                        setState(() {
                          _search = v.trim();
                          _page = 1;
                        });
                        _load();
                      });
                    },
                    onSubmitted: (v) {
                      _searchDebounce?.cancel();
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
                SizedBox(
                  width: 150,
                  child: AppSearchableDropdown<String>(
                    value: regionOpts.contains(_regionFilter) ? _regionFilter : 'All',
                    label: 'Region',
                    items: regionOpts,
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _regionFilter = v;
                          _page = 1;
                        });
                        _load();
                      }
                    },
                  ),
                ),
              ],
              bulkActions: (ctx, selected) {
                final hasArchived = selected.any((s) => s['is_archived'] == true || '${s['status']}'.toLowerCase() == 'archived');
                if (hasArchived || _statusFilter.toLowerCase() == 'archived') {
                  return [
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _bulkRestore(selected),
                      icon: Icons.restore_from_trash_rounded,
                      label: 'Restore (${selected.length})',
                      color: const Color(0xFF10B981),
                    ),
                  ];
                }
                return [
                  PlatformPageHeader.secondaryButton(
                    context: ctx,
                    onPressed: () => _bulkStatus(selected, 'activate'),
                    icon: Icons.check_circle_outline,
                    label: 'Activate (${selected.length})',
                  ),
                  PlatformPageHeader.secondaryButton(
                    context: ctx,
                    onPressed: () => _bulkAssignPlan(selected),
                    icon: Icons.workspace_premium_outlined,
                    label: 'Assign Plan',
                  ),
                  PlatformPageHeader.primaryButton(
                    onPressed: () => _bulkStatus(selected, 'suspend'),
                    icon: Icons.pause_circle_outline,
                    label: 'Suspend (${selected.length})',
                    color: const Color(0xFFF59E0B),
                  ),
                  PlatformPageHeader.primaryButton(
                    onPressed: () => _bulkDelete(selected),
                    icon: Icons.archive_outlined,
                    label: 'Archive (${selected.length})',
                    color: const Color(0xFFEF4444),
                  ),
                ];
              },
              columns: [
                CommonGridColumn(
                  label: 'Partner Organization',
                  width: 240,
                  sortKey: 'name',
                  cellBuilder: (s) => InkWell(
                    onTap: () => context.go('/platform/institutes/${s['id']}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('${s['company_name'] ?? s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary)),
                        Text('${s['partner_code'] ?? s['institute_code'] ?? ''} • ${s['region'] ?? s['board'] ?? 'IN-NORTH'} • ${s['primary_domain'] ?? s['custom_domain'] ?? 'No custom domain'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                      ],
                    ),
                  ),
                ),
                CommonGridColumn(
                  label: 'Status',
                  width: 130,
                  sortKey: 'status',
                  cellBuilder: (s) => PlatformStatusBadge('${s['status'] ?? 'active'}'),
                ),
                CommonGridColumn(
                  label: 'License & Billing',
                  width: 175,
                  sortKey: 'plan_name',
                  cellBuilder: (s) => InkWell(
                    onTap: () => context.go('/platform/billing?institute_id=${s['id']}'),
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
                CommonGridColumn(
                  label: 'Institutes / Quota',
                  width: 150,
                  sortKey: 'institutes_managed',
                  cellBuilder: (s) => Text('${s['institutes_count_reported'] ?? s['institutes_managed'] ?? 0} / ${s['max_institutes_quota'] ?? 25}'),
                ),
                CommonGridColumn(
                  label: 'Students',
                  width: 105,
                  sortKey: 'students_count',
                  cellBuilder: (s) => Text('${s['students_count_reported'] ?? s['students_count'] ?? 0}'),
                ),
                CommonGridColumn(
                  label: 'Partner Owner',
                  width: 210,
                  sortKey: 'owner_email',
                  cellBuilder: (s) => Text('${s['owner_email'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                CommonGridColumn(
                  label: 'Actions',
                  width: 320,
                  cellBuilder: (s) {
                    final isArchived = s['is_archived'] == true || '${s['status']}'.toLowerCase() == 'archived';
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Open Partner 360',
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          onPressed: () => context.go('/platform/institutes/${s['id']}'),
                        ),
                        if (isArchived)
                          IconButton(
                            tooltip: 'Restore Archived Partner',
                            icon: const Icon(Icons.restore_from_trash_rounded, size: 19, color: Color(0xFF10B981)),
                            onPressed: () => _restorePartner(s),
                          )
                        else ...[
                          IconButton(
                            tooltip: 'Quick Edit Partner',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => _quickEditPartner(s),
                          ),
                          IconButton(
                            tooltip: 'Change Partner License',
                            icon: Icon(Icons.workspace_premium_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                            onPressed: () async {
                              if (await showChangeSubscriptionPlanDialog(
                                context,
                                instituteId: '${s['id']}',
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
                            onPressed: () => context.go('/platform/domains?institute_id=${s['id']}'),
                          ),
                          IconButton(
                            tooltip: 'Start Support Session',
                            icon: const Icon(Icons.admin_panel_settings_outlined, size: 18, color: Color(0xFFF59E0B)),
                            onPressed: () => context.go('/platform/support-sessions?institute_id=${s['id']}'),
                          ),
                          IconButton(
                            tooltip: '${s['status']}'.toLowerCase() == 'suspended' ? 'Reactivate Partner' : 'Suspend Partner',
                            icon: Icon(
                              '${s['status']}'.toLowerCase() == 'suspended' ? Icons.play_circle_outline : Icons.pause_circle_outline,
                              size: 18,
                              color: '${s['status']}'.toLowerCase() == 'suspended' ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                            ),
                            onPressed: () => _suspendOrReactivate(s),
                          ),
                          IconButton(
                            tooltip: 'Archive Partner',
                            icon: const Icon(Icons.archive_outlined, size: 18, color: Color(0xFFEF4444)),
                            onPressed: () => _deletePartner(s),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
              mobileCardBuilder: (ctx, s) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text('${s['company_name'] ?? s['name']}', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
                  subtitle: Text('${s['partner_code'] ?? s['institute_code'] ?? ''} • ${s['plan_name'] ?? ''} • ${s['institutes_count_reported'] ?? 0}/${s['max_institutes_quota'] ?? 25} institutes'),
                  trailing: PlatformStatusBadge('${s['status'] ?? 'active'}'),
                  onTap: () => context.go('/platform/institutes/${s['id']}'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
