import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform_providers.dart';

/// Centralized Multi-Org Payment Bridge Hub (`/platform/payment-bridge`).
/// Uses PostgreSQL stored functions (`fn_master_pb_*`, `fn_identity_admin_list_webhook_outbox`)
/// for multi-filter, multi-column dynamic sorting & server pagination across all 4 tabs.
class PlatformPaymentBridgeScreen extends ConsumerStatefulWidget {
  final String? preselectedOrgId;
  final int initialTab;
  const PlatformPaymentBridgeScreen({
    super.key,
    this.preselectedOrgId,
    this.initialTab = 0,
  });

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

  // Tab 0: Terminals
  List<Map<String, dynamic>> _devices = [];
  int _devTotal = 0;
  int _devPage = 0;
  int _devPageSize = 10;
  String _devSearch = '';
  String _devStatusFilter = 'All';
  String _devAccessFilter = 'All';
  String _devSortBy = 'is_online';
  String _devSortDir = 'DESC';

  // Tab 1: Notifications
  List<Map<String, dynamic>> _notifications = [];
  int _notifTotal = 0;
  int _notifPage = 0;
  int _notifPageSize = 10;
  String _notifSearch = '';
  String _notifMatchFilter = 'All';
  String _notifSourceFilter = 'All';
  String _notifSortBy = 'created_at';
  String _notifSortDir = 'DESC';

  // Tab 2: Payment Intents
  List<Map<String, dynamic>> _intents = [];
  int _intentTotal = 0;
  int _intentPage = 0;
  int _intentPageSize = 10;
  String _intentSearch = '';
  String _intentStatusFilter = 'All';
  String _intentEntityFilter = 'All';
  String _intentSourceFilter = 'All';
  String _intentSortBy = 'created_at';
  String _intentSortDir = 'DESC';

  // Tab 3: Payment Webhooks
  List<Map<String, dynamic>> _webhooks = [];
  int _whTotal = 0;
  int _whPage = 0;
  int _whPageSize = 10;
  String _whSearch = '';
  String _whStatusFilter = 'All';
  String _whEventFilter = 'All';
  String _whSortBy = 'created_at';
  String _whSortDir = 'DESC';

  static const _pbTabKeys = [
    'platform.payment_bridge.tab.terminals.view',
    'platform.payment_bridge.tab.notifications.view',
    'platform.payment_bridge.tab.intents.view',
    'platform.payment_bridge.tab.webhooks.view',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewPbTab(int idx) {
    if (idx < 0 || idx >= _pbTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_pbTabKeys[idx]);
  }

  List<int> _visiblePbTabs() => [
        for (int i = 0; i < _pbTabKeys.length; i++)
          if (_canViewPbTab(i)) i,
      ];

  int _resolvePbTab(int preferred) {
    final clamped = preferred.clamp(0, 3);
    if (_canViewPbTab(clamped)) return clamped;
    final visible = _visiblePbTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreatePb =>
      ref.read(platformAuthProvider).canCreateModule('payment_bridge');
  bool get _canUpdatePb =>
      ref.read(platformAuthProvider).canUpdateModule('payment_bridge');

  @override
  void initState() {
    super.initState();
    _tabIndex = _resolvePbTab(widget.initialTab);
    _tabController = TabController(length: 4, vsync: this, initialIndex: _tabIndex);
    if (_tabIndex != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        syncAdminTabUrl('/platform/payment-bridge', _tabIndex);
        final router = GoRouter.maybeOf(context);
        final target = '/platform/payment-bridge?tab=$_tabIndex';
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
        syncAdminTabUrl('/platform/payment-bridge', idx);
        if (mounted) {
          final router = GoRouter.maybeOf(context);
          final target = '/platform/payment-bridge?tab=$idx';
          if (router != null &&
              GoRouterState.of(context).uri.toString() != target) {
            router.go(target);
          }
        }
      }
    });
    _tabSyncSub = listenTabSyncForPath('/platform/payment-bridge', (tab) {
      if (!mounted) return;
      final target = _resolvePbTab(tab);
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
  void didUpdateWidget(covariant PlatformPaymentBridgeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      final target = _resolvePbTab(widget.initialTab);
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
            .get('/master/payment-bridge/overview', query: ovQ, useCache: false),
        _fetchDevices(),
        _fetchNotifications(),
        _fetchIntents(),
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
        _applyNotifications(results[3]);
        _applyIntents(results[4]);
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
      '/master/payment-bridge/devices',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_devStatusFilter != 'All') 'status': _devStatusFilter,
        if (_devAccessFilter != 'All')
          'access_granted': _devAccessFilter.toLowerCase(),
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

  Future<Map<String, dynamic>> _fetchNotifications() {
    return ApiService().get(
      '/master/payment-bridge/notifications',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_notifMatchFilter != 'All') 'match_status': _notifMatchFilter,
        if (_notifSourceFilter != 'All') 'source_app': _notifSourceFilter,
        if (_notifSearch.trim().isNotEmpty) 'search': _notifSearch.trim(),
        'sort_by': _notifSortBy,
        'sort_dir': _notifSortDir,
        'limit': '$_notifPageSize',
        'offset': '${_notifPage * _notifPageSize}',
      },
      useCache: false,
    );
  }

  void _applyNotifications(Map<String, dynamic> res) {
    _notifications = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _notifTotal = (res['total'] as num?)?.toInt() ?? _notifications.length;
  }

  Future<void> _reloadNotifications() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchNotifications();
      if (!mounted) return;
      setState(() {
        _applyNotifications(res);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showPlatformToast(context, e.toString(), isError: true);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchIntents() {
    return ApiService().get(
      '/master/payment-bridge/intents',
      query: {
        if (_selectedOrgId != 'all') 'org_id': _selectedOrgId,
        if (_intentStatusFilter != 'All') 'status': _intentStatusFilter,
        if (_intentEntityFilter != 'All') 'entity_type': _intentEntityFilter,
        if (_intentSourceFilter != 'All') 'source_app': _intentSourceFilter,
        if (_intentSearch.trim().isNotEmpty) 'search': _intentSearch.trim(),
        'sort_by': _intentSortBy,
        'sort_dir': _intentSortDir,
        'limit': '$_intentPageSize',
        'offset': '${_intentPage * _intentPageSize}',
      },
      useCache: false,
    );
  }

  void _applyIntents(Map<String, dynamic> res) {
    _intents = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _intentTotal = (res['total'] as num?)?.toInt() ?? _intents.length;
  }

  Future<void> _reloadIntents() async {
    setState(() => _loading = true);
    try {
      final res = await _fetchIntents();
      if (!mounted) return;
      setState(() {
        _applyIntents(res);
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
      '/master/payment-bridge/webhooks',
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

  Future<void> _openCreateGenericIntentDialog() async {
    final amountCtrl = TextEditingController(text: '500');
    final entityIdCtrl = TextEditingController();
    final payerCtrl = TextEditingController();
    final upiCtrl = TextEditingController(text: 'shamiit@ybl');
    String targetOrg = _selectedOrgId != 'all'
        ? _selectedOrgId
        : (_orgs.isNotEmpty
            ? '${_orgs.first['id']}'
            : '00000000-0000-0000-0000-000000000001');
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
                        Text('Ref: ${createdIntent!['intent_reference']}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                            'Exact Pay Amount: ₹${((createdIntent!['total_amount_paise'] as num) / 100).toStringAsFixed(2)}',
                            style: const TextStyle(
                                color: Color(0xFF10B981),
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(
                                text: '${createdIntent!['upi_uri']}'));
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
                          itemLabel: (id) =>
                              '${_orgs.firstWhere((o) => '${o['id']}' == id, orElse: () => {'name': id})['name']}',
                          onChanged: (v) {
                            if (v != null) setS(() => targetOrg = v);
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: amountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'Base Amount (INR) *',
                                    border: OutlineInputBorder()),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AppSearchableDropdown<String>(
                                value: entityType,
                                label: 'Entity Type',
                                items: (() {
                                  final opts = ref
                                      .read(platformLookupsProvider)
                                      .optionsFor('PB_ENTITY_TYPE')
                                      .map((e) => e.code)
                                      .toList();
                                  return opts.isNotEmpty
                                      ? opts
                                      : const [
                                          'partner_invoice',
                                          'subscription',
                                          'student_fee',
                                          'custom'
                                        ];
                                })(),
                                onChanged: (v) {
                                  if (v != null) setS(() => entityType = v);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                            controller: entityIdCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Invoice / Reference ID',
                                border: OutlineInputBorder())),
                        const SizedBox(height: 12),
                        TextField(
                            controller: payerCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Payer Name',
                                border: OutlineInputBorder())),
                        const SizedBox(height: 12),
                        TextField(
                            controller: upiCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Merchant UPI VPA *',
                                border: OutlineInputBorder())),
                      ],
                    ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close')),
            if (createdIntent == null)
              FilledButton(
                onPressed: () async {
                  final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                  if (amt <= 0) return;
                  try {
                    final res =
                        await ApiService().post('/master/payment-bridge/intents', {
                      'org_id': targetOrg,
                      'amount_inr': amt,
                      'entity_type': entityType,
                      'entity_id': entityIdCtrl.text.trim(),
                      'payer_name': payerCtrl.text.trim(),
                      'upi_vpa': upiCtrl.text.trim(),
                    });
                    setS(() => createdIntent = Map<String, dynamic>.from(
                        (res['data'] as Map?) ?? {}));
                    _load();
                  } catch (e) {
                    if (ctx.mounted)
                      showPlatformToast(ctx, e.toString(), isError: true);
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
      final res = await ApiService()
          .post('/master/payment-bridge/webhooks/$id/replay', {});
      final ok = res['data']?['delivered'] == true;
      if (mounted) {
        showPlatformToast(
            context, ok ? 'Settlement webhook delivered' : 'Webhook queued/retrying',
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
    final notifStats =
        Map<String, dynamic>.from((_overview['notifications'] as Map?) ?? {});
    final intStats =
        Map<String, dynamic>.from((_overview['intents'] as Map?) ?? {});
    final whStats =
        Map<String, dynamic>.from((_overview['webhooks'] as Map?) ?? {});
    final settledInr =
        ((intStats['settled_paise'] as num? ?? 0) / 100.0).toStringAsFixed(0);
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
            eyebrow: 'Central Fintech Hub • Multi-Org UPI Reconciliation',
            title: 'Payment Bridge Control Plane',
            subtitle:
                'Monitor Android UPI notification terminals, match intents automatically, generate QR collections, and audit cross-stack settlement webhooks.',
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
                        _notifPage = 0;
                        _intentPage = 0;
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
                    'https://github.com/naresh-upadhyay/shamiit/releases/tag/shamiit-payment-bridge-android-latest')),
                icon: const Icon(Icons.android_rounded, size: 16),
                label: const Text('Bridge APK'),
              ),
              if (_canCreatePb) ...[
                const SizedBox(width: 8),
                PlatformPageHeader.primaryButton(
                  onPressed: _openCreateGenericIntentDialog,
                  icon: Icons.add_card_rounded,
                  label: 'New Payment QR',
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
                          label: 'Online Terminals',
                          value:
                              '${devStats['online_devices'] ?? 0} / ${devStats['total_devices'] ?? _devTotal}',
                          sublabel:
                              '${devStats['permission_ready_devices'] ?? 0} listener-ready',
                          icon: Icons.phonelink_ring_rounded,
                          color: cs.primary)),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: '24h UPI Notifications',
                          value: '${notifStats['notifications_24h'] ?? 0}',
                          sublabel:
                              '${notifStats['matched_count'] ?? 0} matched • ${notifStats['unmatched_count'] ?? 0} unmatched',
                          icon: Icons.notifications_active_rounded,
                          color: const Color(0xFF0EA5E9))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Settled Volume',
                          value: '₹$settledInr',
                          sublabel:
                              '${intStats['settled_intents'] ?? 0} settled • ${intStats['pending_intents'] ?? 0} pending',
                          icon: Icons.currency_rupee_rounded,
                          color: const Color(0xFF10B981))),
                  SizedBox(
                      width: w,
                      child: PlatformKpiCard(
                          label: 'Settlement Webhooks',
                          value: '${whStats['delivered'] ?? 0}',
                          sublabel:
                              '${whStats['pending_or_failed'] ?? 0} queued/failed',
                          icon: Icons.webhook_rounded,
                          color: const Color(0xFFF59E0B))),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final visibleTabs = _visiblePbTabs();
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
                PlatformTabItem('Enrolled Terminals',
                    icon: Icons.smartphone_rounded),
                PlatformTabItem('Live Notifications',
                    icon: Icons.receipt_long_rounded),
                PlatformTabItem('Payment Intents & QR',
                    icon: Icons.qr_code_2_rounded),
                PlatformTabItem('Webhook Outbox', icon: Icons.webhook_rounded),
              ],
            );
          }),
          const SizedBox(height: 16),
          if (_tabIndex == 0)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Payment Bridge Terminals ($_devTotal)',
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
                    if (label == 'Status') _devStatusFilter = val;
                    if (label == 'Access') _devAccessFilter = val;
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                onResetFilters: () {
                  setState(() {
                    _devSearch = '';
                    _devStatusFilter = 'All';
                    _devAccessFilter = 'All';
                    _devPage = 0;
                  });
                  _reloadDevices();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const ['ONLINE', 'OFFLINE', 'ACTIVE', 'INACTIVE'],
                    filterFn: (d, opt) =>
                        opt == 'ONLINE'
                            ? d['is_online'] == true
                            : (opt == 'OFFLINE'
                                ? d['is_online'] != true
                                : '${d['status']}'.toUpperCase() == opt),
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Access',
                    options: const ['Granted', 'Missing'],
                    filterFn: (d, opt) => opt == 'Granted'
                        ? d['notification_access_granted'] == true
                        : d['notification_access_granted'] != true,
                  ),
                ],
                mobileCardBuilder: (_, d) => ListTile(
                  title: Text('${d['device_name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${d['org_name']} • ${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Battery ${d['battery_level'] ?? 0}%'),
                ),
                onRefresh: _reloadDevices,
                columns: [
                  CommonGridColumn(
                    label: 'Terminal',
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
                        Text('${d['org_type']}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Status & Listener',
                    sortKey: 'is_online',
                    width: 170,
                    cellBuilder: (d) => Text(
                      '${d['is_online'] == true ? 'ONLINE' : 'OFFLINE'} • Listener: ${d['listener_service_running'] == true ? 'ON' : 'OFF'}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: d['is_online'] == true
                              ? const Color(0xFF10B981)
                              : Colors.grey),
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Battery & Access',
                    sortKey: 'battery_level',
                    width: 160,
                    cellBuilder: (d) => Text(
                        '${d['battery_level'] ?? 0}% • Access: ${d['notification_access_granted'] == true ? 'OK' : 'Missing'}',
                        style: const TextStyle(fontSize: 12)),
                  ),
                  CommonGridColumn(
                    label: 'Last Heartbeat',
                    sortKey: 'last_heartbeat_at',
                    width: 130,
                    cellBuilder: (d) => Text(
                        '${d['last_heartbeat_at'] ?? '-'}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 1)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'UPI Notification Feed ($_notifTotal)',
                items: _notifications,
                loading: _loading,
                itemKey: (n) => '${n['id']}',
                totalItemsOverride: _notifTotal,
                currentPageOverride: _notifPage,
                pageSizeOverride: _notifPageSize,
                onPageChanged: (p) {
                  setState(() => _notifPage = p);
                  _reloadNotifications();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _notifPageSize = ps;
                    _notifPage = 0;
                  });
                  _reloadNotifications();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _notifSortBy = sortKey;
                    _notifSortDir = asc ? 'ASC' : 'DESC';
                    _notifPage = 0;
                  });
                  _reloadNotifications();
                },
                searchHint: 'Search sender, UTR, receipt, org...',
                onSearchChanged: (q) {
                  setState(() {
                    _notifSearch = q;
                    _notifPage = 0;
                  });
                  _reloadNotifications();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Match') _notifMatchFilter = val;
                    if (label == 'Source App') _notifSourceFilter = val;
                    _notifPage = 0;
                  });
                  _reloadNotifications();
                },
                onResetFilters: () {
                  setState(() {
                    _notifSearch = '';
                    _notifMatchFilter = 'All';
                    _notifSourceFilter = 'All';
                    _notifPage = 0;
                  });
                  _reloadNotifications();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Match',
                    options: const [
                      'MATCHED_CANDIDATE',
                      'REVIEW_REQUIRED',
                      'UNMATCHED'
                    ],
                    filterFn: (n, opt) =>
                        '${n['candidate_match_status']}'.toUpperCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Source App',
                    options: const ['PhonePe', 'GPay', 'Paytm', 'BHIM'],
                    filterFn: (n, opt) =>
                        '${n['source_app']}'.toLowerCase().contains(opt.toLowerCase()),
                  ),
                ],
                mobileCardBuilder: (_, n) => ListTile(
                  title: Text(
                      '₹${(((n['amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)} • ${n['source_app']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${n['org_name']} • ${n['sender_name'] ?? '-'}\n${n['candidate_match_status']}'),
                ),
                onRefresh: _reloadNotifications,
                columns: [
                  CommonGridColumn(
                    label: 'Source & Amount',
                    sortKey: 'amount_paise',
                    width: 180,
                    cellBuilder: (n) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                            '₹${(((n['amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 13)),
                        Text('${n['source_app']} • ${n['event_type']}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Sender',
                    sortKey: 'org_name',
                    width: 230,
                    cellBuilder: (n) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${n['org_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text(
                            '${n['sender_name'] ?? n['masked_sender_identifier'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Reference / Receipt',
                    sortKey: 'transaction_reference',
                    width: 195,
                    cellBuilder: (n) => Text(
                        '${n['transaction_reference'] ?? '-'}\n${n['receipt_number'] ?? n['intent_reference'] ?? ''}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                  CommonGridColumn(
                    label: 'Match Status',
                    sortKey: 'candidate_match_status',
                    width: 155,
                    cellBuilder: (n) => Text('${n['candidate_match_status']}',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: n['candidate_match_status'] ==
                                    'MATCHED_CANDIDATE'
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))),
                  ),
                  CommonGridColumn(
                    label: 'Received',
                    sortKey: 'created_at',
                    width: 115,
                    cellBuilder: (n) => Text(
                        '${n['created_at'] ?? ''}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            )
          else if (_tabIndex == 2)
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Multi-Org Payment Intents ($_intentTotal)',
                items: _intents,
                loading: _loading,
                itemKey: (i) => '${i['id']}',
                totalItemsOverride: _intentTotal,
                currentPageOverride: _intentPage,
                pageSizeOverride: _intentPageSize,
                onPageChanged: (p) {
                  setState(() => _intentPage = p);
                  _reloadIntents();
                },
                onPageSizeChanged: (ps) {
                  setState(() {
                    _intentPageSize = ps;
                    _intentPage = 0;
                  });
                  _reloadIntents();
                },
                onSortChanged: (colIdx, sortKey, asc) {
                  if (sortKey == null) return;
                  setState(() {
                    _intentSortBy = sortKey;
                    _intentSortDir = asc ? 'ASC' : 'DESC';
                    _intentPage = 0;
                  });
                  _reloadIntents();
                },
                searchHint: 'Search reference, payer, entity ID, org...',
                onSearchChanged: (q) {
                  setState(() {
                    _intentSearch = q;
                    _intentPage = 0;
                  });
                  _reloadIntents();
                },
                onFilterChanged: (label, val) {
                  setState(() {
                    if (label == 'Status') _intentStatusFilter = val;
                    if (label == 'Entity') _intentEntityFilter = val;
                    if (label == 'Source') _intentSourceFilter = val;
                    _intentPage = 0;
                  });
                  _reloadIntents();
                },
                onResetFilters: () {
                  setState(() {
                    _intentSearch = '';
                    _intentStatusFilter = 'All';
                    _intentEntityFilter = 'All';
                    _intentSourceFilter = 'All';
                    _intentPage = 0;
                  });
                  _reloadIntents();
                },
                filters: [
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Status',
                    options: const [
                      'PENDING',
                      'VERIFIED_SUCCESS',
                      'EXPIRED',
                      'FAILED'
                    ],
                    filterFn: (i, opt) =>
                        '${i['status']}'.toUpperCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Entity',
                    options: const [
                      'partner_invoice',
                      'saas_invoice',
                      'student_fee',
                      'subscription',
                      'custom'
                    ],
                    filterFn: (i, opt) =>
                        '${i['entity_type']}'.toLowerCase() == opt,
                  ),
                  CommonGridFilter<Map<String, dynamic>>(
                    label: 'Source',
                    options: const ['master', 'edushamiit'],
                    filterFn: (i, opt) =>
                        '${i['source_app']}'.toLowerCase() == opt,
                  ),
                ],
                mobileCardBuilder: (_, i) => ListTile(
                  title: Text(
                      '${i['intent_reference']} • ₹${(((i['total_amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${i['org_name']} • ${i['status']}'),
                ),
                onRefresh: _reloadIntents,
                columns: [
                  CommonGridColumn(
                    label: 'Reference & App',
                    sortKey: 'intent_reference',
                    width: 210,
                    cellBuilder: (i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i['intent_reference']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12)),
                        Text(
                            '${i['source_app'] ?? 'master'} • ${i['entity_type'] ?? 'custom'}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Organization & Payer',
                    sortKey: 'org_name',
                    width: 220,
                    cellBuilder: (i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i['org_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 12)),
                        Text('${i['payer_name'] ?? '-'} • ${i['entity_id'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  CommonGridColumn(
                    label: 'Amount',
                    sortKey: 'total_amount_paise',
                    width: 130,
                    cellBuilder: (i) => Text(
                        '₹${(((i['total_amount_paise'] as num?) ?? 0) / 100).toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  CommonGridColumn(
                    label: 'Status / Receipt',
                    sortKey: 'status',
                    width: 165,
                    cellBuilder: (i) => Text(
                        '${i['status']}\n${i['receipt_number'] ?? ''}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                  CommonGridColumn(
                    label: 'Created',
                    sortKey: 'created_at',
                    width: 115,
                    cellBuilder: (i) => Text(
                        '${i['created_at'] ?? ''}'.split('T').first,
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 540,
              child: CommonGrid<Map<String, dynamic>>(
                title: 'Payment Settlement Webhook Outbox ($_whTotal)',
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
                  trailing: _canUpdatePb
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
                      'PAYMENT_INTENT_SETTLED',
                      'PAYMENT_RECEIVED',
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
