import 'package:flutter/material.dart';
import 'package:shamiit_core/shamiit_core.dart';

class PartnerDomainsScreen extends StatefulWidget {
  const PartnerDomainsScreen({super.key});

  @override
  State<PartnerDomainsScreen> createState() => _PartnerDomainsScreenState();
}

class _PartnerDomainsScreenState extends State<PartnerDomainsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _domains = [];
  List<Map<String, dynamic>> _partners = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/domains');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _domains = List<Map<String, dynamic>>.from((data['domains'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _partners = List<Map<String, dynamic>>.from((data['partners'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openBindDialog() async {
    if (_partners.isEmpty) {
      showMasterToast(context, 'Create a partner first before binding a domain', isError: true);
      return;
    }
    String selectedPartnerId = '${_partners.first['id']}';
    final domCtrl = TextEditingController();
    bool primary = true;
    bool https = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Bind Partner Custom Domain'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: selectedPartnerId,
                  decoration: const InputDecoration(labelText: 'Select Partner'),
                  items: _partners.map((p) {
                    return DropdownMenuItem(
                      value: '${p['id']}',
                      child: Text('${p['company_name']} (${p['partner_code']})'),
                    );
                  }).toList(),
                  onChanged: (v) => setModalState(() => selectedPartnerId = v ?? selectedPartnerId),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: domCtrl,
                  decoration: const InputDecoration(labelText: 'Hostname *', hintText: 'partners.example.edu'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  value: primary,
                  onChanged: (v) => setModalState(() => primary = v),
                  title: const Text('Primary Partner Domain'),
                  contentPadding: EdgeInsets.zero,
                ),
                SwitchListTile(
                  value: https,
                  onChanged: (v) => setModalState(() => https = v),
                  title: const Text('Enforce TLS / HTTPS'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await _api.post('/api/master/domains', {
                    'partner_id': selectedPartnerId,
                    'domain': domCtrl.text.trim(),
                    'is_primary': primary,
                    'enforce_https': https,
                  });
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    showMasterToast(context, 'Domain bound & DNS verification instructions generated');
                    _load();
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    showMasterToast(ctx, e.toString().replaceFirst('Exception: ', ''), isError: true);
                  }
                }
              },
              child: const Text('Bind Domain'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'EDGE ROUTING & DNS',
            title: 'Partner Custom Domains',
            subtitle: 'Bind custom Partner Console hostnames & publish dynamic CNAME / A / TXT verification records.',
            icon: Icons.dns_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _openBindDialog,
                icon: const Icon(Icons.add_link, size: 18),
                label: const Text('+ Bind Domain'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Bound Hostnames (${_domains.length})',
            child: _loading
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                : _domains.isEmpty
                    ? const Padding(padding: EdgeInsets.all(20), child: Text('No custom partner domains configured yet.'))
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Domain')),
                            DataColumn(label: Text('Partner')),
                            DataColumn(label: Text('DNS Status')),
                            DataColumn(label: Text('TLS')),
                            DataColumn(label: Text('Verification Token')),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: _domains.map((d) {
                            return DataRow(cells: [
                              DataCell(Text('${d['domain'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Text('${d['partner_name'] ?? ''} (${d['partner_code'] ?? ''})')),
                              DataCell(MasterStatusBadge('${d['dns_status'] ?? 'pending'}')),
                              DataCell(MasterStatusBadge('${d['tls_status'] ?? 'pending'}')),
                              DataCell(SelectableText('${d['verification_token'] ?? ''}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11))),
                              DataCell(IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                onPressed: () async {
                                  await _api.delete('/api/master/domains/${d['id']}');
                                  if (mounted) _load();
                                },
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

class PartnerBillingScreen extends StatefulWidget {
  const PartnerBillingScreen({super.key});

  @override
  State<PartnerBillingScreen> createState() => _PartnerBillingScreenState();
}

class _PartnerBillingScreenState extends State<PartnerBillingScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _subs = [];
  List<Map<String, dynamic>> _invoices = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/billing');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _plans = List<Map<String, dynamic>>.from((data['plans'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _subs = List<Map<String, dynamic>>.from((data['subscriptions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _invoices = List<Map<String, dynamic>>.from((data['invoices'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openInvoiceDialog() async {
    if (_subs.isEmpty) {
      showMasterToast(context, 'No partner subscriptions available yet', isError: true);
      return;
    }
    String partnerId = '${_subs.first['partner_id']}';
    final amountCtrl = TextEditingController(text: '${_subs.first['monthly_fee'] ?? 24999}');
    final notesCtrl = TextEditingController(text: 'Partner Platform License Fee');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Issue Partner GST Invoice'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: partnerId,
                  decoration: const InputDecoration(labelText: 'Partner'),
                  items: _subs.map((s) {
                    return DropdownMenuItem(
                      value: '${s['partner_id']}',
                      child: Text('${s['partner_name']} (${s['partner_code']})'),
                    );
                  }).toList(),
                  onChanged: (v) => setModalState(() => partnerId = v ?? partnerId),
                ),
                const SizedBox(height: 12),
                TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Base Amount (INR, +18% GST)')),
                const SizedBox(height: 12),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'Description')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await _api.post('/api/master/billing/invoices', {
                    'partner_id': partnerId,
                    'amount': double.tryParse(amountCtrl.text.trim()) ?? 4999,
                    'tax_rate_pct': 18.0,
                    'notes': notesCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    showMasterToast(context, 'GST Invoice issued');
                    _load();
                  }
                } catch (e) {
                  if (ctx.mounted) showMasterToast(ctx, e.toString().replaceFirst('Exception: ', ''), isError: true);
                }
              },
              child: const Text('Issue Invoice'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: MasterPageHeader(
              eyebrow: 'B2B PARTNER REVENUE',
              title: 'Partner Plans & GST Billing',
              subtitle: 'Manage wholesale partner pricing tiers, active subscriptions & 18% GST invoices.',
              icon: Icons.receipt_long_outlined,
              onRefresh: _load,
              actions: [
                FilledButton.icon(
                  onPressed: _openInvoiceDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('+ Issue GST Invoice'),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(tabs: [
              Tab(text: 'GST Invoices'),
              Tab(text: 'Active Subscriptions'),
              Tab(text: 'Partner Plans'),
            ]),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    children: [
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: MasterSectionCard(
                          title: 'Issued Invoices (${_invoices.length})',
                          child: _invoices.isEmpty
                              ? const Text('No invoices yet.')
                              : SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    columns: const [
                                      DataColumn(label: Text('Invoice #')),
                                      DataColumn(label: Text('Partner')),
                                      DataColumn(label: Text('Base')),
                                      DataColumn(label: Text('GST')),
                                      DataColumn(label: Text('Total')),
                                      DataColumn(label: Text('Status')),
                                      DataColumn(label: Text('Action')),
                                    ],
                                    rows: _invoices.map((inv) {
                                      final paid = '${inv['status']}' == 'paid';
                                      return DataRow(cells: [
                                        DataCell(Text('${inv['invoice_number']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                        DataCell(Text('${inv['partner_name'] ?? ''}')),
                                        DataCell(Text('₹${inv['amount']}')),
                                        DataCell(Text('₹${inv['tax_amount']}')),
                                        DataCell(Text('₹${inv['total_amount']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                        DataCell(MasterStatusBadge('${inv['status']}')),
                                        DataCell(paid
                                            ? const Text('Paid')
                                            : TextButton(
                                                onPressed: () async {
                                                  await _api.post('/api/master/billing/invoices/${inv['id']}/mark-paid', {});
                                                  if (mounted) _load();
                                                },
                                                child: const Text('Mark Paid'),
                                              )),
                                      ]);
                                    }).toList(),
                                  ),
                                ),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: MasterSectionCard(
                          title: 'Partner Subscriptions (${_subs.length})',
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Partner')),
                                DataColumn(label: Text('Plan')),
                                DataColumn(label: Text('Monthly Fee')),
                                DataColumn(label: Text('Rev Share')),
                                DataColumn(label: Text('Status')),
                              ],
                              rows: _subs.map((s) {
                                return DataRow(cells: [
                                  DataCell(Text('${s['partner_name']} (${s['partner_code']})')),
                                  DataCell(Text('${s['plan_code']}')),
                                  DataCell(Text('₹${s['monthly_fee']}')),
                                  DataCell(Text('${s['revenue_share_pct']}%')),
                                  DataCell(MasterStatusBadge('${s['status']}')),
                                ]);
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: _plans.map((p) {
                            return SizedBox(
                              width: 320,
                              child: MasterSectionCard(
                                title: '${p['name']}',
                                subtitle: '${p['code']} • Up to ${p['max_schools']} schools',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('₹${p['monthly_fee']}/mo', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 6),
                                    Text('${p['description'] ?? ''}'),
                                    const SizedBox(height: 8),
                                    Text('Default Rev Share: ${p['default_revenue_share_pct']}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class PartnerSupportSessionsScreen extends StatefulWidget {
  const PartnerSupportSessionsScreen({super.key});

  @override
  State<PartnerSupportSessionsScreen> createState() => _PartnerSupportSessionsScreenState();
}

class _PartnerSupportSessionsScreenState extends State<PartnerSupportSessionsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _partners = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Future.wait([
        _api.get('/api/master/support-sessions'),
        _api.get('/api/master/partners', query: {'page_size': 100}),
      ]);
      if (!mounted) return;
      setState(() {
        _sessions = List<Map<String, dynamic>>.from((res[0]['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _partners = List<Map<String, dynamic>>.from(((res[1]['data'] ?? {})['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _openStartDialog() async {
    if (_partners.isEmpty) return;
    String pid = '${_partners.first['id']}';
    final reasonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start Audited Partner Support Session'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: pid,
                decoration: const InputDecoration(labelText: 'Partner'),
                items: _partners.map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['company_name']}'))).toList(),
                onChanged: (v) => pid = v ?? pid,
              ),
              const SizedBox(height: 12),
              TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Audit Justification Reason *')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) return;
              await _api.post('/api/master/support-sessions', {
                'partner_id': pid,
                'reason': reasonCtrl.text.trim(),
                'duration_minutes': 30,
              });
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) _load();
            },
            child: const Text('Start 30m Session'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'ZERO-TRUST SUPPORT ACCESS',
            title: 'Partner Support Sessions',
            subtitle: 'Time-boxed, audited impersonation & diagnostic sessions for Partner troubleshooting.',
            icon: Icons.support_agent_outlined,
            onRefresh: _load,
            actions: [
              FilledButton.icon(
                onPressed: _openStartDialog,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Start Session'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Session Audit Trail (${_sessions.length})',
            child: _loading
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                : _sessions.isEmpty
                    ? const Padding(padding: EdgeInsets.all(20), child: Text('No partner support sessions recorded yet.'))
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Code')),
                            DataColumn(label: Text('Partner')),
                            DataColumn(label: Text('Operator')),
                            DataColumn(label: Text('Reason')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Action')),
                          ],
                          rows: _sessions.map((s) {
                            final active = '${s['status']}' == 'active';
                            return DataRow(cells: [
                              DataCell(Text('${s['session_code']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Text('${s['partner_name']}')),
                              DataCell(Text('${s['actor_name']}')),
                              DataCell(Text('${s['reason']}')),
                              DataCell(MasterStatusBadge('${s['status']}')),
                              DataCell(active
                                  ? TextButton(
                                      onPressed: () async {
                                        await _api.post('/api/master/support-sessions/${s['id']}/end', {});
                                        if (mounted) _load();
                                      },
                                      child: const Text('End Now'),
                                    )
                                  : const Text('Closed')),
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
