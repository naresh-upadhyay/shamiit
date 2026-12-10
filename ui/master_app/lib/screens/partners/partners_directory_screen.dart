import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';

class PartnersDirectoryScreen extends StatefulWidget {
  const PartnersDirectoryScreen({super.key});

  @override
  State<PartnersDirectoryScreen> createState() => _PartnersDirectoryScreenState();
}

class _PartnersDirectoryScreenState extends State<PartnersDirectoryScreen> {
  final _api = MasterApiService();
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String _statusFilter = 'all';
  String _planFilter = 'all';
  List<Map<String, dynamic>> _items = [];
  int _total = 0;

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
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/partners', query: {
        if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
        'status': _statusFilter,
        'plan_code': _planFilter,
        'page_size': 100,
      });
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _items = List<Map<String, dynamic>>.from(
          (data['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        _total = int.tryParse('${data['total'] ?? _items.length}') ?? _items.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _transitionStatus(Map<String, dynamic> partner) async {
    final current = '${partner['status'] ?? 'trial'}'.toLowerCase();
    final action = current == 'suspended'
        ? 'reactivate'
        : (current == 'trial' ? 'activate' : 'suspend');
    try {
      await _api.post('/api/master/partners/${partner['id']}/status', {
        'action': action,
        if (action == 'suspend') 'reason': 'Suspended via SHAMIIT Master Partners Registry',
      });
      if (!mounted) return;
      showMasterToast(context, 'Partner updated ($action)');
      _load();
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openOnboardModal() async {
    final companyCtrl = TextEditingController();
    final ownerNameCtrl = TextEditingController();
    final ownerEmailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final domainCtrl = TextEditingController();
    final regionCtrl = TextEditingController(text: 'IN-NORTH');
    final gstCtrl = TextEditingController();
    String planCode = 'growth_partner';
    String billingCycle = 'monthly';
    bool saving = false;

    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Onboard New EduSHAMIIT Partner'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: companyCtrl,
                    decoration: const InputDecoration(labelText: 'Partner Company Name *', hintText: 'e.g. Apex EdTech Partners'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ownerNameCtrl,
                          decoration: const InputDecoration(labelText: 'Partner Owner Name *'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(labelText: 'Phone'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ownerEmailCtrl,
                    decoration: const InputDecoration(labelText: 'Owner Work Email *', hintText: 'founder@partner.com'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: domainCtrl,
                          decoration: const InputDecoration(labelText: 'Primary Partner Domain', hintText: 'partners.acme.edu'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: regionCtrl,
                          decoration: const InputDecoration(labelText: 'Region'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: planCode,
                          decoration: const InputDecoration(labelText: 'Partner Plan'),
                          items: const [
                            DropdownMenuItem(value: 'starter_partner', child: Text('Starter (10 schools)', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'growth_partner', child: Text('Growth (50 schools)', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'enterprise_partner', child: Text('Enterprise (250 schools)', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setModalState(() => planCode = v ?? 'growth_partner'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: billingCycle,
                          decoration: const InputDecoration(labelText: 'Billing Cycle'),
                          items: const [
                            DropdownMenuItem(value: 'monthly', child: Text('Monthly', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'annual', child: Text('Annual', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setModalState(() => billingCycle = v ?? 'monthly'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: gstCtrl,
                    decoration: const InputDecoration(labelText: 'GST / Tax ID (Optional)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (companyCtrl.text.trim().isEmpty ||
                          ownerNameCtrl.text.trim().isEmpty ||
                          ownerEmailCtrl.text.trim().isEmpty) {
                        showMasterToast(ctx, 'Company name, owner name & email are required', isError: true);
                        return;
                      }
                      setModalState(() => saving = true);
                      try {
                        final res = await _api.post('/api/master/partners', {
                          'company_name': companyCtrl.text.trim(),
                          'owner_name': ownerNameCtrl.text.trim(),
                          'owner_email': ownerEmailCtrl.text.trim(),
                          'owner_phone': phoneCtrl.text.trim(),
                          'primary_domain': domainCtrl.text.trim(),
                          'plan_code': planCode,
                          'billing_cycle': billingCycle,
                          'region': regionCtrl.text.trim(),
                          'gst_number': gstCtrl.text.trim(),
                          'send_invite': true,
                        });
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop(Map<String, dynamic>.from(res['data'] ?? {}));
                        }
                      } catch (e) {
                        setModalState(() => saving = false);
                        if (ctx.mounted) {
                          showMasterToast(ctx, e.toString().replaceFirst('Exception: ', ''), isError: true);
                        }
                      }
                    },
              icon: saving
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check, size: 18),
              label: const Text('Create Partner'),
            ),
          ],
        ),
      ),
    );

    if (created != null && mounted) {
      await _showOneTimeCredentialsDialog(created);
      _load();
    }
  }

  Future<void> _showOneTimeCredentialsDialog(Map<String, dynamic> created) async {
    final apiKey = '${created['api_key_once'] ?? ''}';
    final inviteToken = '${created['invite_token_once'] ?? ''}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.verified_outlined, color: Color(0xFF10B981)),
            const SizedBox(width: 8),
            Expanded(child: Text('Partner Onboarded (${created['partner_code'] ?? ''})')),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Save these one-time credentials securely. They will not be shown again in plaintext:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              const Text('Partner Telemetry API Key (X-Partner-Key)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(height: 4),
              SelectableText(apiKey, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: apiKey));
                  showMasterToast(ctx, 'API Key copied');
                },
                icon: const Icon(Icons.copy, size: 15),
                label: const Text('Copy API Key'),
              ),
              if (inviteToken.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Partner Activation Token', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                const SizedBox(height: 4),
                SelectableText(inviteToken, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: inviteToken));
                    showMasterToast(ctx, 'Invite token copied');
                  },
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('Copy Activation Token'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Done')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'B2B PARTNER CONTROL PLANE',
            title: 'EduSHAMIIT Partners Directory',
            subtitle: 'Onboard regional EduSHAMIIT partners, enforce school quotas, inspect API health & rotate keys ($_total total).',
            icon: Icons.hub_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _openOnboardModal,
                icon: const Icon(Icons.add_business_outlined, size: 18),
                label: const Text('+ Onboard Partner'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Filter Partners',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 280,
                  child: TextField(
                    controller: _searchCtrl,
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: 'Search company, code, domain, email...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward, size: 18),
                        onPressed: _load,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: _statusFilter,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Statuses', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'active', child: Text('Active', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'trial', child: Text('Trial', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'suspended', child: Text('Suspended', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      setState(() => _statusFilter = v ?? 'all');
                      _load();
                    },
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: _planFilter,
                    decoration: const InputDecoration(labelText: 'Plan Tier'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Plans', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'starter_partner', child: Text('Starter Partner', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'growth_partner', child: Text('Growth Partner', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'enterprise_partner', child: Text('Enterprise Partner', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      setState(() => _planFilter = v ?? 'all');
                      _load();
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Registered Partners ($_total)',
            child: _loading
                ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                : _items.isEmpty
                    ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No partners match the current filter.')))
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Code')),
                            DataColumn(label: Text('Company & Owner')),
                            DataColumn(label: Text('Primary Domain')),
                            DataColumn(label: Text('Plan')),
                            DataColumn(label: Text('Schools Quota')),
                            DataColumn(label: Text('Rev Share')),
                            DataColumn(label: Text('Monthly Fee')),
                            DataColumn(label: Text('Health')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: _items.map((p) {
                            final st = '${p['status'] ?? 'trial'}';
                            return DataRow(cells: [
                              DataCell(Text('${p['partner_code'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text('${p['company_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('${p['owner_name'] ?? ''} • ${p['owner_email'] ?? ''}',
                                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                ],
                              )),
                              DataCell(Text('${p['primary_domain'] ?? '-'}')),
                              DataCell(Text('${p['plan_code'] ?? ''}')),
                              DataCell(Text('${p['schools_count_reported'] ?? 0} / ${p['max_schools_quota'] ?? 0}')),
                              DataCell(Text('${p['revenue_share_pct'] ?? 0}%')),
                              DataCell(Text('₹${p['monthly_base_fee'] ?? 0}')),
                              DataCell(Text('${p['health_score'] ?? 100}%')),
                              DataCell(MasterStatusBadge(st)),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => context.go('/console/partners/${p['id']}'),
                                    child: const Text('360 View'),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton(
                                    onPressed: () => _transitionStatus(p),
                                    child: Text(st == 'suspended'
                                        ? 'Reactivate'
                                        : (st == 'trial' ? 'Activate' : 'Suspend')),
                                  ),
                                ],
                              )),
                            ]);
                          }).toList(),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
