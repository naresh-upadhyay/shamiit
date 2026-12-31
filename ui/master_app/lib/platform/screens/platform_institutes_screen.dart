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
  String _entityTypeFilter = 'all'; // all | partner | institute
  String _partnerOwnerFilter = 'All';
  bool _includeArchived = false;
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _partnerOwnerOpts = [];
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
      _entityTypeFilter = 'all';
      _partnerOwnerFilter = 'All';
      _includeArchived = false;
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
    _loadPartnerOwnerOptions();
  }

  Future<void> _loadPartnerOwnerOptions() async {
    try {
      final res = await ApiService().get(
        '/platform/institutes',
        query: {
          'entity_type': 'partner',
          'include_archived': 'true',
          'page': 1,
          'page_size': 200,
          'sort_by': 'name',
          'sort_dir': 'asc',
        },
        useCache: false,
      );
      if (res['success'] == true && res['data'] is Map && mounted) {
        final list = ((res['data'] as Map)['items'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        setState(() => _partnerOwnerOpts = list);
      }
    } catch (_) {}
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
          'entity_type': _entityTypeFilter,
          if (_partnerOwnerFilter != 'All') 'partner_id': _partnerOwnerFilter,
          if (_includeArchived) 'include_archived': 'true',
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
          _summary = Map<String, dynamic>.from((d['summary'] as Map?) ?? {});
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

  static const List<Map<String, String>> _lifecycleStatuses = [
    {'code': 'active', 'label': 'Active', 'desc': 'Full partner portal & custom domain access'},
    {'code': 'trial', 'label': 'Trial', 'desc': 'Active evaluation period with trial quota'},
    {'code': 'grace_period', 'label': 'Grace Period', 'desc': 'Temporary billing grace access before suspension'},
    {'code': 'suspended', 'label': 'Suspended', 'desc': 'Block portal logins & disable active domains (requires reason)'},
    {'code': 'inactive', 'label': 'Inactive', 'desc': 'Pause partner operations without archiving data'},
    {'code': 'archived', 'label': 'Archived', 'desc': 'Soft-delete partner & release custom domains (recoverable)'},
  ];

  Future<void> _changeStatusDialog(Map<String, dynamic> partner) async {
    final currentStatus = (partner['is_archived'] == true)
        ? 'archived'
        : '${partner['status'] ?? 'active'}'.toLowerCase();
    String selectedStatus = _lifecycleStatuses.any((s) => s['code'] == currentStatus)
        ? currentStatus
        : 'active';
    final reasonCtrl = TextEditingController();
    final suspPresets = ref.read(platformLookupsProvider).optionsFor('SUSPENSION_REASON');
    String selectedPreset = suspPresets.isNotEmpty ? suspPresets.first.label : 'Subscription Non-Payment';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 480),
          title: Text('Change Partner Status', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${partner['company_name'] ?? partner['name']} (${partner['partner_code'] ?? partner['institute_code'] ?? ''})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  AppSearchableDropdownFormField<String>(
                    value: selectedStatus,
                    labelText: 'Target Lifecycle Status',
                    items: _lifecycleStatuses.map((e) => e['code']!).toList(),
                    itemLabel: (code) {
                      final entry = _lifecycleStatuses.firstWhere((e) => e['code'] == code, orElse: () => {'label': code});
                      return entry['label']!;
                    },
                    onChanged: (v) {
                      if (v != null) setS(() => selectedStatus = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _lifecycleStatuses.firstWhere((e) => e['code'] == selectedStatus, orElse: () => {'desc': ''})['desc'] ?? '',
                    style: TextStyle(
                      fontSize: 12,
                      color: (selectedStatus == 'archived' || selectedStatus == 'suspended')
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  if (selectedStatus == 'suspended' && suspPresets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    AppSearchableDropdownFormField<String>(
                      value: selectedPreset,
                      labelText: 'Suspension Reason Category',
                      items: suspPresets.map((e) => e.label).toList(),
                      onChanged: (v) {
                        if (v != null) setS(() => selectedPreset = v);
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: selectedStatus == 'suspended' ? 'Audit / Suspension Reason *' : 'Audit Note / Reason',
                      hintText: selectedStatus == 'suspended'
                          ? 'Specify mandatory reason for suspension...'
                          : 'Reason for status transition (recorded in audit log)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (selectedStatus == 'suspended' && reasonCtrl.text.trim().isEmpty && selectedPreset.isEmpty) return;
                Navigator.pop(ctx, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: (selectedStatus == 'archived' || selectedStatus == 'suspended')
                    ? const Color(0xFFEF4444)
                    : Theme.of(ctx).colorScheme.primary,
                foregroundColor: Colors.white,
              ),
              child: Text(selectedStatus == 'archived' ? 'Archive Partner' : 'Apply Status'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    final reason = selectedStatus == 'suspended'
        ? '$selectedPreset${reasonCtrl.text.trim().isNotEmpty ? " - ${reasonCtrl.text.trim()}" : ""}'
        : (reasonCtrl.text.trim().isEmpty ? 'Status changed to $selectedStatus' : reasonCtrl.text.trim());

    try {
      await ApiService().post('/platform/institutes/${partner['id']}/status', {
        'action': selectedStatus,
        'reason': reason,
      });
      if (mounted) {
        showPlatformToast(
          context,
          selectedStatus == 'archived'
              ? 'Partner archived cleanly & domains released.'
              : 'Partner status updated to $selectedStatus.',
        );
      }
      setState(() => _gridSelectionReset++);
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkChangeStatusDialog(List<Map<String, dynamic>> selected) async {
    String selectedStatus = 'active';
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 440),
          title: Text('Change Status (${selected.length} Partners)', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSearchableDropdownFormField<String>(
                value: selectedStatus,
                labelText: 'New Status for Selected',
                items: _lifecycleStatuses.map((e) => e['code']!).toList(),
                itemLabel: (code) => _lifecycleStatuses.firstWhere((e) => e['code'] == code)['label']!,
                onChanged: (v) {
                  if (v != null) setS(() => selectedStatus = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: selectedStatus == 'suspended' ? 'Audit Reason *' : 'Audit Reason (optional)',
                  hintText: 'Reason for bulk update...',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: (selectedStatus == 'archived' || selectedStatus == 'suspended')
                    ? const Color(0xFFEF4444)
                    : Theme.of(ctx).colorScheme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Apply Bulk Status'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final reason = reasonCtrl.text.trim().isEmpty
        ? 'Bulk status change to $selectedStatus from Partner Directory'
        : reasonCtrl.text.trim();
    try {
      await ApiService().post('/platform/institutes/bulk-status', {
        'institute_ids': selected.map((e) => e['id']).toList(),
        'action': selectedStatus,
        'reason': reason,
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} partner(s) to $selectedStatus.');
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
    final statusOpts = ['All', 'all_incl_archived', ...lookups.optionsFor('INSTITUTE_STATUS').map((e) => e.code)];
    for (final st in const ['active', 'trial', 'grace_period', 'suspended', 'inactive', 'archived']) {
      if (!statusOpts.any((s) => s.toLowerCase() == st)) {
        statusOpts.add(st);
      }
    }
    String statusLabel(String code) {
      switch (code.toLowerCase()) {
        case 'all':
          return 'Active (Non-Archived)';
        case 'all_incl_archived':
          return 'All (incl. Archived)';
        case 'archived':
          return 'Archived Only';
        case 'grace_period':
          return 'Grace Period';
        default:
          return code.isEmpty ? code : '${code[0].toUpperCase()}${code.substring(1)}';
      }
    }
    final activeTotal = (_summary['active_total'] as num?)?.toInt() ?? _total;
    final partnersCount = (_summary['partners_count'] as num?)?.toInt() ?? 0;
    final institutesCount = (_summary['institutes_count'] as num?)?.toInt() ?? 0;
    final archivedCount = (_summary['archived_count'] as num?)?.toInt() ?? 0;
    final totalTaggedPeople = (_summary['total_tagged_people'] as num?)?.toInt() ?? 0;

    final regionOpts = ['All', ...lookups.optionsFor('PARTNER_REGION').map((e) => e.code)];
    if (regionOpts.length == 1) {
      regionOpts.addAll(['IN-NORTH', 'IN-WEST', 'IN-SOUTH', 'IN-EAST', 'GLOBAL']);
    }
    final visibleInstitutes = _regionFilter == 'All'
        ? _institutes
        : _institutes
            .where((s) => '${s['region'] ?? s['board'] ?? ''}'.toUpperCase() == _regionFilter.toUpperCase())
            .toList();

    Widget buildViewChip({
      required String label,
      required IconData icon,
      required bool selected,
      required VoidCallback onTap,
      Color? accent,
    }) {
      final cs = Theme.of(context).colorScheme;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final col = accent ?? cs.primary;
      return InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? col : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? col : (accent != null ? accent.withValues(alpha: 0.4) : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1))),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: selected ? Colors.white : (accent ?? (isDark ? Colors.white70 : const Color(0xFF475569)))),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : (accent ?? (isDark ? Colors.white : const Color(0xFF1E293B))),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final useOuterScroll =
            Responsive.isMobile(context) || constraints.maxHeight < 680;
        final gridWidget = CommonGrid<Map<String, dynamic>>(
          disableVerticalScroll: useOuterScroll,
          title: _statusFilter.toLowerCase() == 'archived'
              ? 'Archived Partners & Institutes'
              : (_entityTypeFilter == 'partner'
                  ? 'Registered B2B Partners'
                  : (_entityTypeFilter == 'institute'
                      ? 'Partner-Owned Institutes'
                      : 'Partners & Institutes Directory')),
              items: visibleInstitutes,
              itemKey: (s) => '${s['id'] ?? s['partner_code'] ?? s['institute_code']}',
              selectionResetVersion: _gridSelectionReset,
              loading: _loading,
              enableSelection: true,
              hasActiveFilters: _search.isNotEmpty ||
                  _statusFilter != 'All' ||
                  _planFilter != 'All' ||
                  _regionFilter != 'All' ||
                  _entityTypeFilter != 'all' ||
                  _partnerOwnerFilter != 'All' ||
                  _includeArchived ||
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
                  width: 170,
                  child: AppSearchableDropdown<String>(
                    value: statusOpts.contains(_statusFilter) ? _statusFilter : 'All',
                    label: 'Status',
                    items: statusOpts,
                    itemLabel: statusLabel,
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _statusFilter = v;
                          _includeArchived = v == 'all_incl_archived';
                          _page = 1;
                        });
                        _load();
                      }
                    },
                  ),
                ),
                if (_partnerOwnerOpts.isNotEmpty)
                  SizedBox(
                    width: 185,
                    child: AppSearchableDropdown<String>(
                      value: _partnerOwnerOpts.any((p) => '${p['id']}' == _partnerOwnerFilter)
                          ? _partnerOwnerFilter
                          : 'All',
                      label: 'Owner Partner',
                      items: ['All', ..._partnerOwnerOpts.map((p) => '${p['id']}')],
                      itemLabel: (id) {
                        if (id == 'All') return 'All Partners';
                        final m = _partnerOwnerOpts.firstWhere((p) => '${p['id']}' == id, orElse: () => {});
                        return '${m['company_name'] ?? m['name'] ?? id}';
                      },
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _partnerOwnerFilter = v;
                            if (v != 'All') _entityTypeFilter = 'institute';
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
                final pAuth = ref.read(platformAuthProvider);
                final canUpdateInst = pAuth.hasAnyPermission(const ['platform.institutes.update', 'platform.institutes.suspend']);
                final canDeleteInst = pAuth.hasPermission('platform.institutes.delete');
                final hasArchived = selected.any((s) => s['is_archived'] == true || '${s['status']}'.toLowerCase() == 'archived');
                if (hasArchived || _statusFilter.toLowerCase() == 'archived') {
                  return [
                    if (canDeleteInst || canUpdateInst)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _bulkRestore(selected),
                        icon: Icons.restore_from_trash_rounded,
                        label: 'Restore (${selected.length})',
                        color: const Color(0xFF10B981),
                      ),
                  ];
                }
                return [
                  if (canUpdateInst) ...[
                    PlatformPageHeader.secondaryButton(
                      context: ctx,
                      onPressed: () => _bulkChangeStatusDialog(selected),
                      icon: Icons.published_with_changes_rounded,
                      label: 'Change Status (${selected.length})',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: ctx,
                      onPressed: () => _bulkAssignPlan(selected),
                      icon: Icons.workspace_premium_outlined,
                      label: 'Assign Plan',
                    ),
                  ],
                  if (canDeleteInst)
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
                  label: 'Organization & Type',
                  width: 235,
                  sortKey: 'name',
                  cellBuilder: (s) {
                    final isPartner = s['is_partner'] == true || '${s['entity_type']}'.toUpperCase() == 'PARTNER';
                    final ownerName = '${s['owner_partner_name'] ?? ''}'.trim();
                    final ownerId = '${s['owner_partner_id'] ?? ''}'.trim();
                    return InkWell(
                      onTap: () => context.go('/platform/institutes/${s['id']}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: (isPartner ? const Color(0xFF7C3AED) : const Color(0xFF0EA5E9)).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  isPartner ? 'PARTNER' : 'INSTITUTE',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: isPartner ? const Color(0xFF7C3AED) : const Color(0xFF0284C7),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  '${s['company_name'] ?? s['name']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${s['partner_code'] ?? s['institute_code'] ?? ''} • ${s['region'] ?? s['board'] ?? 'IN-NORTH'} • ${s['primary_domain'] ?? s['custom_domain'] ?? 'No domain'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          ),
                          if (!isPartner && ownerName.isNotEmpty)
                            InkWell(
                              onTap: ownerId.isNotEmpty ? () => context.go('/platform/institutes/$ownerId') : null,
                              child: Text(
                                'Partner: $ownerName',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF7C3AED)),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                CommonGridColumn(
                  label: 'Status',
                  width: 122,
                  sortKey: 'status',
                  cellBuilder: (s) {
                    final isArch = s['is_archived'] == true || '${s['status']}'.toLowerCase() == 'archived';
                    return Tooltip(
                      message: isArch ? 'Click to restore archived partner' : 'Click to change partner status',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => isArch ? _restorePartner(s) : _changeStatusDialog(s),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PlatformStatusBadge('${s['status'] ?? 'active'}'),
                            if (!isArch)
                              const Padding(
                                padding: EdgeInsets.only(left: 2),
                                child: Icon(Icons.arrow_drop_down_rounded, size: 15, color: Color(0xFF64748B)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                CommonGridColumn(
                  label: 'License & Billing',
                  width: 130,
                  sortKey: 'plan_name',
                  cellBuilder: (s) => InkWell(
                    onTap: () => context.go('/platform/billing?institute_id=${s['id']}'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        '${s['plan_name'] ?? s['plan_code'] ?? 'Growth Partner'} →',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                  ),
                ),
                CommonGridColumn(
                  label: 'Institutes / Owner',
                  width: 145,
                  sortKey: 'institutes_managed',
                  cellBuilder: (s) {
                    final isPartner = s['is_partner'] == true || '${s['entity_type']}'.toUpperCase() == 'PARTNER';
                    if (isPartner) {
                      final ownedCnt = (s['institutes_count_reported'] ?? s['institutes_managed'] ?? 0) as num;
                      final quota = (s['max_institutes_quota'] ?? 25) as num;
                      return Tooltip(
                        message: ownedCnt > 0 ? 'Click to filter Institutes owned by ${s['company_name'] ?? s['name']}' : '0 institutes added under this partner',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            setState(() {
                              _entityTypeFilter = 'institute';
                              _partnerOwnerFilter = '${s['id']}';
                              _statusFilter = 'All';
                              _includeArchived = false;
                              _page = 1;
                            });
                            _load();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (ownedCnt > 0 ? const Color(0xFF10B981) : const Color(0xFF64748B)).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$ownedCnt / $quota inst.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: ownedCnt > 0 ? const Color(0xFF059669) : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    final ownerName = '${s['owner_partner_name'] ?? 'Direct / HQ'}'.trim();
                    final ownerId = '${s['owner_partner_id'] ?? ''}'.trim();
                    return InkWell(
                      onTap: ownerId.isNotEmpty ? () => context.go('/platform/institutes/$ownerId') : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.business_rounded, size: 13, color: Color(0xFF7C3AED)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              ownerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: ownerId.isNotEmpty ? const Color(0xFF7C3AED) : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                CommonGridColumn(
                  label: 'Tagged People',
                  width: 118,
                  sortKey: 'tagged_people_count',
                  cellBuilder: (s) {
                    final direct = (s['tagged_people_count'] as num?)?.toInt() ?? 0;
                    final net = (s['network_tagged_people_count'] as num?)?.toInt() ?? direct;
                    final isPartner = s['is_partner'] == true || '${s['entity_type']}'.toUpperCase() == 'PARTNER';
                    return Tooltip(
                      message: isPartner && net > direct
                          ? '$direct direct Partner user(s) • $net total across Partner & owned Institutes (click to view in Identity Hub)'
                          : '$direct person(s) tagged in Central Login (click to view in Identity Hub)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => context.go('/platform/identity?tab=1&org_id=${s['id']}'),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '$direct tagged',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF7C3AED)),
                              ),
                            ),
                            if (isPartner && net > direct)
                              Text(
                                '$net in network',
                                style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                CommonGridColumn(
                  label: 'Students',
                  width: 68,
                  sortKey: 'students_count',
                  cellBuilder: (s) => Text('${s['students_count_reported'] ?? s['students_count'] ?? 0}'),
                ),
                CommonGridColumn(
                  label: 'Owner Email',
                  width: 128,
                  sortKey: 'owner_email',
                  cellBuilder: (s) => Text('${s['owner_email'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                CommonGridColumn(
                  label: 'Actions',
                  width: 162,
                  cellBuilder: (s) {
                    final pAuth = ref.read(platformAuthProvider);
                    final canUpdateInst = pAuth.hasAnyPermission(const ['platform.institutes.update', 'platform.institutes.suspend']);
                    final canDeleteInst = pAuth.hasPermission('platform.institutes.delete');
                    final canDomain = pAuth.canReadModule('domains');
                    final canSupport = pAuth.canReadModule('support');
                    final isArchived = s['is_archived'] == true || '${s['status']}'.toLowerCase() == 'archived';
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Open Partner 360',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.visibility_outlined, size: 17),
                          onPressed: () => context.go('/platform/institutes/${s['id']}'),
                        ),
                        if (isArchived && (canDeleteInst || canUpdateInst))
                          IconButton(
                            tooltip: 'Restore Archived Partner',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            icon: const Icon(Icons.restore_from_trash_rounded, size: 18, color: Color(0xFF10B981)),
                            onPressed: () => _restorePartner(s),
                          )
                        else if (!isArchived) ...[
                          if (canUpdateInst) ...[
                            IconButton(
                              tooltip: 'Quick Edit Partner',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              onPressed: () => _quickEditPartner(s),
                            ),
                            IconButton(
                              tooltip: 'Change Status',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: const Icon(Icons.published_with_changes_rounded, size: 17, color: Color(0xFF3B82F6)),
                              onPressed: () => _changeStatusDialog(s),
                            ),
                          ],
                          if (canDeleteInst)
                            IconButton(
                              tooltip: 'Archive Partner',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: const Icon(Icons.archive_outlined, size: 17, color: Color(0xFFEF4444)),
                              onPressed: () => _deletePartner(s),
                            ),
                          if (canUpdateInst || canDomain || canSupport || canDeleteInst)
                            PopupMenuButton<String>(
                              tooltip: 'More Actions',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                              icon: const Icon(Icons.more_vert_rounded, size: 17),
                              onSelected: (choice) async {
                                if (choice == 'status') {
                                  await _changeStatusDialog(s);
                                } else if (choice == 'plan') {
                                  if (await showChangeSubscriptionPlanDialog(
                                    context,
                                    instituteId: '${s['id']}',
                                    currentPlanCode: '${s['plan_code'] ?? 'growth_partner'}',
                                    currentCycle: '${s['billing_cycle'] ?? 'monthly'}',
                                  )) {
                                    await _load();
                                  }
                                } else if (choice == 'domain') {
                                  if (mounted) context.go('/platform/domains?institute_id=${s['id']}');
                                } else if (choice == 'support') {
                                  if (mounted) context.go('/platform/support-sessions?institute_id=${s['id']}');
                                } else if (choice == 'archive') {
                                  await _deletePartner(s);
                                }
                              },
                              itemBuilder: (ctx) => [
                                if (canUpdateInst) ...[
                                  const PopupMenuItem(value: 'status', child: Row(children: [Icon(Icons.published_with_changes_rounded, size: 16, color: Color(0xFF3B82F6)), SizedBox(width: 8), Text('Change Status')])),
                                  PopupMenuItem(value: 'plan', child: Row(children: [Icon(Icons.workspace_premium_outlined, size: 16, color: Theme.of(ctx).colorScheme.primary), const SizedBox(width: 8), const Text('Change License')])),
                                ],
                                if (canDomain)
                                  const PopupMenuItem(value: 'domain', child: Row(children: [Icon(Icons.language_rounded, size: 16, color: Color(0xFF06B6D4)), SizedBox(width: 8), Text('Custom Domain Setup')])),
                                if (canSupport)
                                  const PopupMenuItem(value: 'support', child: Row(children: [Icon(Icons.admin_panel_settings_outlined, size: 16, color: Color(0xFFF59E0B)), SizedBox(width: 8), Text('Start Support Session')])),
                                if (canDeleteInst)
                                  const PopupMenuItem(value: 'archive', child: Row(children: [Icon(Icons.archive_outlined, size: 16, color: Color(0xFFEF4444)), SizedBox(width: 8), Text('Archive Partner', style: TextStyle(color: Color(0xFFEF4444)))])),
                              ],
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
            );

        final header = PlatformPageHeader(
          eyebrow: 'Partner Ecosystem',
          title: 'Partner Directory',
          subtitle:
              'Manage EduSHAMIIT B2B Partners, track owned Institutes per Partner, inspect Centralized Login tagged people, and restore archived records.',
          icon: Icons.apartment_rounded,
          isLoading: _loading,
          onRefresh: _load,
          actions: [
            if (ref.watch(platformAuthProvider).canReadModule('domains'))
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
            if (ref.watch(platformAuthProvider).hasPermission('platform.institutes.create'))
              PlatformPageHeader.primaryButton(
                onPressed: () => context.go('/platform/institutes/register'),
                icon: Icons.add_business_rounded,
                label: 'Onboard Partner',
              ),
          ],
        );

        final chipBar = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              buildViewChip(
                label: 'All Active ($activeTotal)',
                icon: Icons.apps_rounded,
                selected: _entityTypeFilter == 'all' &&
                    _statusFilter.toLowerCase() != 'archived' &&
                    _partnerOwnerFilter == 'All',
                onTap: () {
                  setState(() {
                    _entityTypeFilter = 'all';
                    _statusFilter = 'All';
                    _partnerOwnerFilter = 'All';
                    _includeArchived = false;
                    _page = 1;
                  });
                  _load();
                },
              ),
              const SizedBox(width: 8),
              buildViewChip(
                label: 'B2B Partners ($partnersCount)',
                icon: Icons.business_center_rounded,
                selected: _entityTypeFilter == 'partner' &&
                    _statusFilter.toLowerCase() != 'archived',
                onTap: () {
                  setState(() {
                    _entityTypeFilter = 'partner';
                    if (_statusFilter.toLowerCase() == 'archived') {
                      _statusFilter = 'All';
                    }
                    _partnerOwnerFilter = 'All';
                    _includeArchived = false;
                    _page = 1;
                  });
                  _load();
                },
              ),
              const SizedBox(width: 8),
              buildViewChip(
                label: 'Owned Institutes ($institutesCount)',
                icon: Icons.school_rounded,
                selected: _entityTypeFilter == 'institute' &&
                    _statusFilter.toLowerCase() != 'archived',
                onTap: () {
                  setState(() {
                    _entityTypeFilter = 'institute';
                    if (_statusFilter.toLowerCase() == 'archived') {
                      _statusFilter = 'All';
                    }
                    _includeArchived = false;
                    _page = 1;
                  });
                  _load();
                },
              ),
              const SizedBox(width: 8),
              buildViewChip(
                label: 'Archived ($archivedCount)',
                icon: Icons.inventory_2_outlined,
                selected: _statusFilter.toLowerCase() == 'archived',
                accent: const Color(0xFFD97706),
                onTap: () {
                  setState(() {
                    _entityTypeFilter = 'all';
                    _statusFilter = 'archived';
                    _includeArchived = false;
                    _page = 1;
                  });
                  _load();
                },
              ),
              if (totalTaggedPeople > 0) ...[
                const SizedBox(width: 8),
                buildViewChip(
                  label: '$totalTaggedPeople Central Login Users',
                  icon: Icons.fingerprint_rounded,
                  selected: false,
                  accent: const Color(0xFF7C3AED),
                  onTap: () => context.go('/platform/identity?tab=1'),
                ),
              ],
            ],
          ),
        );

        if (useOuterScroll) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                const SizedBox(height: 10),
                chipBar,
                const SizedBox(height: 10),
                gridWidget,
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 12),
              chipBar,
              const SizedBox(height: 12),
              Expanded(child: gridWidget),
            ],
          ),
        );
      },
    );
  }
}
