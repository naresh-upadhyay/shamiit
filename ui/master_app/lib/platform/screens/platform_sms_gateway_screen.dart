import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform_providers.dart';

/// Centralized Multi-Org SMS Gateway Hub & Shared Relay Monitor (`/platform/sms-gateway`).
class PlatformSmsGatewayScreen extends ConsumerStatefulWidget {
  final String? preselectedOrgId;
  const PlatformSmsGatewayScreen({super.key, this.preselectedOrgId});

  @override
  ConsumerState<PlatformSmsGatewayScreen> createState() =>
      _PlatformSmsGatewayScreenState();
}

class _PlatformSmsGatewayScreenState
    extends ConsumerState<PlatformSmsGatewayScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _tabIndex = 0;
  bool _loading = true;
  String _selectedOrgId = 'all';

  Map<String, dynamic> _overview = {};
  List<Map<String, dynamic>> _orgs = [];
  List<Map<String, dynamic>> _devices = [];
  List<Map<String, dynamic>> _sims = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _webhooks = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted && _tabIndex != _tabController.index) {
        setState(() => _tabIndex = _tabController.index);
      }
    });
    if (widget.preselectedOrgId != null && widget.preselectedOrgId!.isNotEmpty) {
      _selectedOrgId = widget.preselectedOrgId!;
    }
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final q = <String, dynamic>{if (_selectedOrgId != 'all') 'org_id': _selectedOrgId};
      final results = await Future.wait([
        ApiService().get('/identity/admin/organizations', query: {'limit': '250'}, useCache: false),
        ApiService().get('/master/sms-gateway/overview', query: q, useCache: false),
        ApiService().get('/master/sms-gateway/devices', query: q, useCache: false),
        ApiService().get('/master/sms-gateway/sims', query: q, useCache: false),
        ApiService().get('/master/sms-gateway/messages', query: q, useCache: false),
        ApiService().get('/master/sms-gateway/webhooks', useCache: false),
      ]);
      if (!mounted) return;
      setState(() {
        _orgs = ((results[0]['data']?['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _overview = Map<String, dynamic>.from((results[1]['data'] as Map?) ?? {});
        _devices = ((results[2]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _sims = ((results[3]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _messages = ((results[4]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _webhooks = ((results[5]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<void> _toggleSharedRelay(Map<String, dynamic> device, bool val) async {
    try {
      await ApiService().post(
        '/master/sms-gateway/devices/${device['device_id']}/toggle-shared-relay?allow_shared_relay=$val',
        {},
      );
      if (mounted) showPlatformToast(context, 'Updated shared relay pool for ${device['device_name']}');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openSendTestSmsDialog() async {
    final phoneCtrl = TextEditingController();
    final msgCtrl = TextEditingController(text: 'Test message from SHAMIIT Central SMS Hub.');
    String targetOrg = _selectedOrgId != 'all'
        ? _selectedOrgId
        : (_orgs.isNotEmpty ? '${_orgs.first['id']}' : '00000000-0000-0000-0000-000000000001');
    String priority = 'HIGH';

    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Dispatch SMS via Central Hub'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSearchableDropdown<String>(
                  value: targetOrg,
                  label: 'Organization / Relay Owner',
                  items: _orgs.map((o) => '${o['id']}').toList(),
                  itemLabel: (id) => '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}',
                  onChanged: (v) { if (v != null) setS(() => targetOrg = v); },
                ),
                const SizedBox(height: 12),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Recipient Number (+91...) *', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                AppSearchableDropdown<String>(
                  value: priority,
                  label: 'Priority',
                  items: const ['URGENT', 'HIGH', 'NORMAL', 'LOW'],
                  onChanged: (v) { if (v != null) setS(() => priority = v); },
                ),
                const SizedBox(height: 12),
                TextField(controller: msgCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message Body *', border: OutlineInputBorder())),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (phoneCtrl.text.trim().isEmpty || msgCtrl.text.trim().isEmpty) return;
                try {
                  await ApiService().post('/master/sms-gateway/send-test', {
                    'org_id': targetOrg,
                    'recipient_number': phoneCtrl.text.trim(),
                    'message_body': msgCtrl.text.trim(),
                    'priority': priority,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Enqueue SMS'),
            ),
          ],
        ),
      ),
    );
    if (sent == true) {
      if (mounted) showPlatformToast(context, 'SMS queued in Central Gateway Hub');
      await _load();
    }
  }

  Future<void> _replayWebhook(String id) async {
    try {
      final res = await ApiService().post('/master/sms-gateway/webhooks/$id/replay', {});
      final ok = res['data']?['delivered'] == true;
      if (mounted) showPlatformToast(context, ok ? 'SMS delivery webhook synced' : 'Webhook queued/retrying', isError: !ok);
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final devStats = Map<String, dynamic>.from((_overview['devices'] as Map?) ?? {});
    final simStats = Map<String, dynamic>.from((_overview['sims'] as Map?) ?? {});
    final msgStats = Map<String, dynamic>.from((_overview['messages'] as Map?) ?? {});
    final whStats = Map<String, dynamic>.from((_overview['webhooks'] as Map?) ?? {});
    final whStatuses = ref.watch(platformLookupsProvider).optionsFor('WEBHOOK_OUTBOX_STATUS').map((e) => e.code).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'Central Communications • Multi-SIM Android Relay',
            title: 'SMS Gateway Control Plane',
            subtitle: 'Manage SIM-backed Android SMS terminals across Company HQ, Partners, and Institutes with shared relay pools and signed delivery callbacks.',
            icon: Icons.sms_rounded,
            isLoading: _loading,
            onRefresh: _load,
            actions: [
              SizedBox(
                width: 240,
                child: AppSearchableDropdown<String>(
                  value: _selectedOrgId,
                  label: 'Organization Filter',
                  items: ['all', ..._orgs.map((o) => '${o['id']}')],
                  itemLabel: (id) {
                    if (id == 'all') return 'All Organizations (${_orgs.length})';
                    return '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}';
                  },
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _selectedOrgId = v);
                      _load();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://github.com/naresh-upadhyay/shamiit/releases/tag/shamiit-sms-gateway-android-latest')),
                icon: const Icon(Icons.android_rounded, size: 16),
                label: const Text('Gateway APK'),
              ),
              const SizedBox(width: 8),
              PlatformPageHeader.primaryButton(
                onPressed: _openSendTestSmsDialog,
                icon: Icons.send_rounded,
                label: 'Send Test SMS',
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, c) {
              final w = c.maxWidth >= 900 ? (c.maxWidth - 42) / 4 : (c.maxWidth >= 560 ? (c.maxWidth - 14) / 2 : c.maxWidth);
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Online SMS Gateways', value: '${devStats['online_devices'] ?? 0} / ${devStats['total_devices'] ?? _devices.length}', sublabel: '${devStats['shared_relay_devices'] ?? 0} shared parent relays', icon: Icons.router_rounded, color: cs.primary)),
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Active Send SIMs', value: '${simStats['active_send_sims'] ?? 0} / ${simStats['total_sims'] ?? _sims.length}', sublabel: '${simStats['total_sent'] ?? 0} sent • ${simStats['total_failed'] ?? 0} failed', icon: Icons.sim_card_rounded, color: const Color(0xFF0EA5E9))),
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Delivered SMS', value: '${msgStats['delivered_messages'] ?? 0}', sublabel: '${msgStats['queued_or_active'] ?? 0} queued/active', icon: Icons.mark_chat_read_rounded, color: const Color(0xFF10B981))),
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Delivery Callbacks', value: '${whStats['delivered'] ?? 0}', sublabel: '${whStats['pending_or_failed'] ?? 0} pending / retrying', icon: Icons.webhook_rounded, color: const Color(0xFFF59E0B))),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          PlatformTabBar(
            controller: _tabController,
            onTap: (i) => setState(() => _tabIndex = i),
            tabs: const [
              PlatformTabItem('Devices & Shared Relay', icon: Icons.phonelink_setup_rounded),
              PlatformTabItem('SIM Inventory', icon: Icons.sim_card_rounded),
              PlatformTabItem('SMS Queue & Logs', icon: Icons.sms_outlined),
              PlatformTabItem('Callback Outbox', icon: Icons.webhook_rounded),
            ],
          ),
          const SizedBox(height: 16),
          if (_tabIndex == 0)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Gateway Terminals (${_devices.length})',
                items: _devices,
                itemKey: (d) => '${d['device_id']}',
                mobileCardBuilder: (_, d) => SwitchListTile(
                  title: Text('${d['device_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${d['org_name']} • ${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Shared Relay'),
                  value: d['allow_shared_relay'] == true,
                  onChanged: (v) => _toggleSharedRelay(d, v),
                ),
                onRefresh: _load,
                searchMatcher: (d) => '${d['device_id']} ${d['device_name']} ${d['org_name']} ${d['model']}',
                columns: [
                  CommonGridColumn(
                    label: 'Device',
                    width: 230,
                    cellBuilder: (d) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${d['device_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${d['device_id']} • ${d['model'] ?? 'Android'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization',
                    width: 210,
                    cellBuilder: (d) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${d['org_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${d['org_type']} • ${d['active_sims'] ?? 0} SIM(s)', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Health',
                    width: 150,
                    cellBuilder: (d) => Text(
                      '${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • ${d['battery_level'] ?? 0}%',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: d['is_online'] == true ? const Color(0xFF10B981) : Colors.grey),
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Shared Relay Pool',
                    width: 160,
                    cellBuilder: (d) => Switch(
                      value: d['allow_shared_relay'] == true,
                      onChanged: (v) => _toggleSharedRelay(d, v),
                    ),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 1)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Hardware SIM Inventory (${_sims.length})',
                items: _sims,
                itemKey: (s) => '${s['id']}',
                mobileCardBuilder: (_, s) => ListTile(
                  title: Text('${s['phone_number'] ?? 'Unassigned'} (Slot ${s['sim_slot_index']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${s['org_name']} • Sent ${s['sent_count'] ?? 0} / Fail ${s['failed_count'] ?? 0}'),
                ),
                onRefresh: _load,
                searchMatcher: (s) => '${s['phone_number']} ${s['carrier_name']} ${s['device_name']} ${s['org_name']}',
                columns: [
                  CommonGridColumn(
                    label: 'SIM & Number',
                    width: 210,
                    cellBuilder: (s) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${s['phone_number'] ?? 'Unassigned'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('Slot ${s['sim_slot_index']} • ${s['carrier_name']}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Device & Org',
                    width: 220,
                    cellBuilder: (s) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${s['org_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${s['device_name'] ?? s['device_id']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Usage & Counters',
                    width: 210,
                    cellBuilder: (s) => Text('${s['usage_mode']} • Sent: ${s['sent_count'] ?? 0} / Fail: ${s['failed_count'] ?? 0}', style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 2)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Queue & History (${_messages.length})',
                items: _messages,
                itemKey: (m) => '${m['id']}',
                mobileCardBuilder: (_, m) => ListTile(
                  title: Text('${m['direction']} • ${m['recipient_number']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${m['status']} • ${m['message_body']}'),
                ),
                onRefresh: _load,
                searchMatcher: (m) => '${m['recipient_number']} ${m['message_body']} ${m['org_name']} ${m['source_app']}',
                columns: [
                  CommonGridColumn(
                    label: 'Recipient & Body',
                    width: 280,
                    cellBuilder: (m) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${m['direction']} • ${m['recipient_number']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        Text('${m['message_body']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Source',
                    width: 200,
                    cellBuilder: (m) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${m['org_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${m['source_app'] ?? 'master'} • ${m['segment_count'] ?? 1} seg', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    width: 160,
                    cellBuilder: (m) => Text('${m['status']}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: m['status'] == 'DELIVERED' || m['status'] == 'SENT' ? const Color(0xFF10B981) : const Color(0xFFF59E0B))),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Delivery Webhook Outbox (${_webhooks.length})',
                items: _webhooks,
                itemKey: (w) => '${w['id']}',
                mobileCardBuilder: (_, w) => ListTile(
                  title: Text('${w['event_type']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${w['status']} (${w['attempts']}) • ${w['target_url']}'),
                  trailing: IconButton(icon: const Icon(Icons.replay_rounded), onPressed: () => _replayWebhook('${w['id']}')),
                ),
                onRefresh: _load,
                searchMatcher: (w) => '${w['event_type']} ${w['target_url']} ${w['org_name']} ${w['status']}',
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: whStatuses.isNotEmpty ? whStatuses : const ['PENDING', 'DELIVERED', 'RETRYING', 'DEAD_LETTER'],
                    filterFn: (w, opt) => '${w['status']}'.toUpperCase() == opt.toUpperCase(),
                  ),
                ],
                columns: [
                  CommonGridColumn(
                    label: 'Event & Target',
                    width: 280,
                    cellBuilder: (w) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${w['event_type']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        Text('${w['target_url']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization',
                    width: 180,
                    cellBuilder: (w) => Text('${w['org_name'] ?? w['org_id'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    width: 150,
                    cellBuilder: (w) => Text('${w['status']} (${w['attempts']})', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: w['status'] == 'DELIVERED' ? const Color(0xFF10B981) : const Color(0xFFF59E0B))),
                  ),
                  CommonGridColumn(
                    label: 'Action',
                    width: 120,
                    cellBuilder: (w) => TextButton.icon(
                      onPressed: () => _replayWebhook('${w['id']}'),
                      icon: const Icon(Icons.replay_rounded, size: 16),
                      label: const Text('Replay'),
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
