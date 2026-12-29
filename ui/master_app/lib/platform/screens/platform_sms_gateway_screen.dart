import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform_providers.dart';

/// Centralized Multi-Org SMS Gateway Hub & Shared Relay Monitor (`/platform/sms-gateway`).
/// Uses PostgreSQL stored functions (`fn_master_sms_*`, `fn_identity_admin_list_webhook_outbox`)
/// for multi-filter, dynamic multi-column sorting, and server-side pagination across all 4 tabs.
class PlatformSmsGatewayScreen extends ConsumerStatefulWidget {
  final String? preselectedOrgId;
  final int initialTab;
  const PlatformSmsGatewayScreen({
    super.key,
    this.preselectedOrgId,
    this.initialTab = 0,
  });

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

  // Tab 0: Devices
  List<Map<String, dynamic>> _devices = [];
  int _devTotal = 0;
  int _devPage = 0;
  int _devPageSize = 10;
  String _devSearch = '';
  String _devOnlineFilter = 'All';
  String _devRelayFilter = 'All';
  String _devSortBy = 'is_online';
  String _devSortDir = 'DESC';

  // Tab 1: SIMs
  List<Map<String, dynamic>> _sims = [];
  int _simTotal = 0;
  int _simPage = 0;
  int _simPageSize = 10;
  String _simSearch = '';
  String _simUsageFilter = 'All';
  String _simActiveFilter = 'All';
  String _simSortBy = 'is_active';
  String _simSortDir = 'DESC';

  // Tab 2: Messages
  List<Map<String, dynamic>> _messages = [];
  int _msgTotal = 0;
  int _msgPage = 0;
  int _msgPageSize = 10;
  String _msgSearch = '';
  String _msgStatusFilter = 'All';
  String _msgDirectionFilter = 'All';
  String _msgPriorityFilter = 'All';
  String _msgSortBy = 'created_at';
  String _msgSortDir = 'DESC';

  // Tab 3: Callback Outbox
  List<Map<String, dynamic>> _webhooks = [];
  int _whTotal = 0;
  int _whPage = 0;
  int _whPageSize = 10;
  String _whSearch = '';
  String _whStatusFilter = 'All';
  String _whEventFilter = 'All';
  String _whSortBy = 'created_at';
  String _whSortDir = 'DESC';

  static const _smsTabKeys = [
    'platform.sms_gateway.tab.devices.view',
    'platform.sms_gateway.tab.sims.view',
    'platform.sms_gateway.tab.queue.view',
    'platform.sms_gateway.tab.webhooks.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewSmsTab(int idx) {
    if (idx < 0 || idx >= _smsTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_smsTabKeys[idx]);
  }

  List<int> _visibleSmsTabs() => [
        for (int i = 0; i < _smsTabKeys.length; i++)
          if (_canViewSmsTab(i)) i,
      ];

  int _resolveSmsTab(int preferred) {
    final clamped = preferred.clamp(0, 3);
    if (_canViewSmsTab(clamped)) return clamped;
    final visible = _visibleSmsTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateSms =>
      ref.read(platformAuthProvider).canCreateModule('sms_gateway');
  bool get _canUpdateSms =>
      ref.read(platformAuthProvider).canUpdateModule('sms_gateway');

  @override
  void initState() {
    super.initState();
    _tabIndex = _resolveSmsTab(widget.initialTab);
    _tabController = TabController(length: 4, vsync: this, initialIndex: _tabIndex);
    if (_tabIndex != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl('/platform/sms-gateway', _tabIndex);
        final router = GoRouter.maybeOf(context);
        final target = '/platform/sms-gateway?tab=$_tabIndex';
        if (router != null &&
            GoRouterState.of(context).uri.toString() != target) {
          router.go(target);
        }
      });
    }
    _tabController.addListener(() {
      if (mounted && _tabIndex != _tabController.index) {
        setState(() => _tabIndex = _tabController.index);
      }
      if (!_tabController.indexIsChanging) {
        final idx = _tabController.index;
        syncAdminTabUrl('/platform/sms-gateway', idx);
        if (mounted) {
          final router = GoRouter.maybeOf(context);
          final target = '/platform/sms-gateway?tab=$idx';
          if (router != null &&
              GoRouterState.of(context).uri.toString() != target) {
            router.go(target);
          }
        }
      }
    });
    _tabSyncSub = listenTabSyncForPath('/platform/sms-gateway', (tab) {
      if (!mounted) return;
      final target = _resolveSmsTab(tab);
      if (_tabController.index != target) {
        setState(() => _tabIndex = target);
        _tabController.animateTo(target);
      }
    });
    if (widget.preselectedOrgId != null &&
        widget.preselectedOrgId!.isNotEmpty) {
      _selectedOrgId = widget.preselectedOrgId!;
    }
    _load();
  }

  @override
  void didUpdateWidget(covariant PlatformSmsGatewayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      final target = _resolveSmsTab(widget.initialTab);
      _tabIndex = target;
      if (_tabController.index != target) {
        _tabController.animateTo(target);
      }
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final ovQ = <String, dynamic>{
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId
      };
      final results = await Future.wait([
        ApiService().get('/identity/admin/organizations',
            query: {'limit': '250', 'sort_by': 'name', 'sort_dir': 'ASC'},
            useCache: false),
        ApiService()
            .get('/master/sms-gateway/overview', query: ovQ, useCache: false),
        _fetchDevices(),
        _fetchSims(),
        _fetchMessages(),
        _fetchWebhooks(),
      ]);
      if (!mounted) return;
      setState(() {
        _orgs = ((results[0]['data']?['items'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _overview =
            Map<String, dynamic>.from((results[1]['data'] as Map?) ?? {});
        _applyDevices(results[2]);
        _applySims(results[3]);
        _applyMessages(results[4]);
        _applyWebhooks(results[5]);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchDevices() {
    return ApiService().get(
      '/master/sms-gateway/devices',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_devOnlineFilter != 'All') 'online': _devOnlineFilter.toLowerCase(),
        if (_devRelayFilter != 'All')
          'shared_relay': _devRelayFilter.toLowerCase(),
        if (_devSearch.trim().isNotEmpty) 'search': _devSearch.trim(),
        'sort_by': _devSortBy,
        'sort_dir': _devSortDir,
        'limit': '$_devPageSize',
        'offset': '${_devPage * _devPageSize}',
      },
      useCache: false,
    );
  }

  void _applyDevices(Map<String, dynamic> res) {
    _devices = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _devTotal = (res['total'] as num?)?.toInt() ?? _devices.length;
  }

  Future<void> _reloadDevices() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchDevices();
      if (!mounted) return;
      setState(() {
        _applyDevices(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchSims() {
    return ApiService().get(
      '/master/sms-gateway/sims',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_simUsageFilter != 'All') 'usage_mode': _simUsageFilter,
        if (_simActiveFilter != 'All')
          'is_active': _simActiveFilter.toLowerCase(),
        if (_simSearch.trim().isNotEmpty) 'search': _simSearch.trim(),
        'sort_by': _simSortBy,
        'sort_dir': _simSortDir,
        'limit': '$_simPageSize',
        'offset': '${_simPage * _simPageSize}',
      },
      useCache: false,
    );
  }

  void _applySims(Map<String, dynamic> res) {
    _sims = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _simTotal = (res['total'] as num?)?.toInt() ?? _sims.length;
  }

  Future<void> _reloadSims() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchSims();
      if (!mounted) return;
      setState(() {
        _applySims(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchMessages() {
    return ApiService().get(
      '/master/sms-gateway/messages',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_msgStatusFilter != 'All') 'status': _msgStatusFilter,
        if (_msgDirectionFilter != 'All') 'direction': _msgDirectionFilter,
        if (_msgPriorityFilter != 'All') 'priority': _msgPriorityFilter,
        if (_msgSearch.trim().isNotEmpty) 'search': _msgSearch.trim(),
        'sort_by': _msgSortBy,
        'sort_dir': _msgSortDir,
        'limit': '$_msgPageSize',
        'offset': '${_msgPage * _msgPageSize}',
      },
      useCache: false,
    );
  }

  void _applyMessages(Map<String, dynamic> res) {
    _messages = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _msgTotal = (res['total'] as num?)?.toInt() ?? _messages.length;
  }

  Future<void> _reloadMessages() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchMessages();
      if (!mounted) return;
      setState(() {
        _applyMessages(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchWebhooks() {
    return ApiService().get(
      '/master/sms-gateway/webhooks',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_whStatusFilter != 'All') 'status': _whStatusFilter,
        if (_whEventFilter != 'All') 'event_type': _whEventFilter,
        if (_whSearch.trim().isNotEmpty) 'search': _whSearch.trim(),
        'sort_by': _whSortBy,
        'sort_dir': _whSortDir,
        'limit': '$_whPageSize',
        'offset': '${_whPage * _whPageSize}',
      },
      useCache: false,
    );
  }

  void _applyWebhooks(Map<String, dynamic> res) {
    _webhooks = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _whTotal = (res['total'] as num?)?.toInt() ?? _webhooks.length;
  }

  Future<void> _reloadWebhooks() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchWebhooks();
      if (!mounted) return;
      setState(() {
        _applyWebhooks(res);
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
      if (mounted) {
        showPlatformToast(
            context, 'Updated shared relay pool for ${device['device_name']}');
      }
      await _reloadDevices();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openSendTestSmsDialog() async {
    final phoneCtrl = TextEditingController();
    final msgCtrl = TextEditingController(
        text: 'Test message from SHAMIIT Central SMS Hub.');
    String targetOrg = _selectedOrgId != 'all'
        ? _selectedOrgId
        : (_orgs.isNotEmpty
            ? '${_orgs.first['id']}'
            : '00000000-0000-0000-0000-000000000001');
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
                  itemLabel: (id) =>
                      '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}',
                  onChanged: (v) {
                    if (v != null) setS(() => targetOrg = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Recipient Number (+91...) *',
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                AppSearchableDropdown<String>(
                  value: priority,
                  label: 'Priority',
                  items: (() {
                    final opts = ref
                        .read(platformLookupsProvider)
                        .optionsFor('SMS_PRIORITY')
                        .map((e) => e.code)
                        .toList();
                    return opts.isNotEmpty
                        ? opts
                        : const ['URGENT', 'HIGH', 'NORMAL', 'LOW'];
                  })(),
                  onChanged: (v) {
                    if (v != null) setS(() => priority = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: msgCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Message Body *',
                        border: OutlineInputBorder())),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (phoneCtrl.text.trim().isEmpty ||
                    msgCtrl.text.trim().isEmpty) return;
                try {
                  await ApiService().post('/master/sms-gateway/send-test', {
                    'org_id': targetOrg,
                    'recipient_number': phoneCtrl.text.trim(),
                    'message_body': msgCtrl.text.trim(),
                    'priority': priority,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted)
                    showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Enqueue SMS'),
            ),
          ],
        ),
      ),
    );
    if (sent == true) {
      if (mounted)
        showPlatformToast(context, 'SMS queued in Central Gateway Hub');
      await _load();
    }
  }

  Future<void> _replayWebhook(String id) async {
    try {
      final res =
          await ApiService().post('/master/sms-gateway/webhooks/$id/replay', {});
      final ok = res['data']?['delivered'] == true;
      if (mounted) {
        showPlatformToast(
            context, ok ? 'SMS delivery webhook synced' : 'Webhook queued/retrying',
            isError: !ok);
      }
      await _reloadWebhooks();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final devStats =
        Map<String, dynamic>.from((_overview['devices'] as Map?) ?? {});
    final simStats =
        Map<String, dynamic>.from((_overview['sims'] as Map?) ?? {});
    final msgStats =
        Map<String, dynamic>.from((_overview['messages'] as Map?) ?? {});
    final whStats =
        Map<String, dynamic>.from((_overview['webhooks'] as Map?) ?? {});
    final whStatuses = ref
        .watch(platformLookupsProvider)
        .optionsFor('WEBHOOK_OUTBOX_STATUS')
        .map((e) => e.code)
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'Central Communications • Multi-SIM Android Relay',
            title: 'SMS Gateway Control Plane',
            subtitle:
                'Manage SIM-backed Android SMS terminals across Company HQ, Partners, and Institutes with shared relay pools and signed delivery callbacks.',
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
                    if (id == 'all') {
                      return 'All Organizations (${_orgs.length})';
                    }
                    return '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}';
                  },
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _selectedOrgId = v;
                        _devPage = 0;
                        _simPage = 0;
                        _msgPage = 0;
                        _whPage = 0;
                      });
                      _load();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(
                    'https://github.com/naresh-upadhyay/shamiit/releases/tag/shamiit-sms-gateway-android-latest')),
                icon: const Icon(Icons.android_rounded, size: 16),
                label: const Text('Gateway APK'),
              ),
              if (_canCreateSms) ...[
                const SizedBox(width: 8),
                PlatformPageHeader.primaryButton(
                  onPressed: _openSendTestSmsDialog,
                  icon: Icons.send_rounded,
                  label: 'Send Test SMS',
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, c) {
              final w = c.maxWidth >= 900
                  ? (c.maxWidth - 42) / 4
                  : (c.maxWidth >= 560
                      ? (c.maxWidth - 14) / 2
                      : c.maxWidth);
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Online SMS Gateways',
                          value:
                              '${devStats['online_devices'] ?? 0} / ${devStats['total_devices'] ?? _devTotal}',
                          sublabel:
                              '${devStats['shared_relay_devices'] ?? 0} shared parent relays',
                          icon: Icons.router_rounded,
                          color: cs.primary)),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Active Send SIMs',
                          value:
                              '${simStats['active_send_sims'] ?? 0} / ${simStats['total_sims'] ?? _simTotal}',
                          sublabel:
                              '${simStats['total_sent'] ?? 0} sent • ${simStats['total_failed'] ?? 0} failed',
                          icon: Icons.sim_card_rounded,
                          color: const Color(0xFF0EA5E9))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Delivered SMS',
                          value: '${msgStats['delivered_messages'] ?? 0}',
                          sublabel:
                              '${msgStats['queued_or_active'] ?? 0} queued/active',
                          icon: Icons.mark_chat_read_rounded,
                          color: const Color(0xFF10B981))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Delivery Callbacks',
                          value: '${whStats['delivered'] ?? 0}',
                          sublabel:
                              '${whStats['pending_or_failed'] ?? 0} pending / retrying',
                          icon: Icons.webhook_rounded,
                          color: const Color(0xFFF59E0B))),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final visibleTabs = _visibleSmsTabs();
            if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabIndex)) {
              final fallback = visibleTabs.first;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _tabController.index != fallback) {
                  setState(() => _tabIndex = fallback);
                  _tabController.animateTo(fallback);
                }
              });
            }
            return PlatformTabBar(
              controller: _tabController,
              visibleIndices: visibleTabs,
              onTap: (i) => setState(() => _tabIndex = i),
              tabs: const [
                PlatformTabItem('Devices & Shared Relay',
                    icon: Icons.phonelink_setup_rounded),
                PlatformTabItem('SIM Inventory', icon: Icons.sim_card_rounded),
                PlatformTabItem('SMS Queue & Logs', icon: Icons.sms_outlined),
                PlatformTabItem('Callback Outbox', icon: Icons.webhook_rounded),
              ],
            );
          }),
          const SizedBox(height: 16),
          if (_tabIndex == 0)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Gateway Terminals ($_devTotal)',
                items: _devices,
                loading: _loading,
                itemKey: (d) => '${d['device_id']}',
                totalItemsOverride: _devTotal,
                currentPageOverride: _devPage,
                pageSizeOverride: _devPageSize,
                onPageChanged: (p) {
                  setState(() => _devPage = p);
                  _reloadDevices();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _devPageSize = ps;
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _devSortBy = sortKey;
                    _devSortDir = asc ? 'ASC' : 'DESC';
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                searchHint: 'Search device ID, name, model, org...',
                onSearchChanged: (q) {
                  setState(() {
                    _devSearch = q;
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Online') _devOnlineFilter = val;
                    if (label == 'Shared Relay') _devRelayFilter = val;
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                onResetFilters: () {
                  setState(() {
                    _devSearch = '';
                    _devOnlineFilter = 'All';
                    _devRelayFilter = 'All';
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Online',
                    options: const ['Online', 'Offline'],
                    filterFn: (d, opt) => opt == 'Online'
                        ? d['is_online'] == true
                        : d['is_online'] != true,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Shared Relay',
                    options: const ['Enabled', 'Disabled'],
                    filterFn: (d, opt) => opt == 'Enabled'
                        ? d['allow_shared_relay'] == true
                        : d['allow_shared_relay'] != true,
                  ),
                ],
                mobileCardBuilder: (_, d) => AppGradientSwitchListTile(
                  title: Text('${d['device_name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${d['org_name']} • ${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Shared Relay'),
                  value: d['allow_shared_relay'] == true,
                  onChanged: (v) => _toggleSharedRelay(d, v),
                ),
                onRefresh: _reloadDevices,
                columns: [
                  CommonGridColumn(
                    label: 'Device',
                    sortKey: 'device_name',
                    width: 225,
                    cellBuilder: (d) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${d['device_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                            '${d['device_id']} • ${d['model'] ?? 'Android'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization',
                    sortKey: 'org_name',
                    width: 210,
                    cellBuilder: (d) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${d['org_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${d['org_type']} • ${d['active_sims'] ?? 0} SIM(s)',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Health',
                    sortKey: 'is_online',
                    width: 145,
                    cellBuilder: (d) => Text(
                      '${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • ${d['battery_level'] ?? 0}%',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: d['is_online'] == true
                              ? const Color(0xFF10B981)
                              : Colors.grey),
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Last Heartbeat',
                    sortKey: 'last_heartbeat_at',
                    width: 125,
                    cellBuilder: (d) => Text(
                        '${d['last_heartbeat_at'] ?? '-'}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  CommonGridColumn(
                    label: 'Shared Relay Pool',
                    sortKey: 'allow_shared_relay',
                    width: 145,
                    cellBuilder: (d) => AppGradientSwitch(
                      value: d['allow_shared_relay'] == true,
                      onChanged: (v) => _toggleSharedRelay(d, v),
                    ),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 1)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Hardware SIM Inventory ($_simTotal)',
                items: _sims,
                loading: _loading,
                itemKey: (s) => '${s['id']}',
                totalItemsOverride: _simTotal,
                currentPageOverride: _simPage,
                pageSizeOverride: _simPageSize,
                onPageChanged: (p) {
                  setState(() => _simPage = p);
                  _reloadSims();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _simPageSize = ps;
                    _simPage = 0;
                  });
                  _reloadSims();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _simSortBy = sortKey;
                    _simSortDir = asc ? 'ASC' : 'DESC';
                    _simPage = 0;
                  });
                  _reloadSims();
                },
                searchHint: 'Search phone, carrier, device, org...',
                onSearchChanged: (q) {
                  setState(() {
                    _simSearch = q;
                    _simPage = 0;
                  });
                  _reloadSims();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Usage') _simUsageFilter = val;
                    if (label == 'Status') _simActiveFilter = val;
                    _simPage = 0;
                  });
                  _reloadSims();
                },
                onResetFilters: () {
                  setState(() {
                    _simSearch = '';
                    _simUsageFilter = 'All';
                    _simActiveFilter = 'All';
                    _simPage = 0;
                  });
                  _reloadSims();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Usage',
                    options: const [
                      'SEND_RECEIVE',
                      'SEND_ONLY',
                      'RECEIVE_ONLY'
                    ],
                    filterFn: (s, opt) =>
                        '${s['usage_mode']}'.toUpperCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const ['Active', 'Inactive'],
                    filterFn: (s, opt) => opt == 'Active'
                        ? s['is_active'] == true
                        : s['is_active'] != true,
                  ),
                ],
                mobileCardBuilder: (_, s) => ListTile(
                  title: Text(
                      '${s['phone_number'] ?? 'Unassigned'} (Slot ${s['sim_slot_index']})',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${s['org_name']} • Sent ${s['sent_count'] ?? 0} / Fail ${s['failed_count'] ?? 0}'),
                ),
                onRefresh: _reloadSims,
                columns: [
                  CommonGridColumn(
                    label: 'SIM & Number',
                    sortKey: 'phone_number',
                    width: 210,
                    cellBuilder: (s) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${s['phone_number'] ?? 'Unassigned'}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                            'Slot ${s['sim_slot_index']} • ${s['carrier_name']}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Device & Org',
                    sortKey: 'org_name',
                    width: 220,
                    cellBuilder: (s) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${s['org_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${s['device_name'] ?? s['device_id']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Usage Mode',
                    sortKey: 'usage_mode',
                    width: 140,
                    cellBuilder: (s) => Text('${s['usage_mode']}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'is_active',
                    width: 105,
                    cellBuilder: (s) => PlatformStatusBadge(
                        s['is_active'] == true ? 'active' : 'inactive'),
                  ),
                  CommonGridColumn(
                    label: 'Sent / Fail',
                    sortKey: 'sent_count',
                    width: 140,
                    cellBuilder: (s) => Text(
                        'Sent: ${s['sent_count'] ?? 0} / Fail: ${s['failed_count'] ?? 0}',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 2)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Queue & History ($_msgTotal)',
                items: _messages,
                loading: _loading,
                itemKey: (m) => '${m['id']}',
                totalItemsOverride: _msgTotal,
                currentPageOverride: _msgPage,
                pageSizeOverride: _msgPageSize,
                onPageChanged: (p) {
                  setState(() => _msgPage = p);
                  _reloadMessages();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _msgPageSize = ps;
                    _msgPage = 0;
                  });
                  _reloadMessages();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _msgSortBy = sortKey;
                    _msgSortDir = asc ? 'ASC' : 'DESC';
                    _msgPage = 0;
                  });
                  _reloadMessages();
                },
                searchHint: 'Search number, message, org, source...',
                onSearchChanged: (q) {
                  setState(() {
                    _msgSearch = q;
                    _msgPage = 0;
                  });
                  _reloadMessages();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Status') _msgStatusFilter = val;
                    if (label == 'Direction') _msgDirectionFilter = val;
                    if (label == 'Priority') _msgPriorityFilter = val;
                    _msgPage = 0;
                  });
                  _reloadMessages();
                },
                onResetFilters: () {
                  setState(() {
                    _msgSearch = '';
                    _msgStatusFilter = 'All';
                    _msgDirectionFilter = 'All';
                    _msgPriorityFilter = 'All';
                    _msgPage = 0;
                  });
                  _reloadMessages();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const [
                      'QUEUED',
                      'SCHEDULED',
                      'SENT',
                      'DELIVERED',
                      'FAILED'
                    ],
                    filterFn: (m, opt) =>
                        '${m['status']}'.toUpperCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Direction',
                    options: const ['OUTBOUND', 'INBOUND'],
                    filterFn: (m, opt) =>
                        '${m['direction']}'.toUpperCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Priority',
                    options: const ['URGENT', 'HIGH', 'NORMAL', 'LOW'],
                    filterFn: (m, opt) =>
                        '${m['priority']}'.toUpperCase() == opt,
                  ),
                ],
                mobileCardBuilder: (_, m) => ListTile(
                  title: Text('${m['direction']} • ${m['recipient_number']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${m['status']} • ${m['message_body']}'),
                ),
                onRefresh: _reloadMessages,
                columns: [
                  CommonGridColumn(
                    label: 'Recipient & Body',
                    sortKey: 'recipient_number',
                    width: 270,
                    cellBuilder: (m) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                            '${m['direction']} • ${m['recipient_number']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12)),
                        Text('${m['message_body']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Source',
                    sortKey: 'org_name',
                    width: 195,
                    cellBuilder: (m) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${m['org_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text(
                            '${m['source_app'] ?? 'master'} • ${m['segment_count'] ?? 1} seg',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Priority',
                    sortKey: 'priority',
                    width: 100,
                    cellBuilder: (m) => Text('${m['priority'] ?? 'NORMAL'}',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'status',
                    width: 135,
                    cellBuilder: (m) => Text('${m['status']}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: m['status'] == 'DELIVERED' ||
                                    m['status'] == 'SENT'
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))),
                  ),
                  CommonGridColumn(
                    label: 'Created',
                    sortKey: 'created_at',
                    width: 115,
                    cellBuilder: (m) => Text(
                        '${m['created_at'] ?? ''}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'SMS Delivery Webhook Outbox ($_whTotal)',
                items: _webhooks,
                loading: _loading,
                itemKey: (w) => '${w['id']}',
                totalItemsOverride: _whTotal,
                currentPageOverride: _whPage,
                pageSizeOverride: _whPageSize,
                onPageChanged: (p) {
                  setState(() => _whPage = p);
                  _reloadWebhooks();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _whPageSize = ps;
                    _whPage = 0;
                  });
                  _reloadWebhooks();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _whSortBy = sortKey;
                    _whSortDir = asc ? 'ASC' : 'DESC';
                    _whPage = 0;
                  });
                  _reloadWebhooks();
                },
                searchHint: 'Search event, URL, org...',
                onSearchChanged: (q) {
                  setState(() {
                    _whSearch = q;
                    _whPage = 0;
                  });
                  _reloadWebhooks();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Status') _whStatusFilter = val;
                    if (label == 'Event') _whEventFilter = val;
                    _whPage = 0;
                  });
                  _reloadWebhooks();
                },
                onResetFilters: () {
                  setState(() {
                    _whSearch = '';
                    _whStatusFilter = 'All';
                    _whEventFilter = 'All';
                    _whPage = 0;
                  });
                  _reloadWebhooks();
                },
                mobileCardBuilder: (_, w) => ListTile(
                  title: Text('${w['event_type']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${w['status']} (${w['attempts']}) • ${w['target_url']}'),
                  trailing: _canUpdateSms
                      ? IconButton(
                          icon: const Icon(Icons.replay_rounded),
                          onPressed: () => _replayWebhook('${w['id']}'))
                      : null,
                ),
                onRefresh: _reloadWebhooks,
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: whStatuses.isNotEmpty
                        ? whStatuses
                        : const [
                            'PENDING',
                            'DELIVERED',
                            'RETRYING',
                            'DEAD_LETTER'
                          ],
                    filterFn: (w, opt) =>
                        '${w['status']}'.toUpperCase() == opt.toUpperCase(),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Event',
                    options: const [
                      'SMS_DELIVERED',
                      'SMS_FAILED',
                      'SMS_RECEIVED'
                    ],
                    filterFn: (w, opt) =>
                        '${w['event_type']}'.toUpperCase() == opt,
                  ),
                ],
                columns: [
                  CommonGridColumn(
                    label: 'Event & Target',
                    sortKey: 'event_type',
                    width: 260,
                    cellBuilder: (w) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${w['event_type']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12)),
                        Text('${w['target_url']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization',
                    sortKey: 'org_name',
                    width: 170,
                    cellBuilder: (w) => Text(
                        '${w['org_name'] ?? w['org_id'] ?? '-'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
                  CommonGridColumn(
                    label: 'Status',
                    sortKey: 'status',
                    width: 140,
                    cellBuilder: (w) => Text('${w['status']} (${w['attempts']})',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: w['status'] == 'DELIVERED'
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))),
                  ),
                  CommonGridColumn(
                    label: 'Created',
                    sortKey: 'created_at',
                    width: 115,
                    cellBuilder: (w) => Text(
                        '${w['created_at'] ?? ''}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  CommonGridColumn(
                    label: 'Action',
                    width: 115,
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
