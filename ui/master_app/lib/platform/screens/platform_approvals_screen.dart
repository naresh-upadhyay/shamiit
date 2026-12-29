import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../platform_providers.dart';

/// Unified "My Approvals" Operational Inbox pooling pending decisions across
/// Support Sessions, Module Requests, DPDP Erasure Requests, HR Leave,
/// Finance Vouchers, HR Policies, Work Item Reviews, and Notices.
class PlatformApprovalsScreen extends ConsumerStatefulWidget {
  const PlatformApprovalsScreen({super.key});

  @override
  ConsumerState<PlatformApprovalsScreen> createState() =>
      _PlatformApprovalsScreenState();
}

class _PlatformApprovalsScreenState
    extends ConsumerState<PlatformApprovalsScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _selectedDomain = 'All';
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService().get(
        '/platform/approvals/pending',
        useCache: false,
      );
      if (!mounted) return;
      final d = res['data'];
      setState(() {
        _data = d is Map ? Map<String, dynamic>.from(d) : {};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _listFor(String key) {
    final raw = _data[key];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  List<Map<String, dynamic>> _allItems() {
    final explicitItems = _listFor('items');
    if (explicitItems.isNotEmpty) return explicitItems;
    final combined = <Map<String, dynamic>>[];
    void addAll(String key, String domain, String route) {
      for (final item in _listFor(key)) {
        combined.add({
          ...item,
          '_domain': item['domain'] ?? domain,
          '_route': item['action_url'] ?? route,
        });
      }
    }

    addAll('support_sessions', 'Support Sessions', '/platform/support-sessions');
    addAll('module_requests', 'Module Requests', '/platform/modules');
    addAll('deletion_requests', 'DPDP Deletions', '/platform/data-management/deletions');
    addAll('leave_applications', 'Leave Requests', '/platform/hr/attendance?tab=2');
    addAll('vouchers', 'Finance Vouchers', '/platform/finance');
    addAll('hr_policies', 'HR Policies', '/platform/hr/policies');
    addAll('work_items', 'Work Reviews', '/platform/work/board');
    addAll('notices', 'Notices', '/platform/announcements');
    return combined;
  }

  Future<String?> _promptRejectReason(String label) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reject $label'),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: ctrl,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Mandatory Rejection Reason *',
              hintText: 'Enter concise reason for audit trail & requester notification...',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () {
              if (ctrl.text.trim().isEmpty) {
                showPlatformToast(ctx, 'Rejection reason is mandatory.', isError: true);
                return;
              }
              Navigator.pop(ctx, ctrl.text.trim());
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
  }

  Future<void> _decideItem(Map<String, dynamic> item, bool approve) async {
    final domain = '${item['_domain'] ?? item['domain'] ?? ''}';
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;

    String? reason;
    if (!approve) {
      reason = await _promptRejectReason(domain);
      if (reason == null || reason.isEmpty) return;
    }

    setState(() => _busy = true);
    try {
      final api = ApiService();
      switch (domain) {
        case 'Support Sessions':
          await api.post('/platform/support-sessions/$id/decide', {
            'decision': approve ? 'approve' : 'reject',
            if (reason != null) 'note': reason,
          });
          break;
        case 'Module Requests':
          await api.put('/platform/modules/requests/$id', {
            'status': approve ? 'Approved' : 'Rejected',
            if (reason != null) 'rejection_reason': reason,
          });
          break;
        case 'DPDP Deletions':
          await api.post('/platform/data-storage/deletion-requests/$id/process', {
            'action': approve ? 'approve' : 'reject',
            'legal_hold': false,
            if (reason != null) 'legal_hold_reason': reason,
          });
          break;
        case 'Finance Vouchers':
          await api.post('/finance/vouchers/$id/decide', {
            'decision': approve ? 'approve' : 'reject',
            if (reason != null) 'reason': reason,
          });
          break;
        case 'HR Policies':
          await api.post(
            '/hr/policies/$id/${approve ? 'approve' : 'reject'}',
            approve
                ? {'comments': 'Approved via My Approvals inbox'}
                : {'rejection_reason': reason},
          );
          break;
        case 'Work Reviews':
          await api.patch('/work-management/items/$id', {
            'status': approve ? 'DONE' : 'IN_PROGRESS',
            if (reason != null) 'resolution_notes': reason,
          });
          break;
        case 'Notices':
          await api.post(
            '/notices/$id/${approve ? 'approve' : 'reject'}',
            approve ? {} : {'reason': reason},
          );
          break;
        default:
          final route = '${item['_route'] ?? '/platform/dashboard'}';
          if (mounted) context.go(route);
          return;
      }
      if (mounted) {
        showPlatformToast(
          context,
          approve ? '$domain item approved.' : '$domain item rejected.',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = _allItems();
    final counts = <String, int>{'All': items.length};
    for (final it in items) {
      final dom = '${it['_domain'] ?? it['domain'] ?? 'Other'}';
      counts[dom] = (counts[dom] ?? 0) + 1;
    }

    final filtered = items.where((it) {
      final dom = '${it['_domain'] ?? it['domain'] ?? ''}';
      if (_selectedDomain != 'All' && dom != _selectedDomain) return false;
      final q = _searchQuery.trim().toLowerCase();
      if (q.isEmpty) return true;
      final title = '${it['title'] ?? it['module_id'] ?? it['session_code'] ?? it['request_code'] ?? ''}'.toLowerCase();
      final sub = '${it['subtitle'] ?? it['reason'] ?? it['requester_email'] ?? it['institute_name'] ?? ''}'.toLowerCase();
      return title.contains(q) || sub.contains(q) || dom.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            PlatformPageHeader(
              eyebrow: 'GOVERNANCE & DECISIONS',
              title: 'My Pending Approvals',
              subtitle:
                  'Action every pending decision across Support Sessions, Modules, DPDP Erasure, Leave, Vouchers, Policies & Work Reviews.',
              icon: Icons.approval_rounded,
              isLoading: _loading,
              onRefresh: _load,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: counts.entries.map((entry) {
                final active = _selectedDomain == entry.key;
                return ChoiceChip(
                  selected: active,
                  label: Text('${entry.key} (${entry.value})'),
                  onSelected: (_) => setState(() => _selectedDomain = entry.key),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Filter by title, code, requester or partner...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                    ),
                  ),
                ),
                if (_searchQuery.isNotEmpty || _selectedDomain != 'All') ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _searchQuery = '';
                        _selectedDomain = 'All';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                    label: const Text('Reset Filters'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              PlatformSectionCard(
                title: 'Unable to load pending approvals',
                child: Text(_error!, style: const TextStyle(color: Color(0xFFEF4444))),
              )
            else if (filtered.isEmpty)
              PlatformSectionCard(
                title: 'All caught up',
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 40,
                          color: const Color(0xFF10B981).withValues(alpha: 0.8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Zero pending approvals in this queue.',
                          style: GoogleFonts.outfit(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              ...filtered.map((item) {
                final dom = '${item['_domain'] ?? item['domain'] ?? 'Approval'}';
                final title = '${item['title'] ?? item['module_name'] ?? item['session_code'] ?? item['request_code'] ?? item['id']}';
                final subtitle = '${item['subtitle'] ?? item['reason'] ?? item['requester_email'] ?? item['institute_name'] ?? ''}';
                final route = '${item['_route'] ?? '/platform/dashboard'}';
                final created = '${item['created_at'] ?? ''}'.split('T').first;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            dom,
                            style: const TextStyle(
                              color: Color(0xFF6366F1),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: GoogleFonts.outfit(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              if (subtitle.isNotEmpty || created.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    [
                                      if (subtitle.isNotEmpty) subtitle,
                                      if (created.isNotEmpty) 'Raised $created',
                                    ].join(' • '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () => context.go(route),
                              child: const Text('Inspect'),
                            ),
                            if (ref.watch(platformAuthProvider).canUpdateModule('approvals')) ...[
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFEF4444),
                                  side: const BorderSide(color: Color(0xFFEF4444)),
                                ),
                                onPressed: _busy ? null : () => _decideItem(item, false),
                                child: const Text('Reject'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                ),
                                onPressed: _busy ? null : () => _decideItem(item, true),
                                child: const Text('Approve'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
