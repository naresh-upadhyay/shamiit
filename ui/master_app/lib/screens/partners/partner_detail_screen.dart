import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:master_shamiit_com/utils/pick_file.dart';

class PartnerDetailScreen extends StatefulWidget {
  const PartnerDetailScreen({super.key, required this.partnerId});
  final String partnerId;

  @override
  State<PartnerDetailScreen> createState() => _PartnerDetailScreenState();
}

class _PartnerDetailScreenState extends State<PartnerDetailScreen> with SingleTickerProviderStateMixin {
  final _api = MasterApiService();
  late final TabController _tabCtrl;

  bool _loading = true;
  bool _saving = false;
  Map<String, dynamic> _partner = {};
  List<Map<String, dynamic>> _domains = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _agreements = [];
  List<Map<String, dynamic>> _telemetry = [];
  List<Map<String, dynamic>> _files = [];
  bool _uploadingFile = false;
  final Map<String, bool> _entitlements = {
    'core_erp': true,
    'admissions': true,
    'fees_finance': true,
    'lms': true,
    'livekit_classes': true,
    'transport': false,
    'hostel': false,
    'ai_assistant': true,
    'custom_domains': true,
  };

  final _companyCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _domainCtrl = TextEditingController();
  final _apiUrlCtrl = TextEditingController();
  final _maxSchoolsCtrl = TextEditingController();
  final _maxStudentsCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _revShareCtrl = TextEditingController();
  final _regionCtrl = TextEditingController();
  final _gstCtrl = TextEditingController();
  String _planCode = 'growth_partner';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _companyCtrl.dispose();
    _phoneCtrl.dispose();
    _domainCtrl.dispose();
    _apiUrlCtrl.dispose();
    _maxSchoolsCtrl.dispose();
    _maxStudentsCtrl.dispose();
    _feeCtrl.dispose();
    _revShareCtrl.dispose();
    _regionCtrl.dispose();
    _gstCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/partners/${widget.partnerId}');
      final filesRes = await _api.get('/api/storage/files', query: {'partner_id': widget.partnerId});
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      final p = Map<String, dynamic>.from(data['partner'] ?? {});
      final entRows = List<Map<String, dynamic>>.from(
        (data['entitlements'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      if (!mounted) return;
      setState(() {
        _partner = p;
        _domains = List<Map<String, dynamic>>.from((data['domains'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _invoices = List<Map<String, dynamic>>.from((data['invoices'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _tickets = List<Map<String, dynamic>>.from((data['tickets'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _agreements = List<Map<String, dynamic>>.from((data['agreements'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _telemetry = List<Map<String, dynamic>>.from((data['telemetry'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _files = List<Map<String, dynamic>>.from((filesRes['data'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        for (final row in entRows) {
          final k = '${row['module_key'] ?? ''}';
          if (k.isNotEmpty) _entitlements[k] = row['enabled'] == true;
        }
        _companyCtrl.text = '${p['company_name'] ?? ''}';
        _phoneCtrl.text = '${p['owner_phone'] ?? ''}';
        _domainCtrl.text = '${p['primary_domain'] ?? ''}';
        _apiUrlCtrl.text = '${p['api_endpoint_url'] ?? ''}';
        _maxSchoolsCtrl.text = '${p['max_schools_quota'] ?? 25}';
        _maxStudentsCtrl.text = '${p['max_students_quota'] ?? 10000}';
        _feeCtrl.text = '${p['monthly_base_fee'] ?? 0}';
        _revShareCtrl.text = '${p['revenue_share_pct'] ?? 15}';
        _regionCtrl.text = '${p['region'] ?? 'IN-NORTH'}';
        _gstCtrl.text = '${p['gst_number'] ?? ''}';
        _planCode = '${p['plan_code'] ?? 'growth_partner'}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _savePartner() async {
    setState(() => _saving = true);
    try {
      await _api.put('/api/master/partners/${widget.partnerId}', {
        'company_name': _companyCtrl.text.trim(),
        'owner_phone': _phoneCtrl.text.trim(),
        'primary_domain': _domainCtrl.text.trim(),
        'api_endpoint_url': _apiUrlCtrl.text.trim(),
        'plan_code': _planCode,
        'max_schools_quota': int.tryParse(_maxSchoolsCtrl.text.trim()) ?? 25,
        'max_students_quota': int.tryParse(_maxStudentsCtrl.text.trim()) ?? 10000,
        'monthly_base_fee': double.tryParse(_feeCtrl.text.trim()) ?? 0,
        'revenue_share_pct': double.tryParse(_revShareCtrl.text.trim()) ?? 15,
        'region': _regionCtrl.text.trim(),
        'gst_number': _gstCtrl.text.trim(),
      });
      if (!mounted) return;
      showMasterToast(context, 'Partner profile & quotas saved');
      _load();
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rotateApiKey() async {
    try {
      final res = await _api.post('/api/master/partners/${widget.partnerId}/rotate-key', {});
      final key = '${(res['data'] ?? {})['api_key_once'] ?? ''}';
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Rotated Partner API Key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Previous API key is now invalidated. Store this key securely:'),
              const SizedBox(height: 10),
              SelectableText(key, style: const TextStyle(fontFamily: 'monospace')),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: key));
                showMasterToast(ctx, 'Copied to clipboard');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy Key'),
            ),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          ],
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _toggleStatus() async {
    final st = '${_partner['status'] ?? 'trial'}';
    final act = st == 'suspended' ? 'reactivate' : (st == 'trial' ? 'activate' : 'suspend');
    try {
      await _api.post('/api/master/partners/${widget.partnerId}/status', {'action': act});
      if (!mounted) return;
      showMasterToast(context, 'Partner $act completed');
      _load();
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _saveEntitlements() async {
    try {
      final list = _entitlements.entries
          .map((e) => {'module_key': e.key, 'enabled': e.value})
          .toList();
      await _api.post('/api/master/partners/${widget.partnerId}/entitlements', {
        'entitlements': list,
      });
      if (!mounted) return;
      showMasterToast(context, 'Partner module entitlements saved');
    } catch (e) {
      if (!mounted) return;
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final status = '${_partner['status'] ?? 'trial'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: MasterPageHeader(
            eyebrow: 'PARTNER 360 • ${_partner['partner_code'] ?? ''}',
            title: '${_partner['company_name'] ?? 'Partner Detail'}',
            subtitle: '${_partner['owner_name'] ?? ''} (${_partner['owner_email'] ?? ''}) • Health ${_partner['health_score'] ?? 100}%',
            icon: Icons.apartment_outlined,
            onRefresh: _load,
            actions: [
              OutlinedButton.icon(
                onPressed: () => context.go('/console/partners'),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Directory'),
              ),
              OutlinedButton.icon(
                onPressed: _rotateApiKey,
                icon: const Icon(Icons.key_outlined, size: 16),
                label: const Text('Rotate API Key'),
              ),
              FilledButton(
                onPressed: _toggleStatus,
                child: Text(status == 'suspended' ? 'Reactivate' : (status == 'trial' ? 'Activate' : 'Suspend')),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: MasterTabBar(
            controller: _tabCtrl,
            tabs: const [
              MasterTabItem(label: 'Overview & Quotas', icon: Icons.tune_rounded),
              MasterTabItem(label: 'Custom Domains', icon: Icons.dns_outlined),
              MasterTabItem(label: 'Billing & Invoices', icon: Icons.receipt_long_outlined),
              MasterTabItem(label: 'Entitlements', icon: Icons.extension_outlined),
              MasterTabItem(label: 'Tickets & Files', icon: Icons.folder_shared_outlined),
              MasterTabItem(label: 'Live Telemetry', icon: Icons.monitor_heart_outlined),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildOverviewTab(),
              _buildDomainsTab(),
              _buildBillingTab(),
              _buildEntitlementsTab(),
              _buildTicketsAgreementsTab(),
              _buildTelemetryTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: MasterSectionCard(
        title: 'Partner Contract, Quotas & Endpoint Configuration',
        subtitle: 'API Prefix: ${_partner['api_key_prefix'] ?? 'None'} • Schools Reported: ${_partner['schools_count_reported'] ?? 0}',
        actions: [
          FilledButton.icon(
            onPressed: _saving ? null : _savePartner,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(_saving ? 'Saving...' : 'Save Changes'),
          ),
        ],
        child: Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            SizedBox(width: 280, child: TextField(controller: _companyCtrl, decoration: const InputDecoration(labelText: 'Company Name'))),
            SizedBox(width: 240, child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Owner Phone'))),
            SizedBox(width: 260, child: TextField(controller: _domainCtrl, decoration: const InputDecoration(labelText: 'Primary Domain'))),
            SizedBox(width: 300, child: TextField(controller: _apiUrlCtrl, decoration: const InputDecoration(labelText: 'Partner API Endpoint URL'))),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                value: _planCode,
                decoration: const InputDecoration(labelText: 'Plan Tier'),
                items: const [
                  DropdownMenuItem(value: 'starter_partner', child: Text('Starter Partner')),
                  DropdownMenuItem(value: 'growth_partner', child: Text('Growth Partner')),
                  DropdownMenuItem(value: 'enterprise_partner', child: Text('Enterprise Partner')),
                ],
                onChanged: (v) => setState(() => _planCode = v ?? 'growth_partner'),
              ),
            ),
            SizedBox(width: 180, child: TextField(controller: _maxSchoolsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Schools Quota'))),
            SizedBox(width: 180, child: TextField(controller: _maxStudentsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Students Quota'))),
            SizedBox(width: 180, child: TextField(controller: _feeCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Monthly Fee (INR)'))),
            SizedBox(width: 160, child: TextField(controller: _revShareCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Rev Share (%)'))),
            SizedBox(width: 180, child: TextField(controller: _regionCtrl, decoration: const InputDecoration(labelText: 'Region'))),
            SizedBox(width: 220, child: TextField(controller: _gstCtrl, decoration: const InputDecoration(labelText: 'GST Number'))),
          ],
        ),
      ),
    );
  }

  Widget _buildDomainsTab() {
    final domInput = TextEditingController();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: MasterSectionCard(
        title: 'Partner Custom Domains (${_domains.length})',
        subtitle: 'Partner portals served under custom CNAME/A hostnames',
        actions: [
          SizedBox(
            width: 240,
            child: TextField(
              controller: domInput,
              decoration: const InputDecoration(hintText: 'partners.domain.com', isDense: true),
            ),
          ),
          FilledButton(
            onPressed: () async {
              if (domInput.text.trim().isEmpty) return;
              try {
                await _api.post('/api/master/domains', {
                  'partner_id': widget.partnerId,
                  'domain': domInput.text.trim(),
                  'is_primary': true,
                  'enforce_https': true,
                });
                if (!mounted) return;
                showMasterToast(context, 'Custom domain bound');
                _load();
              } catch (e) {
                if (!mounted) return;
                showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
              }
            },
            child: const Text('+ Bind Domain'),
          ),
        ],
        child: _domains.isEmpty
            ? const Padding(padding: EdgeInsets.all(20), child: Text('No custom domains bound to this partner.'))
            : Column(
                children: _domains.map((d) {
                  return ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: Text('${d['domain'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('DNS: ${d['dns_status']} • TLS: ${d['tls_status']} • TXT: ${d['verification_token']}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () async {
                        await _api.delete('/api/master/domains/${d['id']}');
                        if (mounted) _load();
                      },
                    ),
                  );
                }).toList(),
              ),
      ),
    );
  }

  Widget _buildBillingTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: MasterSectionCard(
        title: 'Partner GST Invoices (${_invoices.length})',
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final amt = double.tryParse(_feeCtrl.text.trim()) ?? 4999;
              await _api.post('/api/master/billing/invoices', {
                'partner_id': widget.partnerId,
                'amount': amt > 0 ? amt : 4999,
                'tax_rate_pct': 18.0,
                'notes': 'Partner Monthly Licensing Fee',
              });
              if (!mounted) return;
              showMasterToast(context, 'GST Invoice issued');
              _load();
            },
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: const Text('Issue Invoice'),
          ),
        ],
        child: _invoices.isEmpty
            ? const Padding(padding: EdgeInsets.all(20), child: Text('No invoices issued yet.'))
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Invoice #')),
                    DataColumn(label: Text('Subtotal')),
                    DataColumn(label: Text('GST')),
                    DataColumn(label: Text('Total')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Action')),
                  ],
                  rows: _invoices.map((inv) {
                    final paid = '${inv['status']}' == 'paid';
                    return DataRow(cells: [
                      DataCell(Text('${inv['invoice_number'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(Text('₹${inv['amount'] ?? 0}')),
                      DataCell(Text('₹${inv['tax_amount'] ?? 0}')),
                      DataCell(Text('₹${inv['total_amount'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(MasterStatusBadge('${inv['status'] ?? 'issued'}')),
                      DataCell(paid
                          ? const Text('Settled')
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
    );
  }

  Widget _buildEntitlementsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: MasterSectionCard(
        title: 'Partner Module Entitlements',
        subtitle: 'Control which EduSHAMIIT capabilities this partner can provision to client schools.',
        actions: [
          FilledButton.icon(
            onPressed: _saveEntitlements,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save Entitlements'),
          ),
        ],
        child: Column(
          children: _entitlements.entries.map((entry) {
            return SwitchListTile(
              title: Text(entry.key.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              subtitle: Text('Module Key: ${entry.key}'),
              value: entry.value,
              onChanged: (v) => setState(() => _entitlements[entry.key] = v),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTicketsAgreementsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          MasterSectionCard(
            title: 'Partner Support Tickets (${_tickets.length})',
            child: _tickets.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('No tickets linked to this partner.'))
                : Column(
                    children: _tickets.map((t) {
                      return ListTile(
                        leading: const Icon(Icons.confirmation_number_outlined),
                        title: Text('${t['ticket_number']} • ${t['subject']}'),
                        subtitle: Text('Priority: ${t['priority']}'),
                        trailing: MasterStatusBadge('${t['status'] ?? 'open'}'),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Legal & Partner Agreements (${_agreements.length})',
            child: _agreements.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('No signed partner agreements recorded.'))
                : Column(
                    children: _agreements.map((a) {
                      return ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: Text('${a['document_type']} (${a['version']})'),
                        subtitle: Text('Signed by: ${a['signed_by_name']}'),
                        trailing: MasterStatusBadge('${a['status'] ?? 'signed'}'),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          MasterSectionCard(
            title: 'Supabase File Storage — Partner Documents (${_files.length})',
            subtitle: 'Stored in Supabase Storage bucket partner-agreements',
            actions: [
              FilledButton.icon(
                onPressed: _uploadingFile
                    ? null
                    : () async {
                        final picked = await pickUploadFile();
                        if (picked == null) return;
                        setState(() => _uploadingFile = true);
                        try {
                          await _api.uploadBytes(
                            '/api/storage/upload',
                            bytes: picked.bytes,
                            filename: picked.name,
                            fields: {
                              'bucket': 'partner-agreements',
                              'category': 'agreement',
                              'partner_id': widget.partnerId,
                            },
                          );
                          if (!mounted) return;
                          showMasterToast(context, 'Uploaded ${picked.name} to Supabase Storage');
                          _load();
                        } catch (e) {
                          if (!mounted) return;
                          showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
                        } finally {
                          if (mounted) setState(() => _uploadingFile = false);
                        }
                      },
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_uploadingFile ? 'Uploading...' : 'Upload Document'),
              ),
            ],
            child: _files.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('No partner documents uploaded to Supabase Storage yet.'))
                : Column(
                    children: _files.map((f) {
                      final pubPath = '${f['public_url'] ?? ''}';
                      final fullUrl = '${MasterConfig.baseUrl}$pubPath';
                      return ListTile(
                        leading: const Icon(Icons.insert_drive_file_outlined),
                        title: Text('${f['original_filename'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${f['bucket']} • ${f['size_bytes'] ?? 0} bytes'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Open File',
                              icon: const Icon(Icons.open_in_new, size: 18),
                              onPressed: () => launchUrl(Uri.parse(fullUrl), mode: LaunchMode.externalApplication),
                            ),
                            IconButton(
                              tooltip: 'Delete File',
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                              onPressed: () async {
                                await _api.delete('/api/storage/files/${f['id']}');
                                if (mounted) _load();
                              },
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: MasterSectionCard(
        title: 'Live Heartbeat Telemetry (${_telemetry.length} samples)',
        subtitle: 'Reported directly via X-Partner-Key POST /api/master/partners/telemetry',
        child: _telemetry.isEmpty
            ? const Padding(padding: EdgeInsets.all(20), child: Text('No telemetry heartbeats ingested yet.'))
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Schools')),
                    DataColumn(label: Text('Students')),
                    DataColumn(label: Text('Active Users')),
                    DataColumn(label: Text('CPU %')),
                    DataColumn(label: Text('Memory %')),
                    DataColumn(label: Text('P95 (ms)')),
                    DataColumn(label: Text('Uptime %')),
                    DataColumn(label: Text('Version')),
                  ],
                  rows: _telemetry.map((t) {
                    return DataRow(cells: [
                      DataCell(Text('${t['schools_count'] ?? 0}')),
                      DataCell(Text('${t['students_count'] ?? 0}')),
                      DataCell(Text('${t['active_users'] ?? 0}')),
                      DataCell(Text('${t['cpu_pct'] ?? 0}%')),
                      DataCell(Text('${t['memory_pct'] ?? 0}%')),
                      DataCell(Text('${t['api_p95_ms'] ?? 0}ms')),
                      DataCell(Text('${t['uptime_pct'] ?? 99.9}%')),
                      DataCell(Text('${t['reported_version'] ?? ''}')),
                    ]);
                  }).toList(),
                ),
              ),
      ),
    );
  }
}
