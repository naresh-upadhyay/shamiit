import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform_providers.dart';

/// Centralized Multi-Org Payment Bridge Hub (`/platform/payment-bridge`).
class PlatformPaymentBridgeScreen extends ConsumerStatefulWidget {
  final String? preselectedOrgId;
  const PlatformPaymentBridgeScreen({super.key, this.preselectedOrgId});

  @override
  ConsumerState<PlatformPaymentBridgeScreen> createState() =>
      _PlatformPaymentBridgeScreenState();
}

class _PlatformPaymentBridgeScreenState
    extends ConsumerState<PlatformPaymentBridgeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _tabIndex = 0;
  bool _loading = true;
  String _selectedOrgId = 'all';

  Map<String, dynamic> _overview = {};
  List<Map<String, dynamic>> _orgs = [];
  List<Map<String, dynamic>> _devices = [];
  List<Map<String, dynamic>> _notifications = [];
  List<Map<String, dynamic>> _intents = [];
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
        ApiService().get('/master/payment-bridge/overview', query: q, useCache: false),
        ApiService().get('/master/payment-bridge/devices', query: q, useCache: false),
        ApiService().get('/master/payment-bridge/notifications', query: q, useCache: false),
        ApiService().get('/master/payment-bridge/intents', query: q, useCache: false),
        ApiService().get('/master/payment-bridge/webhooks', useCache: false),
      ]);
      if (!mounted) return;
      setState(() {
        _orgs = ((results[0]['data']?['items'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _overview = Map<String, dynamic>.from((results[1]['data'] as Map?) ?? {});
        _devices = ((results[2]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _notifications = ((results[3]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _intents = ((results[4]['data'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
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

  Future<void> _openCreateGenericIntentDialog() async {
    final amountCtrl = TextEditingController(text: '500');
    final entityIdCtrl = TextEditingController();
    final payerCtrl = TextEditingController();
    final upiCtrl = TextEditingController(text: 'shamiit@ybl');
    String targetOrg = _selectedOrgId != 'all'
        ? _selectedOrgId
        : (_orgs.isNotEmpty ? '${_orgs.first['id']}' : '00000000-0000-0000-0000-000000000001');
    String entityType = 'partner_invoice';
    Map<String, dynamic>? createdIntent;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Create Generic Payment Intent'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: createdIntent != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: QrImageView(
                            data: '${createdIntent!['upi_uri']}',
                            size: 180,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text('Ref: ${createdIntent!['intent_reference']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('Exact Pay Amount: ₹${((createdIntent!['total_amount_paise'] as num) / 100).toStringAsFixed(2)}', style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: '${createdIntent!['upi_uri']}'));
                            showPlatformToast(ctx, 'UPI payment URI copied');
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Copy UPI Deep Link'),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppSearchableDropdown<String>(
                          value: targetOrg,
                          label: 'Organization',
                          items: _orgs.map((o) => '${o['id']}').toList(),
                          itemLabel: (id) => '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}',
                          onChanged: (v) { if (v != null) setS(() => targetOrg = v); },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: amountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Base Amount (INR) *', border: OutlineInputBorder()),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AppSearchableDropdown<String>(
                                value: entityType,
                                label: 'Entity Type',
                                items: const ['partner_invoice', 'subscription', 'student_fee', 'custom'],
                                onChanged: (v) { if (v != null) setS(() => entityType = v); },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(controller: entityIdCtrl, decoration: const InputDecoration(labelText: 'Invoice / Reference ID', border: OutlineInputBorder())),
                        const SizedBox(height: 12),
                        TextField(controller: payerCtrl, decoration: const InputDecoration(labelText: 'Payer Name', border: OutlineInputBorder())),
                        const SizedBox(height: 12),
                        TextField(controller: upiCtrl, decoration: const InputDecoration(labelText: 'Merchant UPI VPA *', border: OutlineInputBorder())),
                      ],
                    ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            if (createdIntent == null)
              FilledButton(
                onPressed: () async {
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                  if (amt <= 0) return;
                  try {
                    final res = await ApiService().post('/master/payment-bridge/intents', {
                      'org_id': targetOrg,
                      'amount_inr': amt,
                      'entity_type': entityType,
                      'entity_id': entityIdCtrl.text.trim(),
                      'payer_name': payerCtrl.text.trim(),
                      'upi_vpa': upiCtrl.text.trim(),
                    });
                    setS(() => createdIntent = Map<String, dynamic>.from((res['data'] as Map?) ?? {}));
                    _load();
                  } catch (e) {
                    if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                  }
                },
                child: const Text('Generate Intent & QR'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _replayWebhook(String id) async {
    try {
      final res = await ApiService().post('/master/payment-bridge/webhooks/$id/replay', {});
      final ok = res['data']?['delivered'] == true;
      if (mounted) showPlatformToast(context, ok ? 'Settlement webhook delivered' : 'Webhook queued/retrying', isError: !ok);
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final devStats = Map<String, dynamic>.from((_overview['devices'] as Map?) ?? {});
    final notifStats = Map<String, dynamic>.from((_overview['notifications'] as Map?) ?? {});
    final intStats = Map<String, dynamic>.from((_overview['intents'] as Map?) ?? {});
    final whStats = Map<String, dynamic>.from((_overview['webhooks'] as Map?) ?? {});
    final settledInr = ((intStats['settled_paise'] as num? ?? 0) / 100.0).toStringAsFixed(0);
    final whStatuses = ref.watch(platformLookupsProvider).optionsFor('WEBHOOK_OUTBOX_STATUS').map((e) => e.code).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'Central Fintech Hub • Multi-Org UPI Reconciliation',
            title: 'Payment Bridge Control Plane',
            subtitle: 'Monitor Android UPI notification terminals, match intents automatically, generate QR collections, and audit cross-stack settlement webhooks.',
            icon: Icons.qr_code_scanner_rounded,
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
                onPressed: () => launchUrl(Uri.parse('https://github.com/naresh-upadhyay/shamiit/releases/tag/shamiit-payment-bridge-android-latest')),
                icon: const Icon(Icons.android_rounded, size: 16),
                label: const Text('Bridge APK'),
              ),
              const SizedBox(width: 8),
              PlatformPageHeader.primaryButton(
                onPressed: _openCreateGenericIntentDialog,
                icon: Icons.add_card_rounded,
                label: 'New Payment QR',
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
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Online Terminals', value: '${devStats['online_devices'] ?? 0} / ${devStats['total_devices'] ?? _devices.length}', sublabel: '${devStats['permission_ready_devices'] ?? 0} listener-ready', icon: Icons.phonelink_ring_rounded, color: cs.primary)),
                  SizedBox(width: w, child: PlatformKpiCard(label: '24h UPI Notifications', value: '${notifStats['notifications_24h'] ?? 0}', sublabel: '${notifStats['matched_count'] ?? 0} matched • ${notifStats['unmatched_count'] ?? 0} unmatched', icon: Icons.notifications_active_rounded, color: const Color(0xFF0EA5E9))),
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Settled Volume', value: '₹$settledInr', sublabel: '${intStats['settled_intents'] ?? 0} settled • ${intStats['pending_intents'] ?? 0} pending', icon: Icons.currency_rupee_rounded, color: const Color(0xFF10B981))),
                  SizedBox(width: w, child: PlatformKpiCard(label: 'Settlement Webhooks', value: '${whStats['delivered'] ?? 0}', sublabel: '${whStats['pending_or_failed'] ?? 0} queued/failed', icon: Icons.webhook_rounded, color: const Color(0xFFF59E0B))),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          PlatformTabBar(
            controller: _tabController,
            onTap: (i) => setState(() => _tabIndex = i),
            tabs: const [
              PlatformTabItem('Enrolled Terminals', icon: Icons.smartphone_rounded),
              PlatformTabItem('Live Notifications', icon: Icons.receipt_long_rounded),
              PlatformTabItem('Payment Intents & QR', icon: Icons.qr_code_2_rounded),
              PlatformTabItem('Webhook Outbox', icon: Icons.webhook_rounded),
            ],
          ),
          const SizedBox(height: 16),
          if (_tabIndex == 0)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Payment Bridge Terminals (${_devices.length})',
                items: _devices,
                itemKey: (d) => '${d['device_id']}',
                mobileCardBuilder: (_, d) => ListTile(
                  title: Text('${d['device_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${d['org_name']} • ${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Battery ${d['battery_level'] ?? 0}%'),
                ),
                onRefresh: _load,
                searchMatcher: (d) => '${d['device_id']} ${d['device_name']} ${d['org_name']} ${d['model']}',
                columns: [
                  CommonGridColumn(
                    label: 'Terminal',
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
                        Text('${d['org_type']}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Status & Listener',
                    width: 170,
                    cellBuilder: (d) => Text(
                      '${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Listener: ${d['listener_service_running'] == true ? 'ON' : 'OFF'}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: d['is_online'] == true ? const Color(0xFF10B981) : Colors.grey),
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Battery & Access',
                    width: 160,
                    cellBuilder: (d) => Text('${d['battery_level'] ?? 0}% • Access: ${d['notification_access_granted'] == true ? 'OK' : 'Missing'}', style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 1)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'UPI Notification Feed (${_notifications.length})',
                items: _notifications,
                itemKey: (n) => '${n['id']}',
                mobileCardBuilder: (_, n) => ListTile(
                  title: Text('₹${(((n['amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)} • ${n['source_app']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${n['org_name']} • ${n['sender_name'] ?? '-'}\n${n['candidate_match_status']}'),
                ),
                onRefresh: _load,
                searchMatcher: (n) => '${n['sender_name']} ${n['transaction_reference']} ${n['org_name']} ${n['source_app']} ${n['receipt_number']}',
                columns: [
                  CommonGridColumn(
                    label: 'Source & Amount',
                    width: 180,
                    cellBuilder: (n) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('₹${(((n['amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text('${n['source_app']} • ${n['event_type']}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Sender',
                    width: 230,
                    cellBuilder: (n) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${n['org_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${n['sender_name'] ?? n['masked_sender_identifier'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Reference / Receipt',
                    width: 200,
                    cellBuilder: (n) => Text('${n['transaction_reference'] ?? '-'}\n${n['receipt_number'] ?? n['intent_reference'] ?? ''}', style: const TextStyle(fontSize: 11)),
                  ),
                  CommonGridColumn(
                    label: 'Match Status',
                    width: 150,
                    cellBuilder: (n) => Text('${n['candidate_match_status']}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: n['candidate_match_status'] == 'MATCHED_CANDIDATE' ? const Color(0xFF10B981) : const Color(0xFFF59E0B))),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 2)
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Multi-Org Payment Intents (${_intents.length})',
                items: _intents,
                itemKey: (i) => '${i['id']}',
                mobileCardBuilder: (_, i) => ListTile(
                  title: Text('${i['intent_reference']} • ₹${(((i['total_amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${i['org_name']} • ${i['status']}'),
                ),
                onRefresh: _load,
                searchMatcher: (i) => '${i['intent_reference']} ${i['org_name']} ${i['entity_type']} ${i['entity_id']} ${i['payer_name']}',
                columns: [
                  CommonGridColumn(
                    label: 'Reference & App',
                    width: 210,
                    cellBuilder: (i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i['intent_reference']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        Text('${i['source_app'] ?? 'master'} • ${i['entity_type'] ?? 'custom'}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Payer',
                    width: 220,
                    cellBuilder: (i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i['org_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${i['payer_name'] ?? '-'} • ${i['entity_id'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Amount',
                    width: 140,
                    cellBuilder: (i) => Text('₹${(((i['total_amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  CommonGridColumn(
                    label: 'Status / Receipt',
                    width: 170,
                    cellBuilder: (i) => Text('${i['status']}\n${i['receipt_number'] ?? ''}', style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 520,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Payment Settlement Webhook Outbox (${_webhooks.length})',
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
