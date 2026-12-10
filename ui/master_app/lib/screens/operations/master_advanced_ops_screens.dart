import 'package:flutter/material.dart';
import 'package:shamiit_core/shamiit_core.dart';

class MasterApiGatewayScreen extends StatefulWidget {
  const MasterApiGatewayScreen({super.key});

  @override
  State<MasterApiGatewayScreen> createState() => _MasterApiGatewayScreenState();
}

class _MasterApiGatewayScreenState extends State<MasterApiGatewayScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  List<Map<String, dynamic>> _logs = [];
  List<Map<String, dynamic>> _keys = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/api-logs', query: {'limit': 80});
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _logs = List<Map<String, dynamic>>.from((data['logs'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _keys = List<Map<String, dynamic>>.from((data['partner_keys'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'EDGE API & TELEMETRY GATEWAY',
            title: 'API Gateway & Partner Key Registry',
            subtitle: 'Inspect partner X-Partner-Key telemetry prefixes & live HTTP request latency logs.',
            icon: Icons.hub_rounded,
            isLoading: _loading,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else ...[
            MasterSectionCard(
              title: 'Issued Partner API Keys (${_keys.length})',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Code')),
                    DataColumn(label: Text('Company')),
                    DataColumn(label: Text('API Prefix')),
                    DataColumn(label: Text('Last Heartbeat')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: _keys.map((k) {
                    return DataRow(cells: [
                      DataCell(Text('${k['partner_code']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(Text('${k['company_name']}')),
                      DataCell(SelectableText('${k['api_key_prefix'] ?? '-'}', style: const TextStyle(fontFamily: 'monospace'))),
                      DataCell(Text('${k['last_heartbeat_at'] ?? 'Never'}')),
                      DataCell(MasterStatusBadge('${k['status']}')),
                    ]);
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 16),
            MasterSectionCard(
              title: 'Recent API Request Logs (${_logs.length})',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Method')),
                    DataColumn(label: Text('Path')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Latency')),
                    DataColumn(label: Text('Client IP')),
                  ],
                  rows: _logs.map((l) {
                    final sc = int.tryParse('${l['status_code'] ?? 200}') ?? 200;
                    return DataRow(cells: [
                      DataCell(Text('${l['method']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(Text('${l['path']}')),
                      DataCell(MasterStatusBadge(sc >= 500 ? 'critical' : (sc >= 400 ? 'warning' : 'healthy'))),
                      DataCell(Text('${l['response_time_ms']} ms')),
                      DataCell(Text('${l['ip_address'] ?? '-'}')),
                    ]);
                  }).toList(),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class MasterComplianceScreen extends StatefulWidget {
  const MasterComplianceScreen({super.key});

  @override
  State<MasterComplianceScreen> createState() => _MasterComplianceScreenState();
}

class _MasterComplianceScreenState extends State<MasterComplianceScreen> with SingleTickerProviderStateMixin {
  final _api = MasterApiService();
  late final TabController _tabCtrl;
  bool _loading = true;
  List<Map<String, dynamic>> _agreements = [];
  List<Map<String, dynamic>> _partners = [];
  List<Map<String, dynamic>> _policies = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/compliance');
      final data = Map<String, dynamic>.from(res['data'] ?? {});
      if (!mounted) return;
      setState(() {
        _agreements = List<Map<String, dynamic>>.from((data['agreements'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _partners = List<Map<String, dynamic>>.from((data['partner_compliance'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _policies = List<Map<String, dynamic>>.from((data['policies'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'LEGAL & DPDP GOVERNANCE',
            title: 'Compliance, SLA & Partner Agreements',
            subtitle: 'Track signed partner contracts, DPDP data retention controls & regional compliance.',
            icon: Icons.gavel_rounded,
            isLoading: _loading,
            onRefresh: _load,
          ),
          const SizedBox(height: 14),
          MasterTabBar(
            controller: _tabCtrl,
            tabs: const [
              MasterTabItem(label: 'Signed Agreements', icon: Icons.description_outlined),
              MasterTabItem(label: 'Partner Readiness', icon: Icons.verified_user_outlined),
              MasterTabItem(label: 'Corporate Policies', icon: Icons.policy_outlined),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            AnimatedBuilder(
              animation: _tabCtrl,
              builder: (context, _) {
                if (_tabCtrl.index == 0) {
                  return MasterSectionCard(
                    title: 'Signed Agreements (${_agreements.length})',
                    child: _agreements.isEmpty
                        ? const Text('No partner agreements signed yet.')
                        : Column(
                            children: _agreements.map((a) {
                              return ListTile(
                                leading: const Icon(Icons.description_outlined),
                                title: Text('${a['partner_name']} — ${a['document_type']} (${a['version']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('Signed by: ${a['signed_by_name']} • Partner Code: ${a['partner_code']}'),
                                trailing: MasterStatusBadge('${a['status']}'),
                              );
                            }).toList(),
                          ),
                  );
                }
                if (_tabCtrl.index == 1) {
                  return MasterSectionCard(
                    title: 'Partner Tax & Agreement Readiness',
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Code')),
                          DataColumn(label: Text('Partner')),
                          DataColumn(label: Text('Region / Country')),
                          DataColumn(label: Text('GST / Tax ID')),
                          DataColumn(label: Text('Agreements')),
                          DataColumn(label: Text('Status')),
                        ],
                        rows: _partners.map((p) {
                          return DataRow(cells: [
                            DataCell(Text('${p['partner_code']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text('${p['company_name']}')),
                            DataCell(Text('${p['region']} / ${p['country']}')),
                            DataCell(Text('${p['gst_number'] ?? '-'}')),
                            DataCell(Text('${p['signed_agreements']}')),
                            DataCell(MasterStatusBadge('${p['status']}')),
                          ]);
                        }).toList(),
                      ),
                    ),
                  );
                }
                return MasterSectionCard(
                  title: 'Enforced Security & Retention Controls',
                  child: Column(
                    children: _policies.map((pol) {
                      return ListTile(
                        leading: const Icon(Icons.shield_outlined),
                        title: Text('${pol['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('Code: ${pol['code']} • Retention: ${pol['retention_days']} days'),
                        trailing: MasterStatusBadge('${pol['status']}'),
                      );
                    }).toList(),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class MasterBackupsScreen extends StatefulWidget {
  const MasterBackupsScreen({super.key});

  @override
  State<MasterBackupsScreen> createState() => _MasterBackupsScreenState();
}

class _MasterBackupsScreenState extends State<MasterBackupsScreen> {
  final _api = MasterApiService();
  bool _loading = true;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _api.get('/api/master/backups');
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(res['data'] ?? {});
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMasterToast(context, e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = Map<String, dynamic>.from(_data['database'] ?? {});
    final tables = List<Map<String, dynamic>>.from((_data['tables'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)));
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MasterPageHeader(
            eyebrow: 'SUPABASE DATA GOVERNANCE',
            title: 'Data Storage & Database Snapshots',
            subtitle: '${_data['storage_backend'] ?? 'Supabase Postgres 15'} • DB Size: ${db['db_size'] ?? '-'}',
            icon: Icons.backup_table_rounded,
            isLoading: _loading,
            onRefresh: _load,
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            MasterSectionCard(
              title: 'Top PostgreSQL Tables (${tables.length})',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Table Name')),
                    DataColumn(label: Text('Live Rows')),
                    DataColumn(label: Text('Total Relation Size')),
                  ],
                  rows: tables.map((t) {
                    return DataRow(cells: [
                      DataCell(Text('${t['table_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace'))),
                      DataCell(Text('${t['row_count']}')),
                      DataCell(Text('${t['table_size']}')),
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
