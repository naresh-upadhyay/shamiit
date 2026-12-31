import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Portal tab for full Public Announcement Subscribers lifecycle management:
/// listing, filtering, adding, editing, toggling subscribe/unsubscribe, bulk
/// import, bulk actions, and instant CSV export.
class PublicSubscribersAdminTab extends StatefulWidget {
  final VoidCallback? onSubscribersChanged;
  const PublicSubscribersAdminTab({super.key, this.onSubscribersChanged});

  @override
  State<PublicSubscribersAdminTab> createState() =>
      _PublicSubscribersAdminTabState();
}

class _PublicSubscribersAdminTabState extends State<PublicSubscribersAdminTab> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _stats = {
    'total': 0,
    'subscribed': 0,
    'unsubscribed': 0,
    'bounced': 0,
    'emails_sent_total': 0,
  };
  int _total = 0;
  int _page = 1;
  int _pageSize = 20;
  String _statusFilter = 'all';
  String _scopeFilter = 'all';
  final Set<String> _selectedIds = {};

  List<String> _statusOptions = [
    'subscribed',
    'pending_verification',
    'unsubscribed',
    'bounced'
  ];
  List<String> _scopeOptions = ['announcements', 'all', 'newsletter'];

  @override
  void initState() {
    super.initState();
    _loadLookups();
    _loadSubscribers();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLookups() async {
    try {
      final st = await ApiService().get(
        '/platform/compat/lookups/code/SUBSCRIBER_STATUS',
        useCache: true,
      );
      final sc = await ApiService().get(
        '/platform/compat/lookups/code/SUBSCRIBER_SCOPE',
        useCache: true,
      );
      if (!mounted) return;
      final stVals = (st['data'] as List? ?? [])
          .map((e) => (e['value_code'] ?? e['value_name'] ?? '')
              .toString()
              .trim()
              .toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();
      final scVals = (sc['data'] as List? ?? [])
          .map((e) => (e['value_code'] ?? e['value_name'] ?? '')
              .toString()
              .trim()
              .toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();
      setState(() {
        if (stVals.isNotEmpty) _statusOptions = stVals;
        if (scVals.isNotEmpty) _scopeOptions = scVals;
      });
    } catch (_) {}
  }

  Future<void> _loadSubscribers() async {
    setState(() => _loading = true);
    try {
      final q = <String, String>{
        'page': '$_page',
        'page_size': '$_pageSize',
      };
      if (_searchCtrl.text.trim().isNotEmpty) {
        q['search'] = _searchCtrl.text.trim();
      }
      if (_statusFilter != 'all') q['status'] = _statusFilter;
      if (_scopeFilter != 'all') q['scope'] = _scopeFilter;
      final uri =
          Uri(path: '/admin/announcements/subscribers', queryParameters: q);
      final res = await ApiService().get(uri.toString(), useCache: false);
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _items = (data['items'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _total = (data['total'] as num?)?.toInt() ?? _items.length;
        if (data['stats'] is Map) {
          _stats = Map<String, dynamic>.from(data['stats'] as Map);
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack('Failed to load subscribers: $e', isError: true);
    }
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFEF4444) : const Color(0xFF10B981),
      ),
    );
  }

  Future<void> _openUpsertDialog([Map<String, dynamic>? existing]) async {
    final emailCtrl =
        TextEditingController(text: '${existing?['email'] ?? ''}');
    final nameCtrl =
        TextEditingController(text: '${existing?['full_name'] ?? ''}');
    String status =
        '${existing?['status'] ?? 'subscribed'}'.trim().toLowerCase();
    if (!_statusOptions.contains(status)) {
      status = _statusOptions.first;
    }
    String scope =
        '${existing?['subscription_scope'] ?? 'announcements'}'.trim().toLowerCase();
    if (!_scopeOptions.contains(scope)) {
      scope = _scopeOptions.first;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Text(
            existing == null ? 'Add Public Subscriber' : 'Edit Subscriber',
            style: const TextStyle(
                fontFamily: 'Outfit', fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address *',
                      hintText: 'subscriber@example.com',
                      prefixIcon: Icon(Icons.email_outlined, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Full Name (optional)',
                      hintText: 'Organization / Recipient Name',
                      prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppSearchableDropdown<String>.fromMenuItems(
                    value: status,
                    isExpanded: true,
                    hint: 'Subscription Status',
                    items: _statusOptions
                        .map((s) => DropdownMenuItem(
                              value: s,
                              child: Text(s.toUpperCase(),
                                  style: const TextStyle(fontSize: 12)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => status = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  AppSearchableDropdown<String>.fromMenuItems(
                    value: scope,
                    isExpanded: true,
                    hint: 'Alert Scope',
                    items: _scopeOptions
                        .map((s) => DropdownMenuItem(
                              value: s,
                              child: Text(s.toUpperCase(),
                                  style: const TextStyle(fontSize: 12)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => scope = v);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(existing == null ? 'Add Subscriber' : 'Save Changes'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final em = emailCtrl.text.trim();
    if (!em.contains('@') || !em.split('@').last.contains('.')) {
      _snack('Please enter a valid email address', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final body = {
        'email': em,
        if (nameCtrl.text.trim().isNotEmpty) 'full_name': nameCtrl.text.trim(),
        'status': status,
        'subscription_scope': scope,
        'preferred_categories': ['all'],
      };
      if (existing == null) {
        await ApiService().post('/admin/announcements/subscribers', body);
      } else {
        await ApiService()
            .put('/admin/announcements/subscribers/${existing['id']}', body);
      }
      _snack(existing == null
          ? 'Subscriber added successfully'
          : 'Subscriber updated');
      widget.onSubscribersChanged?.call();
      await _loadSubscribers();
    } catch (e) {
      _snack('Failed to save subscriber: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBulkImportDialog() async {
    final emailsCtrl = TextEditingController();
    String scope = 'announcements';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: const Text(
            'Bulk Import Subscribers',
            style: TextStyle(
                fontFamily: 'Outfit', fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Paste comma, semicolon, or newline separated email addresses. Existing addresses will be updated to Subscribed.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: emailsCtrl,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText: 'Email Addresses *',
                      hintText:
                          'principal@school.org\nadmissions@college.edu, ops@partner.in',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppSearchableDropdown<String>.fromMenuItems(
                    value: _scopeOptions.contains(scope)
                        ? scope
                        : _scopeOptions.first,
                    isExpanded: true,
                    hint: 'Subscription Scope',
                    items: _scopeOptions
                        .map((s) => DropdownMenuItem(
                              value: s,
                              child: Text(s.toUpperCase(),
                                  style: const TextStyle(fontSize: 12)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => scope = v);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.upload_rounded, size: 16),
              label: const Text('Import Subscribers'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final parsed = emailsCtrl.text
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.contains('@') && e.split('@').last.contains('.'))
        .toSet()
        .toList();
    if (parsed.isEmpty) {
      _snack('No valid email addresses found to import', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final res =
          await ApiService().post('/admin/announcements/subscribers/bulk-import', {
        'emails': parsed,
        'subscription_scope': scope,
        'preferred_categories': ['all'],
      });
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      _snack(
          'Imported ${d['imported'] ?? parsed.length} subscriber(s)${(d['skipped'] ?? 0) > 0 ? ' (${d['skipped']} skipped)' : ''}');
      widget.onSubscribersChanged?.call();
      await _loadSubscribers();
    } catch (e) {
      _snack('Bulk import failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    try {
      final q = <String, String>{'page': '1', 'page_size': '5000'};
      if (_statusFilter != 'all') q['status'] = _statusFilter;
      if (_scopeFilter != 'all') q['scope'] = _scopeFilter;
      final uri =
          Uri(path: '/admin/announcements/subscribers', queryParameters: q);
      final res = await ApiService().get(uri.toString(), useCache: false);
      final rows = ((res['data'] as Map?)?['items'] as List? ?? [])
          .whereType<Map>()
          .toList();
      String esc(dynamic v) {
        var s = '${v ?? ''}';
        if (s.startsWith('=') ||
            s.startsWith('+') ||
            s.startsWith('-') ||
            s.startsWith('@')) {
          s = "'$s";
        }
        return '"${s.replaceAll('"', '""')}"';
      }

      final buf = StringBuffer();
      buf.writeln(
          'Email,Full Name,Status,Scope,Source Page,Emails Sent,Last Notified At,Subscribed At');
      for (final r in rows) {
        buf.writeln([
          esc(r['email']),
          esc(r['full_name']),
          esc(r['status']),
          esc(r['subscription_scope']),
          esc(r['source_page']),
          esc(r['emails_sent_count'] ?? 0),
          esc(r['last_notified_at']),
          esc(r['created_at']),
        ].join(','));
      }
      await getDownloadHelper().downloadBytes(
        utf8.encode(buf.toString()),
        'shamiit_announcement_subscribers.csv',
      );
      _snack('Exported ${rows.length} subscriber(s) to CSV');
    } catch (e) {
      _snack('CSV export failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleStatus(Map<String, dynamic> sub) async {
    final cur = '${sub['status'] ?? 'subscribed'}'.toLowerCase();
    final next = cur == 'subscribed' ? 'unsubscribed' : 'subscribed';
    setState(() => _busy = true);
    try {
      await ApiService().put('/admin/announcements/subscribers/${sub['id']}', {
        'email': sub['email'],
        'full_name': sub['full_name'],
        'status': next,
        'subscription_scope': sub['subscription_scope'] ?? 'announcements',
        'preferred_categories': sub['preferred_categories'] ?? ['all'],
      });
      _snack('Updated ${sub['email']} to ${next.toUpperCase()}');
      widget.onSubscribersChanged?.call();
      await _loadSubscribers();
    } catch (e) {
      _snack('Failed to update subscriber: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSubscriber(Map<String, dynamic> sub) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Subscriber'),
        content: Text('Delete subscriber ${sub['email']} permanently?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ApiService().delete('/admin/announcements/subscribers/${sub['id']}');
      _snack('Removed ${sub['email']}');
      widget.onSubscribersChanged?.call();
      await _loadSubscribers();
    } catch (e) {
      _snack('Delete failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _bulkAction(String action) async {
    if (_selectedIds.isEmpty) return;
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete Selected Subscribers'),
          content: Text(
              'Permanently delete ${_selectedIds.length} selected subscriber(s)?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child:
                  const Text('Delete', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      await ApiService().post('/admin/announcements/subscribers/bulk-action', {
        'subscriber_ids': _selectedIds.toList(),
        'action': action,
      });
      _selectedIds.clear();
      _snack('Bulk subscriber "$action" completed');
      widget.onSubscribersChanged?.call();
      await _loadSubscribers();
    } catch (e) {
      _snack('Bulk action failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final pageIds = _items
        .map((e) => '${e['id'] ?? ''}')
        .where((id) => id.isNotEmpty)
        .toList();
    final allSelected =
        pageIds.isNotEmpty && pageIds.every((id) => _selectedIds.contains(id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Stats Strip
        LayoutBuilder(
          builder: (_, c) {
            final cols = c.maxWidth >= 720
                ? 4
                : (c.maxWidth >= 420 ? 2 : 1);
            const spacing = 10.0;
            final cardW = ((c.maxWidth - (cols - 1) * spacing) / cols)
                .floorToDouble();
            final cards = [
              _statCard(
                  'Total Subscribers',
                  '${_stats['total'] ?? _total}',
                  Icons.people_alt_outlined,
                  primary,
                  isDark),
              _statCard(
                  'Active Subscribed',
                  '${_stats['subscribed'] ?? 0}',
                  Icons.mark_email_read_outlined,
                  const Color(0xFF10B981),
                  isDark),
              _statCard(
                  'Pending Verify',
                  '${_stats['pending_verification'] ?? 0}',
                  Icons.hourglass_top_rounded,
                  const Color(0xFF0EA5E9),
                  isDark),
              _statCard(
                  'Unsubscribed',
                  '${_stats['unsubscribed'] ?? 0}',
                  Icons.unsubscribe_outlined,
                  const Color(0xFFF59E0B),
                  isDark),
              _statCard(
                  'Emails Delivered',
                  '${_stats['emails_sent_total'] ?? 0}',
                  Icons.forward_to_inbox_rounded,
                  const Color(0xFF6366F1),
                  isDark),
            ];
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children:
                  cards.map((w) => SizedBox(width: cardW, child: w)).toList(),
            );
          },
        ),
        const SizedBox(height: 16),

        // Main Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                        width: 220,
                        height: 38,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) {
                            _page = 1;
                            _loadSubscribers();
                          },
                          style: const TextStyle(fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'Search email or name...',
                            hintStyle: const TextStyle(fontSize: 11),
                            prefixIcon:
                                const Icon(Icons.search_rounded, size: 15),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        height: 38,
                        child: AppSearchableDropdown<String>.fromMenuItems(
                          value: _statusFilter,
                          compact: true,
                          items: ['all', ..._statusOptions]
                              .toSet()
                              .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(
                                        s == 'all'
                                            ? 'All Statuses'
                                            : s.toUpperCase(),
                                        style: const TextStyle(fontSize: 11)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _statusFilter = v;
                              _page = 1;
                            });
                            _loadSubscribers();
                          },
                        ),
                      ),
                      SizedBox(
                        width: 165,
                        height: 38,
                        child: AppSearchableDropdown<String>.fromMenuItems(
                          value: _scopeFilter,
                          compact: true,
                          items: ['all', ..._scopeOptions]
                              .toSet()
                              .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(
                                        s == 'all'
                                            ? 'All Scopes'
                                            : s.toUpperCase(),
                                        style: const TextStyle(fontSize: 11)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _scopeFilter = v;
                              _page = 1;
                            });
                            _loadSubscribers();
                          },
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _exportCsv,
                        icon: const Icon(Icons.download_rounded, size: 15),
                        label: const Text('Export CSV',
                            style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _openBulkImportDialog,
                        icon: const Icon(Icons.playlist_add_rounded, size: 15),
                        label: const Text('Bulk Import',
                            style: TextStyle(fontSize: 12)),
                      ),
                      ElevatedButton.icon(
                        onPressed: _busy ? null : () => _openUpsertDialog(),
                        icon: const Icon(Icons.person_add_alt_1_rounded,
                            size: 15, color: Colors.white),
                        label: const Text('Add Subscriber',
                            style:
                                TextStyle(fontSize: 12, color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: primary),
                      ),
                    ],
                  ),
                ],
              ),
              if (_selectedIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${_selectedIds.length} selected',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: primary)),
                      TextButton.icon(
                        onPressed:
                            _busy ? null : () => _bulkAction('subscribe'),
                        icon: const Icon(Icons.check_circle_outline, size: 14),
                        label: const Text('Resubscribe',
                            style: TextStyle(fontSize: 11)),
                      ),
                      TextButton.icon(
                        onPressed:
                            _busy ? null : () => _bulkAction('unsubscribe'),
                        icon: const Icon(Icons.unsubscribe_outlined, size: 14),
                        label: const Text('Unsubscribe',
                            style: TextStyle(fontSize: 11)),
                      ),
                      TextButton.icon(
                        onPressed: _busy ? null : () => _bulkAction('delete'),
                        icon: const Icon(Icons.delete_outline,
                            size: 14, color: Colors.redAccent),
                        label: const Text('Delete',
                            style: TextStyle(
                                fontSize: 11, color: Colors.redAccent)),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _selectedIds.clear()),
                        child:
                            const Text('Clear', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_items.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(32),
                  alignment: Alignment.center,
                  child: const Text(
                    'No subscribers match the current filter. Visitors subscribing on /announcements appear here automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  ),
                )
              else
                LayoutBuilder(
                  builder: (_, cons) {
                    final tblW =
                        cons.maxWidth < 860 ? 860.0 : cons.maxWidth;
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tblW,
                        child: ResizableTable(
                          columnWidths: const {
                            0: FixedColumnWidth(40),
                            1: FlexColumnWidth(2.4),
                            2: FlexColumnWidth(1.1),
                            3: FlexColumnWidth(1.1),
                            4: FlexColumnWidth(1.1),
                            5: FlexColumnWidth(0.9),
                            6: FlexColumnWidth(1.4),
                            7: FlexColumnWidth(1.2),
                          },
                          children: [
                            TableRow(
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                      color: isDark
                                          ? Colors.white10
                                          : const Color(0xFFE2E8F0)),
                                ),
                              ),
                              children: [
                                Checkbox(
                                  value: allSelected,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _selectedIds.addAll(pageIds);
                                      } else {
                                        _selectedIds.removeAll(pageIds);
                                      }
                                    });
                                  },
                                ),
                                _th('Subscriber'),
                                _th('Status'),
                                _th('Scope'),
                                _th('Source'),
                                _th('Emails'),
                                _th('Subscribed'),
                                _th('Actions'),
                              ],
                            ),
                            ..._items.map((sub) {
                              final sid = '${sub['id'] ?? ''}';
                              final st =
                                  '${sub['status'] ?? 'subscribed'}'.toLowerCase();
                              final isVerified = sub['is_verified'] == true;
                              final consentGiven = sub['consent_given'] != false;
                              final stColor = st == 'subscribed'
                                  ? const Color(0xFF10B981)
                                  : (st == 'bounced'
                                      ? const Color(0xFFEF4444)
                                      : (st == 'pending_verification'
                                          ? const Color(0xFF0EA5E9)
                                          : const Color(0xFFF59E0B)));
                              return TableRow(
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                        color: isDark
                                            ? Colors.white10
                                            : const Color(0xFFF1F5F9)),
                                  ),
                                ),
                                children: [
                                  Checkbox(
                                    value: _selectedIds.contains(sid),
                                    onChanged: (v) {
                                      setState(() {
                                        if (v == true) {
                                          _selectedIds.add(sid);
                                        } else {
                                          _selectedIds.remove(sid);
                                        }
                                      });
                                    },
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${sub['email'] ?? ''}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12),
                                        ),
                                        if ('${sub['full_name'] ?? ''}'
                                            .trim()
                                            .isNotEmpty)
                                          Text(
                                            '${sub['full_name']}',
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF64748B)),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color:
                                                stColor.withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            st
                                                .replaceAll('_', ' ')
                                                .toUpperCase(),
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: stColor),
                                          ),
                                        ),
                                        if (isVerified)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF10B981)
                                                  .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: const Text(
                                              'VERIFIED',
                                              style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF059669)),
                                            ),
                                          ),
                                        if (consentGiven)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF6366F1)
                                                  .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: const Text(
                                              'CONSENT',
                                              style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF4F46E5)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Text(
                                      '${sub['subscription_scope'] ?? 'announcements'}'
                                          .toUpperCase(),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Text(
                                      '${sub['source_page'] ?? 'website'}',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B)),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Text(
                                      '${sub['emails_sent_count'] ?? 0}',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Text(
                                      DateFormatter.formatDate(
                                          sub['created_at'],
                                          fallback: '--'),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        if (!isVerified ||
                                            st == 'pending_verification')
                                          IconButton(
                                            icon: const Icon(
                                              Icons.verified_user_outlined,
                                              size: 16,
                                              color: Color(0xFF0EA5E9),
                                            ),
                                            tooltip: 'Verify Subscriber Email',
                                            onPressed: _busy
                                                ? null
                                                : () async {
                                                    setState(() => _busy = true);
                                                    try {
                                                      await ApiService().post(
                                                        '/admin/announcements/subscribers/$sid/verify',
                                                        {},
                                                      );
                                                      _snack(
                                                          'Subscriber verified & activated');
                                                      widget.onSubscribersChanged
                                                          ?.call();
                                                      await _loadSubscribers();
                                                    } catch (e) {
                                                      _snack(
                                                          'Verify failed: $e',
                                                          isError: true);
                                                    } finally {
                                                      if (mounted) {
                                                        setState(
                                                            () => _busy = false);
                                                      }
                                                    }
                                                  },
                                          ),
                                        IconButton(
                                          icon: Icon(
                                            st == 'subscribed'
                                                ? Icons.pause_circle_outline
                                                : Icons.play_circle_outline,
                                            size: 16,
                                            color: st == 'subscribed'
                                                ? Colors.amber
                                                : const Color(0xFF10B981),
                                          ),
                                          tooltip: st == 'subscribed'
                                              ? 'Unsubscribe'
                                              : 'Resubscribe',
                                          onPressed: _busy
                                              ? null
                                              : () => _toggleStatus(sub),
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.edit_rounded,
                                              size: 15, color: primary),
                                          tooltip: 'Edit',
                                          onPressed: _busy
                                              ? null
                                              : () => _openUpsertDialog(sub),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 15,
                                              color: Color(0xFFEF4444)),
                                          tooltip: 'Delete',
                                          onPressed: _busy
                                              ? null
                                              : () => _deleteSubscriber(sub),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 16),
              AppPaginationBar(
                currentPage: _page,
                totalItems: _total,
                pageSize: _pageSize,
                currentItemCount: _items.length,
                pageSizes: const [10, 20, 50, 100],
                itemLabel: 'subscribers',
                showContainer: false,
                onPageChanged: (p) {
                  setState(() => _page = p);
                  _loadSubscribers();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _pageSize = ps;
                    _page = 1;
                  });
                  _loadSubscribers();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _th(String title) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          title,
          style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 11,
              color: Color(0xFF64748B)),
        ),
      );

  Widget _statCard(String title, String val, IconData icon, Color c, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: c, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(val,
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'Outfit')),
                Text(title,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Visual CMS editor for every field, section toggle, category pill,
/// highlights list, subscribe card, archives card, and CTA banner on the
/// live `/announcements` public page.
class PublicAnnouncementsCmsTab extends StatefulWidget {
  const PublicAnnouncementsCmsTab({super.key});

  @override
  State<PublicAnnouncementsCmsTab> createState() =>
      _PublicAnnouncementsCmsTabState();
}

class _PublicAnnouncementsCmsTabState extends State<PublicAnnouncementsCmsTab> {
  bool _loading = true;
  bool _saving = false;
  bool _purgingCache = false;
  bool _isPublished = true;

  final _eyebrowCtrl = TextEditingController();
  final _heroTitleCtrl = TextEditingController();
  final _heroHlCtrl = TextEditingController();
  final _heroSubCtrl = TextEditingController();
  final _heroImgCtrl = TextEditingController();
  final _seoTitleCtrl = TextEditingController();
  final _seoDescCtrl = TextEditingController();

  final _latestTitleCtrl = TextEditingController();
  final _readMoreCtrl = TextEditingController();
  final _emptyTitleCtrl = TextEditingController();
  final _emptySubCtrl = TextEditingController();

  bool _showSearch = true;
  bool _showCatFilters = true;
  bool _showFeaturedSection = true;
  bool _showDivisionFilter = true;
  bool _showHighlights = true;
  bool _showSubscribe = true;
  bool _showArchives = true;
  bool _showBanner = true;
  bool _requireConsent = true;
  bool _requireDoubleOptIn = true;

  final _featuredTitleCtrl = TextEditingController();
  final _consentLabelCtrl = TextEditingController();
  final _hlTitleCtrl = TextEditingController();
  final _subTitleCtrl = TextEditingController();
  final _subSubCtrl = TextEditingController();
  final _subPlaceholderCtrl = TextEditingController();
  final _subBtnCtrl = TextEditingController();

  final _archTitleCtrl = TextEditingController();
  final _archSubCtrl = TextEditingController();
  final _archCtaCtrl = TextEditingController();

  final _banTitleCtrl = TextEditingController();
  final _banHlCtrl = TextEditingController();
  final _banSubCtrl = TextEditingController();
  final _banBtnCtrl = TextEditingController();
  final _banRouteCtrl = TextEditingController();

  List<Map<String, dynamic>> _categoryTabs = [];
  List<Map<String, dynamic>> _highlights = [];
  Map<String, dynamic> _rawSections = {};

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _eyebrowCtrl.dispose();
    _heroTitleCtrl.dispose();
    _heroHlCtrl.dispose();
    _heroSubCtrl.dispose();
    _heroImgCtrl.dispose();
    _seoTitleCtrl.dispose();
    _seoDescCtrl.dispose();
    _latestTitleCtrl.dispose();
    _readMoreCtrl.dispose();
    _emptyTitleCtrl.dispose();
    _emptySubCtrl.dispose();
    _featuredTitleCtrl.dispose();
    _consentLabelCtrl.dispose();
    _hlTitleCtrl.dispose();
    _subTitleCtrl.dispose();
    _subSubCtrl.dispose();
    _subPlaceholderCtrl.dispose();
    _subBtnCtrl.dispose();
    _archTitleCtrl.dispose();
    _archSubCtrl.dispose();
    _archCtaCtrl.dispose();
    _banTitleCtrl.dispose();
    _banHlCtrl.dispose();
    _banSubCtrl.dispose();
    _banBtnCtrl.dispose();
    _banRouteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    setState(() => _loading = true);
    try {
      final res = await ApiService()
          .get('/admin/announcements/page-config', useCache: false);
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      final sec = data['sections_json'] is Map
          ? Map<String, dynamic>.from(data['sections_json'] as Map)
          : <String, dynamic>{};
      final ban = sec['cta_banner'] is Map
          ? Map<String, dynamic>.from(sec['cta_banner'] as Map)
          : <String, dynamic>{};

      if (!mounted) return;
      setState(() {
        _isPublished = data['is_published'] != false;
        _eyebrowCtrl.text = '${data['eyebrow'] ?? 'Public Announcements'}';
        _heroTitleCtrl.text = '${data['hero_title'] ?? 'Public'}';
        _heroHlCtrl.text = '${data['hero_highlight'] ?? 'Announcements'}';
        _heroSubCtrl.text =
            '${data['hero_subtitle'] ?? 'Stay updated with the latest news, product launches, company updates, partnerships, events and important information from SHAMIIT.'}';
        _heroImgCtrl.text =
            '${data['hero_image_url'] ?? 'assets/images/announcements_hero_3d.jpg'}';
        _seoTitleCtrl.text = '${data['seo_title'] ?? ''}';
        _seoDescCtrl.text = '${data['seo_description'] ?? ''}';

        _latestTitleCtrl.text =
            '${sec['latest_section_title'] ?? 'Latest Announcements'}';
        _readMoreCtrl.text = '${sec['read_more_label'] ?? 'Read More'}';
        _emptyTitleCtrl.text =
            '${sec['empty_state_title'] ?? 'No Public Announcements Published Yet'}';
        _emptySubCtrl.text =
            '${sec['empty_state_subtitle'] ?? 'Subscribe below to receive instant email alerts as soon as new official SHAMIIT announcements are published.'}';

        _showSearch = sec['show_search'] != false;
        _showCatFilters = sec['show_category_filters'] != false;
        _showFeaturedSection = sec['show_featured_section'] != false;
        _showDivisionFilter = sec['show_division_filter'] != false;
        _showHighlights = sec['show_highlights_card'] != false;
        _showSubscribe = sec['show_subscribe_card'] != false;
        _showArchives = sec['show_archives_card'] != false;
        _showBanner = ban['show'] != false;
        _requireConsent = sec['require_subscription_consent'] != false;
        _requireDoubleOptIn = sec['require_double_opt_in'] != false;

        _featuredTitleCtrl.text =
            '${sec['featured_section_title'] ?? 'Featured Announcements'}';
        _consentLabelCtrl.text =
            '${sec['consent_label'] ?? 'I agree to receive official SHAMIIT announcement emails and accept the Privacy Policy.'}';
        _hlTitleCtrl.text =
            '${sec['highlights_title'] ?? 'Announcement Highlights'}';
        _subTitleCtrl.text =
            '${sec['subscribe_title'] ?? 'Get Announcement Updates'}';
        _subSubCtrl.text =
            '${sec['subscribe_subtitle'] ?? 'Subscribe to receive important news, product releases and event updates from SHAMIIT.'}';
        _subPlaceholderCtrl.text =
            '${sec['subscribe_placeholder'] ?? 'Enter your email address'}';
        _subBtnCtrl.text = '${sec['subscribe_button_label'] ?? 'Subscribe'}';

        _archTitleCtrl.text =
            '${sec['archives_title'] ?? 'Announcement Archives'}';
        _archSubCtrl.text =
            '${sec['archives_subtitle'] ?? 'Browse older announcements by month and year.'}';
        _archCtaCtrl.text = '${sec['archives_cta_label'] ?? 'View Archives'}';

        _banTitleCtrl.text = '${ban['title'] ?? 'Partner With '}';
        _banHlCtrl.text = '${ban['highlight'] ?? 'SHAMIIT'}';
        _banSubCtrl.text =
            '${ban['subtitle'] ?? 'Want official press kits, partner updates or institution onboarding? Connect with our team.'}';
        _banBtnCtrl.text = '${ban['button_label'] ?? 'Start a Project'}';
        _banRouteCtrl.text = '${ban['button_route'] ?? '/start-a-project'}';

        _categoryTabs = (sec['category_tabs'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (_categoryTabs.isEmpty) {
          _categoryTabs = [
            {'code': 'all', 'label': 'All Announcements', 'icon': 'apps'},
            {
              'code': 'product_launch',
              'label': 'Product & Launches',
              'icon': 'rocket_launch'
            },
            {
              'code': 'company_update',
              'label': 'Company Updates',
              'icon': 'campaign'
            },
            {
              'code': 'partnership',
              'label': 'Partnerships',
              'icon': 'handshake'
            },
            {'code': 'event', 'label': 'Events', 'icon': 'event'},
            {
              'code': 'important_notice',
              'label': 'Important Notices',
              'icon': 'info'
            },
          ];
        }
        _highlights = (sec['highlights'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _rawSections = sec;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Failed to load CMS config: $e'),
            backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _saveConfig() async {
    setState(() => _saving = true);
    try {
      final mergedSections = Map<String, dynamic>.from(_rawSections)
        ..addAll({
          'latest_section_title': _latestTitleCtrl.text.trim(),
          'read_more_label': _readMoreCtrl.text.trim(),
          'empty_state_title': _emptyTitleCtrl.text.trim(),
          'empty_state_subtitle': _emptySubCtrl.text.trim(),
          'show_search': _showSearch,
          'show_category_filters': _showCatFilters,
          'show_featured_section': _showFeaturedSection,
          'featured_section_title': _featuredTitleCtrl.text.trim(),
          'show_division_filter': _showDivisionFilter,
          'show_highlights_card': _showHighlights,
          'show_subscribe_card': _showSubscribe,
          'show_archives_card': _showArchives,
          'require_subscription_consent': _requireConsent,
          'require_double_opt_in': _requireDoubleOptIn,
          'consent_label': _consentLabelCtrl.text.trim(),
          'highlights_title': _hlTitleCtrl.text.trim(),
          'highlights': _highlights,
          'subscribe_title': _subTitleCtrl.text.trim(),
          'subscribe_subtitle': _subSubCtrl.text.trim(),
          'subscribe_placeholder': _subPlaceholderCtrl.text.trim(),
          'subscribe_button_label': _subBtnCtrl.text.trim(),
          'archives_title': _archTitleCtrl.text.trim(),
          'archives_subtitle': _archSubCtrl.text.trim(),
          'archives_cta_label': _archCtaCtrl.text.trim(),
          'category_tabs': _categoryTabs,
          'cta_banner': {
            'show': _showBanner,
            'title': _banTitleCtrl.text,
            'highlight': _banHlCtrl.text.trim(),
            'subtitle': _banSubCtrl.text.trim(),
            'button_label': _banBtnCtrl.text.trim(),
            'button_route': _banRouteCtrl.text.trim(),
          },
        });

      await ApiService().put('/admin/announcements/page-config', {
        'is_published': _isPublished,
        'eyebrow': _eyebrowCtrl.text.trim(),
        'hero_title': _heroTitleCtrl.text.trim(),
        'hero_highlight': _heroHlCtrl.text.trim(),
        'hero_subtitle': _heroSubCtrl.text.trim(),
        'hero_image_url': _heroImgCtrl.text.trim(),
        'seo_title': _seoTitleCtrl.text.trim(),
        'seo_description': _seoDescCtrl.text.trim(),
        'sections_json': mergedSections,
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Public Announcements page customization saved and published!'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Failed to save page config: $e'),
            backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editHighlightDialog([int? index]) async {
    final existing = index != null ? _highlights[index] : null;
    final titleCtrl =
        TextEditingController(text: '${existing?['title'] ?? ''}');
    final subCtrl =
        TextEditingController(text: '${existing?['subtitle'] ?? ''}');
    final catCtrl =
        TextEditingController(text: '${existing?['category'] ?? ''}');
    String icon = '${existing?['icon'] ?? 'rocket_launch'}';
    const iconOpts = [
      'rocket_launch',
      'handshake',
      'groups',
      'campaign',
      'event',
      'info'
    ];
    if (!iconOpts.contains(icon)) icon = 'rocket_launch';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Highlight' : 'Edit Highlight'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title *')),
                const SizedBox(height: 10),
                TextField(
                    controller: subCtrl,
                    decoration: const InputDecoration(labelText: 'Subtitle')),
                const SizedBox(height: 10),
                TextField(
                    controller: catCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Filter Category Code (e.g. product_launch)')),
                const SizedBox(height: 12),
                AppSearchableDropdown<String>.fromMenuItems(
                  value: icon,
                  isExpanded: true,
                  hint: 'Icon',
                  items: iconOpts
                      .map((i) => DropdownMenuItem(value: i, child: Text(i)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => icon = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || titleCtrl.text.trim().isEmpty) return;
    final entry = {
      'icon': icon,
      'title': titleCtrl.text.trim(),
      'subtitle': subCtrl.text.trim(),
      'category': catCtrl.text.trim(),
    };
    setState(() {
      if (index != null) {
        _highlights[index] = entry;
      } else {
        _highlights.add(entry);
      }
    });
  }

  Future<void> _editCategoryTabDialog([int? index]) async {
    final existing = index != null ? _categoryTabs[index] : null;
    final codeCtrl =
        TextEditingController(text: '${existing?['code'] ?? ''}');
    final labelCtrl =
        TextEditingController(text: '${existing?['label'] ?? ''}');
    final iconCtrl =
        TextEditingController(text: '${existing?['icon'] ?? 'campaign'}');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Filter Tab' : 'Edit Filter Tab'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Category Code (e.g. product_launch) *')),
              const SizedBox(height: 10),
              TextField(
                  controller: labelCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Display Label *')),
              const SizedBox(height: 10),
              TextField(
                  controller: iconCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Icon Key (apps, rocket_launch, campaign, handshake, event, info)')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true ||
        codeCtrl.text.trim().isEmpty ||
        labelCtrl.text.trim().isEmpty) {
      return;
    }
    final entry = {
      'code': codeCtrl.text.trim().toLowerCase(),
      'label': labelCtrl.text.trim(),
      'icon': iconCtrl.text.trim().isEmpty ? 'campaign' : iconCtrl.text.trim(),
    };
    setState(() {
      if (index != null) {
        _categoryTabs[index] = entry;
      } else {
        _categoryTabs.add(entry);
      }
    });
  }

  void _openLivePage() {
    final target = Uri.base.scheme.startsWith('http')
        ? Uri.base.resolve('/announcements')
        : Uri.parse('https://shamiit.com/announcements');
    launchUrl(target, mode: LaunchMode.externalApplication);
  }

  Future<void> _purgePublicCache() async {
    if (_purgingCache) return;
    setState(() => _purgingCache = true);
    try {
      final res = await ApiService().post('/platform/website/cache/purge', {
        'purge_cloudflare': true,
        'warm_cache': true,
      });
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Public announcements & website cache cleared (${d['disk_snapshots_cleared'] ?? 0} snapshots, ${d['redis_keys_cleared'] ?? 0} Redis keys).',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to clear cache: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _purgingCache = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    Widget sectionCard(String title, String subtitle, List<Widget> children) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(subtitle,
                  style:
                      const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Action Header
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Public Announcements Page CMS (/announcements)',
                    style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 15,
                        fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Customize hero visuals, category tabs, sidebar highlights, subscriber widget, archives, and SEO metadata live from database.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openLivePage,
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('Preview Live Page',
                        style: TextStyle(fontSize: 12)),
                  ),
                  OutlinedButton.icon(
                    onPressed: (_saving || _purgingCache) ? null : _purgePublicCache,
                    icon: _purgingCache
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cleaning_services_rounded, size: 15),
                    label: Text(
                      _purgingCache ? 'Clearing...' : 'Clear Cache',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _loadConfig,
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text('Reload', style: TextStyle(fontSize: 12)),
                  ),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _saveConfig,
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save_rounded,
                            size: 16, color: Colors.white),
                    label: Text(
                      _saving ? 'Saving...' : 'Save & Publish',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(backgroundColor: primary),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 1. Hero & SEO
        sectionCard(
          '1. Hero Banner, 3D Visual & SEO Metadata',
          'Controls the top cosmic hero block and search-engine metadata.',
          [
            AppGradientSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Page Live & Published on Website',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              value: _isPublished,
              onChanged: (v) => setState(() => _isPublished = v),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _eyebrowCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Top Pill Badge (Eyebrow)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _heroImgCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Hero 3D Image URL / Asset',
                      hintText: 'assets/images/announcements_hero_3d.jpg',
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
                    controller: _heroTitleCtrl,
                    decoration: const InputDecoration(labelText: 'Hero Title'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _heroHlCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Gradient Highlight Text'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _heroSubCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Hero Subtitle'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _seoTitleCtrl,
                    decoration: const InputDecoration(labelText: 'SEO Title'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _seoDescCtrl,
                    decoration:
                        const InputDecoration(labelText: 'SEO Description'),
                  ),
                ),
              ],
            ),
          ],
        ),

        // 2. Feed & Category Filter Strip
        sectionCard(
          '2. Announcement Feed, Empty State & Category Filter Strip',
          'Customize the horizontal filter bar, card list heading, and empty-state copy.',
          [
            Row(
              children: [
                Expanded(
                  child: AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Category Filter Strip',
                        style: TextStyle(fontSize: 12.5)),
                    value: _showCatFilters,
                    onChanged: (v) => setState(() => _showCatFilters = v),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Search Input',
                        style: TextStyle(fontSize: 12.5)),
                    value: _showSearch,
                    onChanged: (v) => setState(() => _showSearch = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Featured Announcements',
                        style: TextStyle(fontSize: 12.5)),
                    value: _showFeaturedSection,
                    onChanged: (v) => setState(() => _showFeaturedSection = v),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppGradientSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show SHAMIIT Product/Division Filter',
                        style: TextStyle(fontSize: 12.5)),
                    value: _showDivisionFilter,
                    onChanged: (v) => setState(() => _showDivisionFilter = v),
                  ),
                ),
              ],
            ),
            if (_showFeaturedSection) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _featuredTitleCtrl,
                decoration: const InputDecoration(
                    labelText: 'Featured Section Heading'),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _latestTitleCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Feed Card Heading (e.g. Latest Announcements)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _readMoreCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Read More Button Label'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _emptyTitleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Empty State Title'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _emptySubCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Empty State Subtitle'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Category Filter Tabs',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                TextButton.icon(
                  onPressed: () => _editCategoryTabDialog(),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Tab', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _categoryTabs.asMap().entries.map((entry) {
                final idx = entry.key;
                final tab = entry.value;
                return InputChip(
                  label: Text('${tab['label']} (${tab['code']})',
                      style: const TextStyle(fontSize: 11.5)),
                  onPressed: () => _editCategoryTabDialog(idx),
                  onDeleted: _categoryTabs.length > 1
                      ? () => setState(() => _categoryTabs.removeAt(idx))
                      : null,
                );
              }).toList(),
            ),
          ],
        ),

        // 3. Right Sidebar Widgets
        sectionCard(
          '3. Right Sidebar Cards (Highlights, Subscribe Form & Archives)',
          'Toggle and customize each sidebar widget independently.',
          [
            AppGradientSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Announcement Highlights Card',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              value: _showHighlights,
              onChanged: (v) => setState(() => _showHighlights = v),
            ),
            if (_showHighlights) ...[
              TextField(
                controller: _hlTitleCtrl,
                decoration:
                    const InputDecoration(labelText: 'Highlights Card Title'),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Highlight Items',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  TextButton.icon(
                    onPressed: () => _editHighlightDialog(),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text('Add Highlight',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              ..._highlights.asMap().entries.map((e) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${e.value['title'] ?? ''}',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${e.value['subtitle'] ?? ''} • filter: ${e.value['category'] ?? ''}',
                        style: const TextStyle(fontSize: 11)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_rounded, size: 15),
                          onPressed: () => _editHighlightDialog(e.key),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              size: 15, color: Colors.redAccent),
                          onPressed: () =>
                              setState(() => _highlights.removeAt(e.key)),
                        ),
                      ],
                    ),
                  )),
            ],
            const Divider(height: 24),
            AppGradientSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Email Subscribe Widget Card',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              value: _showSubscribe,
              onChanged: (v) => setState(() => _showSubscribe = v),
            ),
            if (_showSubscribe) ...[
              AppGradientSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Require Double Opt-In Email Verification',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _requireDoubleOptIn,
                onChanged: (v) => setState(() => _requireDoubleOptIn = v),
              ),
              AppGradientSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Require Explicit Consent Checkbox',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _requireConsent,
                onChanged: (v) => setState(() => _requireConsent = v),
              ),
              if (_requireConsent) ...[
                TextField(
                  controller: _consentLabelCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Subscription Consent Checkbox Text'),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subTitleCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Subscribe Card Title'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _subBtnCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Subscribe Button Label'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subSubCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Subscribe Subtitle'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _subPlaceholderCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Email Placeholder Text'),
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 24),
            AppGradientSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Announcement Archives Card',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              value: _showArchives,
              onChanged: (v) => setState(() => _showArchives = v),
            ),
            if (_showArchives) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _archTitleCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Archives Card Title'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _archCtaCtrl,
                      decoration: const InputDecoration(
                          labelText: 'View Archives Link Label'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _archSubCtrl,
                decoration: const InputDecoration(
                    labelText: 'Archives Subtitle'),
              ),
            ],
          ],
        ),

        // 4. Bottom Conversion CTA Banner
        sectionCard(
          '4. Bottom Conversion CTA Banner',
          'Shown directly above the website footer.',
          [
            AppGradientSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Conversion CTA Banner',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              value: _showBanner,
              onChanged: (v) => setState(() => _showBanner = v),
            ),
            if (_showBanner) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _banTitleCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Banner Headline'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _banHlCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Gradient Highlight Text'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _banSubCtrl,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'Banner Subtitle'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _banBtnCtrl,
                      decoration:
                          const InputDecoration(labelText: 'CTA Button Label'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _banRouteCtrl,
                      decoration:
                          const InputDecoration(labelText: 'CTA Target Route'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Portal tab to dynamically manage configurable Announcement Categories
/// (`ANNOUNCEMENT_CATEGORY`) and SHAMIIT Products / Business Divisions
/// (`SHAMIIT_BUSINESS_DIVISION`) persisted in `platform_lookup_values`.
class PublicAnnouncementTaxonomiesTab extends StatefulWidget {
  final VoidCallback? onTaxonomiesChanged;
  const PublicAnnouncementTaxonomiesTab({super.key, this.onTaxonomiesChanged});

  @override
  State<PublicAnnouncementTaxonomiesTab> createState() =>
      _PublicAnnouncementTaxonomiesTabState();
}

class _PublicAnnouncementTaxonomiesTabState
    extends State<PublicAnnouncementTaxonomiesTab> {
  bool _loading = true;
  bool _busy = false;
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _divisions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiService()
          .get('/admin/announcements/taxonomies', useCache: false);
      final data = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _categories = (data['categories'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _divisions = (data['divisions'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Failed to load taxonomies: $e'),
            backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _openUpsert(String keyCode,
      [Map<String, dynamic>? existing]) async {
    final nameCtrl =
        TextEditingController(text: '${existing?['value_name'] ?? ''}');
    final codeCtrl =
        TextEditingController(text: '${existing?['value_code'] ?? ''}');
    final descCtrl =
        TextEditingController(text: '${existing?['description'] ?? ''}');
    final sortCtrl =
        TextEditingController(text: '${existing?['sort_order'] ?? 50}');
    String status = '${existing?['status'] ?? 'ACTIVE'}'.toUpperCase();
    final isCat = keyCode == 'ANNOUNCEMENT_CATEGORY';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? (isCat ? 'Add Announcement Category' : 'Add Product / Division')
              : (isCat ? 'Edit Category' : 'Edit Product / Division')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Display Name *')),
                const SizedBox(height: 10),
                TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Slug / Code (e.g. product_launches)')),
                const SizedBox(height: 10),
                TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'Description')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: sortCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Sort Order'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppSearchableDropdown<String>.fromMenuItems(
                        value: status == 'INACTIVE' ? 'INACTIVE' : 'ACTIVE',
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(
                              value: 'ACTIVE', child: Text('ACTIVE')),
                          DropdownMenuItem(
                              value: 'INACTIVE', child: Text('INACTIVE')),
                        ],
                        onChanged: (v) {
                          if (v != null) setD(() => status = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    setState(() => _busy = true);
    try {
      await ApiService().post('/admin/announcements/taxonomies', {
        if (existing?['id'] != null) 'id': '${existing!['id']}',
        'key_code': keyCode,
        if (codeCtrl.text.trim().isNotEmpty)
          'value_code': codeCtrl.text.trim(),
        'value_name': nameCtrl.text.trim(),
        'description': descCtrl.text.trim(),
        'sort_order': int.tryParse(sortCtrl.text.trim()) ?? 50,
        'status': status,
      });
      widget.onTaxonomiesChanged?.call();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved successfully!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Save failed: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteItem(Map<String, dynamic> row) async {
    final id = '${row['id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ApiService().delete('/admin/announcements/taxonomies/$id');
      widget.onTaxonomiesChanged?.call();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Delete failed: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    Widget buildSection({
      required String title,
      required String subtitle,
      required String keyCode,
      required List<Map<String, dynamic>> rows,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 15,
                            fontWeight: FontWeight.bold)),
                    Text(subtitle,
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF64748B))),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _busy ? null : () => _openUpsert(keyCode),
                  icon: const Icon(Icons.add_rounded,
                      size: 16, color: Colors.white),
                  label: Text(
                    keyCode == 'ANNOUNCEMENT_CATEGORY'
                        ? 'Add Category'
                        : 'Add Division',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(backgroundColor: primary),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...rows.map((r) {
              final active = '${r['status'] ?? 'ACTIVE'}'.toUpperCase() == 'ACTIVE';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.03)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${r['value_name'] ?? ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '${r['value_code'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: primary),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (active
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF64748B))
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  active ? 'ACTIVE' : 'INACTIVE',
                                  style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: active
                                          ? const Color(0xFF059669)
                                          : const Color(0xFF64748B)),
                                ),
                              ),
                            ],
                          ),
                          if ('${r['description'] ?? ''}'.trim().isNotEmpty)
                            Text(
                              '${r['description']}',
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF64748B)),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: Icon(Icons.edit_rounded, size: 16, color: primary),
                      onPressed: _busy ? null : () => _openUpsert(keyCode, r),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 16, color: Color(0xFFEF4444)),
                      onPressed: _busy ? null : () => _deleteItem(r),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSection(
          title: 'Configurable Corporate Announcement Categories',
          subtitle:
              'Powers category dropdowns, public filter pills, and /announcements/category/:slug routes.',
          keyCode: 'ANNOUNCEMENT_CATEGORY',
          rows: _categories,
        ),
        buildSection(
          title: 'SHAMIIT Products & Business Divisions',
          subtitle:
              'Associate corporate updates with SHAMIIT Corporate, EduSHAMIIT ERP, Apna School, Kisan Mitra, AI services, and more.',
          keyCode: 'SHAMIIT_BUSINESS_DIVISION',
          rows: _divisions,
        ),
      ],
    );
  }
}
