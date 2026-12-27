import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:shamiit_core/utils/js_helper.dart';



import '../platform_providers.dart';
import 'platform_compliance_dialogs.dart';
import 'platform_institute_detail_dialogs.dart';

class PlatformSubscriptionsScreen extends ConsumerStatefulWidget {
  final int initialTab;
  final String? initialInstituteId;
  final String? initialPlanCode;
  final String? initialPlansView;
  final int? initialBillingSubView;
  final String? initialInvoiceId;
  const PlatformSubscriptionsScreen({
    super.key,
    this.initialTab = 1,
    this.initialInstituteId,
    this.initialPlanCode,
    this.initialPlansView,
    this.initialBillingSubView,
    this.initialInvoiceId,
  });

  @override
  ConsumerState<PlatformSubscriptionsScreen> createState() =>
      _PlatformSubscriptionsScreenState();
}

class _PlatformSubscriptionsScreenState
    extends ConsumerState<PlatformSubscriptionsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _subKpis = {};
  Map<String, dynamic> _billKpis = {};
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _subs = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _featuresCatalog = [];

  // Interactive UI controls
  String _planCatalogFilter = 'all'; // all | erp | mail
  bool _showYearlyPricing = true;
  String _plansViewMode = 'grid'; // grid | cards | matrix
  int _billingSubView = 0; // 0: Invoices, 1: Payments & Webhooks
  String? _instituteFilterId;
  String? _planFilterCode;
  String _subSearch = '';
  String _subStatusFilter = 'All';
  String _subCycleFilter = 'All';
  String _subSortBy = 'current_period_end';
  String _subSortDir = 'ASC';
  String _invSortBy = 'created_at';
  String _invSortDir = 'DESC';
  String _paySortBy = 'created_at';
  String _paySortDir = 'DESC';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this, initialIndex: widget.initialTab.clamp(0, 2));
    _instituteFilterId = widget.initialInstituteId;
    _planFilterCode = widget.initialPlanCode;
    if (widget.initialPlansView != null && const {'grid', 'cards', 'matrix'}.contains(widget.initialPlansView)) {
      _plansViewMode = widget.initialPlansView!;
    }
    if (widget.initialBillingSubView != null) {
      _billingSubView = widget.initialBillingSubView!.clamp(0, 1);
    }
    _load();
  }

  @override
  void didUpdateWidget(PlatformSubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabCtrl.animateTo(widget.initialTab.clamp(0, 2));
    }
    if (oldWidget.initialInstituteId != widget.initialInstituteId ||
        oldWidget.initialPlanCode != widget.initialPlanCode ||
        oldWidget.initialPlansView != widget.initialPlansView ||
        oldWidget.initialBillingSubView != widget.initialBillingSubView) {
      setState(() {
        _instituteFilterId = widget.initialInstituteId;
        _planFilterCode = widget.initialPlanCode;
        if (widget.initialPlansView != null && const {'grid', 'cards', 'matrix'}.contains(widget.initialPlansView)) {
          _plansViewMode = widget.initialPlansView!;
        }
        if (widget.initialBillingSubView != null) {
          _billingSubView = widget.initialBillingSubView!.clamp(0, 1);
        }
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    return (raw as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final subRes = await ApiService().get(
        '/platform/subscriptions',
        query: {
          if (_subSearch.trim().isNotEmpty) 'search': _subSearch.trim(),
          if (_subStatusFilter != 'All') 'status': _subStatusFilter,
          if ((_planFilterCode ?? '').trim().isNotEmpty) 'plan_code': _planFilterCode!.trim(),
          if (_subCycleFilter != 'All') 'cycle': _subCycleFilter,
          'sort_by': _subSortBy,
          'sort_dir': _subSortDir,
        },
        useCache: false,
      );
      final billRes = await ApiService().get(
        '/platform/billing',
        query: {
          'inv_sort_by': _invSortBy,
          'inv_sort_dir': _invSortDir,
          'pay_sort_by': _paySortBy,
          'pay_sort_dir': _paySortDir,
        },
        useCache: false,
      );
      setState(() {
        _subKpis = Map<String, dynamic>.from(subRes['data']?['kpis'] as Map? ?? {});
        _subs = _mapList(subRes['data']?['subscriptions']);
        _plans = _mapList(subRes['data']?['plans']);
        _featuresCatalog = _mapList(subRes['data']?['features_catalog']);
        _billKpis = Map<String, dynamic>.from(billRes['data']?['kpis'] as Map? ?? {});
        _invoices = _mapList(billRes['data']?['invoices']);
        _payments = _mapList(billRes['data']?['payments']);
        _loading = false;
      });
      final invId = widget.initialInvoiceId?.trim() ?? '';
      if (mounted && invId.isNotEmpty) {
        final match = _invoices.where((i) => '${i['id']}' == invId).firstOrNull;
        if (match != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('Invoice ${match['invoice_number'] ?? ''}', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Institute: ${match['institute_name'] ?? '-'}'),
                    Text('Plan: ${match['plan_name'] ?? '-'} (${match['billing_cycle'] ?? ''})'),
                    Text('Amount: ₹${match['total_amount'] ?? 0}'),
                    Text('Status: ${(match['status'] ?? 'pending').toString().toUpperCase()}'),
                    Text('Due Date: ${match['due_date'] ?? '-'}'),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
                ],
              ),
            );
          });
        }
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _exportBillingCsv() async {
    try {
      final buf = StringBuffer();
      buf.writeln('Invoice #,Institute,Plan,Cycle,Subtotal INR,GST Tax INR,Total INR,Status,Due Date,Paid At');
      for (final inv in _invoices) {
        if (_instituteFilterId != null && '${inv['institute_id']}' != _instituteFilterId) continue;
        buf.writeln('"${inv['invoice_number']}","${inv['institute_name']}","${inv['plan_name'] ?? '-'}","${inv['billing_cycle']}",${inv['subtotal'] ?? 0},${inv['tax_amount'] ?? 0},${inv['total_amount'] ?? 0},"${inv['status']}","${inv['due_date'] ?? ''}","${inv['paid_at'] ?? ''}"');
      }
      downloadFile(buf.toString(), 'shamiit_billing_ledger.csv');
      if (mounted) showPlatformToast(context, 'Billing ledger exported.');
    } catch (e) {
      if (mounted) showPlatformToast(context, 'Export failed: $e', isError: true);
    }
  }

  Future<void> _openPlanDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final codeCtrl = TextEditingController(text: '${existing?['code'] ?? ''}');
    final descCtrl = TextEditingController(text: '${existing?['description'] ?? ''}');
    final offerCtrl = TextEditingController(text: '${existing?['offer_text'] ?? ''}');
    final moCtrl = TextEditingController(text: '${existing?['price_per_month'] ?? 999}');
    final yrCtrl = TextEditingController(text: '${existing?['price_per_year'] ?? 9999}');
    final stuCtrl = TextEditingController(text: '${existing?['max_students'] ?? 500}');
    final teaCtrl = TextEditingController(text: '${existing?['max_teachers'] ?? 50}');
    final stoCtrl = TextEditingController(text: '${existing?['max_storage_mb'] ?? 5120}');
    final graceCtrl = TextEditingController(text: '${existing?['grace_period_days'] ?? 7}');
    final trialCtrl = TextEditingController(text: '${existing?['trial_days'] ?? 14}');
    String planType = '${existing?['plan_type'] ?? 'erp'}';

    final enabledFeatures = <String>{
      for (final pf in (existing?['plan_features'] as List<dynamic>? ?? []))
        if (pf['is_enabled'] == true) pf['feature_key'].toString()
    };
    if (!isEdit) {
      for (final f in _featuresCatalog) {
        enabledFeatures.add(f['feature_key'].toString());
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 580),
          title: Text(isEdit ? 'Edit Plan • ${existing['name']}' : 'Create SaaS Subscription Plan', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final narrow = constraints.maxWidth < 460;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (narrow) ...[
                          TextField(controller: nameCtrl, decoration: complianceInputDecoration(ctx, 'Plan Name *')),
                          const SizedBox(height: 10),
                          TextField(controller: codeCtrl, enabled: !isEdit, decoration: complianceInputDecoration(ctx, 'Slug Code *')),
                          const SizedBox(height: 10),
                          AppSearchableDropdown<String>(
                            label: 'Type',
                            value: planType,
                            items: SystemLookupService.instance.cachedCodes(
                              'PLAN_TYPE',
                              platformMode: true,
                              fallback: const ['erp', 'mail'],
                            ),
                            itemLabel: (v) => v.toUpperCase(),
                            compact: false,
                            pinAllOption: false,
                            onChanged: (v) => setS(() => planType = v ?? planType),
                          ),
                        ] else
                          Row(children: [
                            Expanded(child: TextField(controller: nameCtrl, decoration: complianceInputDecoration(ctx, 'Plan Name *'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: codeCtrl, enabled: !isEdit, decoration: complianceInputDecoration(ctx, 'Slug Code *'))),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 130,
                              child: AppSearchableDropdown<String>(
                                label: 'Type',
                                value: planType,
                                items: SystemLookupService.instance.cachedCodes(
                                  'PLAN_TYPE',
                                  platformMode: true,
                                  fallback: const ['erp', 'mail'],
                                ),
                                itemLabel: (v) => v.toUpperCase(),
                                compact: false,
                                pinAllOption: false,
                                onChanged: (v) => setS(() => planType = v ?? planType),
                              ),
                            ),
                          ]),
                        const SizedBox(height: 10),
                        if (narrow) ...[
                          TextField(controller: descCtrl, decoration: complianceInputDecoration(ctx, 'Value Proposition Description')),
                          const SizedBox(height: 10),
                          TextField(controller: offerCtrl, decoration: complianceInputDecoration(ctx, 'Offer Ribbon (e.g. Save 17%)')),
                        ] else
                          Row(children: [
                            Expanded(flex: 2, child: TextField(controller: descCtrl, decoration: complianceInputDecoration(ctx, 'Value Proposition Description'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: offerCtrl, decoration: complianceInputDecoration(ctx, 'Offer Ribbon (e.g. Save 17%)'))),
                          ]),
                        const SizedBox(height: 10),
                        if (narrow) ...[
                          Row(children: [
                            Expanded(child: TextField(controller: moCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Monthly INR *'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: yrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Yearly INR *'))),
                          ]),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(child: TextField(controller: trialCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Trial Days'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: graceCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Grace Days'))),
                          ]),
                        ] else
                          Row(children: [
                            Expanded(child: TextField(controller: moCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Monthly INR *'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: yrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Yearly INR *'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: trialCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Trial Days'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: graceCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Grace Days'))),
                          ]),
                        const SizedBox(height: 10),
                        if (narrow) ...[
                          TextField(controller: stuCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max End-User Seats')),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(child: TextField(controller: teaCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Staff / Admins'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: stoCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Storage MB'))),
                          ]),
                        ] else
                          Row(children: [
                            Expanded(child: TextField(controller: stuCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max End-User Seats'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: teaCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Staff / Admins'))),
                            const SizedBox(width: 10),
                            Expanded(child: TextField(controller: stoCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Storage MB'))),
                          ]),
                        const SizedBox(height: 12),
                        Text('Included Platform Modules & Entitlements', style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 12.5)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _featuresCatalog.where((f) => f['value_type'] == 'boolean').map((f) {
                            final fk = f['feature_key'].toString();
                            return FilterChip(
                              label: Text('${f['feature_name']}', style: GoogleFonts.dmSans(fontSize: 11.5)),
                              selected: enabledFeatures.contains(fk),
                              onSelected: (v) => setS(() => v ? enabledFeatures.add(fk) : enabledFeatures.remove(fk)),
                            );
                          }).toList(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton.icon(
              onPressed: () async {
                try {
                  final maxStu = int.tryParse(stuCtrl.text) ?? 500;
                  final maxTea = int.tryParse(teaCtrl.text) ?? 50;
                  final maxSto = int.tryParse(stoCtrl.text) ?? 5120;
                  final pfList = [
                    for (final f in _featuresCatalog)
                      {
                        'feature_key': f['feature_key'],
                        'is_enabled': f['value_type'] == 'limit' ? true : enabledFeatures.contains(f['feature_key']),
                        'limit_value': f['feature_key'] == 'limit.max_students'
                            ? maxStu
                            : (f['feature_key'] == 'limit.max_teachers'
                                ? maxTea
                                : (f['feature_key'] == 'limit.max_storage_mb' ? maxSto : null)),
                      }
                  ];
                  await ApiService().post('/platform/subscriptions/plans', {
                    if (isEdit) 'plan_id': existing['id'],
                    'name': nameCtrl.text.trim(),
                    'code': codeCtrl.text.trim(),
                    'plan_type': planType,
                    'description': descCtrl.text.trim(),
                    'offer_text': offerCtrl.text.trim().isEmpty ? null : offerCtrl.text.trim(),
                    'price_per_month': double.tryParse(moCtrl.text) ?? 0,
                    'price_per_year': double.tryParse(yrCtrl.text) ?? 0,
                    'trial_days': int.tryParse(trialCtrl.text) ?? 14,
                    'grace_period_days': int.tryParse(graceCtrl.text) ?? 7,
                    'max_students': maxStu,
                    'max_teachers': maxTea,
                    'max_users': maxStu + maxTea + 100,
                    'max_storage_mb': maxSto,
                    'is_active': existing?['is_active'] != false,
                    'features': enabledFeatures.toList(),
                    'plan_features': pfList,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              icon: const Icon(Icons.save_rounded, size: 17),
              label: const Text('Save Plan'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted) showPlatformToast(context, 'Subscription plan saved.');
      _load();
    }
  }

  Future<void> _clonePlan(Map<String, dynamic> p) async {
    try {
      await ApiService().post('/platform/subscriptions/plans/${p['id']}/clone', {});
      if (mounted) showPlatformToast(context, 'Cloned plan "${p['name']}".');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _togglePlanStatus(Map<String, dynamic> p) async {
    final next = p['is_active'] != true;
    try {
      await ApiService().patch('/platform/subscriptions/plans/${p['id']}/status', {'is_active': next});
      if (mounted) showPlatformToast(context, next ? 'Plan activated.' : 'Plan paused/archived.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deletePlan(Map<String, dynamic> p) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Plan "${p['name']}"?',
      message: 'Unused subscription plans can be permanently deleted.',
      confirmLabel: 'Delete Plan',
    );
    if (!ok) return;
    try {
      await ApiService().delete('/platform/subscriptions/plans/${p['id']}');
      if (mounted) showPlatformToast(context, 'Plan deleted.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _transitionSub(Map<String, dynamic> sub) async {
    final saved = await showChangeSubscriptionPlanDialog(
      context,
      instituteId: '${sub['institute_id']}',
      currentPlanCode: '${sub['plan_code'] ?? 'premium'}',
      currentCycle: '${sub['billing_cycle'] ?? 'yearly'}',
    );
    if (saved) {
      if (mounted) showPlatformToast(context, 'Subscription updated.');
      await _load();
    }
  }

  Future<void> _openCreateInvoiceDialog({String? preselectedInstituteId}) async {
    if (_subs.isEmpty) return;
    String instituteId = preselectedInstituteId ?? _instituteFilterId ?? _subs.first['institute_id'].toString();
    if (!_subs.any((s) => '${s['institute_id']}' == instituteId)) {
      instituteId = _subs.first['institute_id'].toString();
    }
    final sub = _subs.firstWhere((s) => '${s['institute_id']}' == instituteId);
    final ok = await showIssueInstituteInvoiceDialog(
      context,
      instituteId: instituteId,
      instituteName: '${sub['institute_name']}',
      planId: sub['plan_id']?.toString(),
    );
    if (ok) {
      if (mounted) showPlatformToast(context, 'Invoice issued with GST tax calculation.');
      await _load();
    }
  }

  Future<void> _recordManualPayment(Map<String, dynamic> inv) async {
    final refCtrl = TextEditingController();
    final gwLookup = ref.read(platformLookupsProvider).optionsFor('PAYMENT_GATEWAY');
    final gwItems = gwLookup.isNotEmpty
        ? gwLookup.map((e) => e.code).toList()
        : ['bank_transfer', 'upi', 'razorpay', 'manual'];
    String gateway = gwItems.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(),
          title: Text('Record Payment • ${inv['invoice_number']}', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSearchableDropdown<String>(
                    label: 'Payment Channel',
                    value: gateway,
                    items: gwItems,
                    itemLabel: (g) => g.replaceAll('_', ' ').toUpperCase(),
                    compact: false,
                    pinAllOption: false,
                    onChanged: (v) => setS(() => gateway = v ?? gateway),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: refCtrl,
                    decoration: complianceInputDecoration(ctx, 'UTR / Bank Reference / Razorpay ID *'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (refCtrl.text.trim().isEmpty) return;
                try {
                  await ApiService().post('/platform/billing/payments/manual', {
                    'institute_id': inv['institute_id'],
                    'invoice_id': inv['id'],
                    'gateway': gateway,
                    'reference_id': refCtrl.text.trim(),
                    'amount': double.tryParse('${inv['total_amount']}') ?? 0,
                    'status': 'captured',
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Mark Paid'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      if (mounted) showPlatformToast(context, 'Payment recorded & subscription renewed.');
      await _load();
    }
  }

  Future<void> _showSmartCollectBankDialog(Map<String, dynamic> inv) async {
    try {
      final res = await ApiService().post('/platform/billing/razorpay/create-virtual-account', {
        'institute_id': '${inv['institute_id']}',
        'invoice_id': '${inv['id']}',
        'billing_cycle': '${inv['billing_cycle'] ?? 'monthly'}',
      });
      final va = (res['data'] as Map<String, dynamic>?) ?? {};
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Smart Collect (RTGS/NEFT/IMPS) • ${inv['invoice_number'] ?? ''}'),
          content: SizedBox(
            width: 440,
            child: SelectableText(
              'Account Number: ${va['account_number'] ?? '-'}\n'
              'IFSC Code: ${va['ifsc'] ?? '-'}\n'
              'Bank Name: ${va['bank_name'] ?? '-'}\n'
              'Beneficiary: ${va['beneficiary_name'] ?? '-'}\n'
              'Amount Expected: ${formatInr(inv['total_amount'] as num?)}\n'
              '${'${va['vpa'] ?? ''}'.isNotEmpty ? 'Virtual UPI ID: ${va['vpa']}\n' : ''}\n'
              'Transfer via RTGS, NEFT, or IMPS for lowest settlement fees. Invoice marks Paid automatically via Razorpay webhook.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                _load();
              },
              child: const Text('Refresh Invoice Status'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _payOnlineWithGateway(
    Map<String, dynamic> inv, {
    String? preferredProvider,
  }) async {
    try {
      String selectedProvider = preferredProvider ?? 'AUTO';
      try {
        final gwInfoRes = await ApiService().get('/platform/billing/gateway-config', useCache: false);
        final gwInfo = (gwInfoRes['data'] as Map?)?.cast<String, dynamic>() ?? {};
        final ordered = (gwInfo['ordered_gateways'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .where((g) => g['enabled'] == true && g['configured'] == true)
            .toList();
        if (ordered.length > 1 && preferredProvider == null && mounted) {
          final picked = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text(
                'Choose Payment Gateway for ${inv['invoice_number']}',
                style: GoogleFonts.outfit(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.of(ctx).pop('AUTO'),
                  child: ListTile(
                    leading: const Icon(Icons.auto_awesome_rounded),
                    title: Text('Auto Priority #1 (${gwInfo['active_primary'] ?? 'RAZORPAY'})'),
                    subtitle: const Text('Uses configured platform priority with automatic failover'),
                  ),
                ),
                ...ordered.map(
                  (g) => SimpleDialogOption(
                    onPressed: () => Navigator.of(ctx).pop('${g['provider']}'),
                    child: ListTile(
                      leading: Icon(
                        '${g['provider']}' == 'ZOHO_PAYMENTS'
                            ? Icons.payments_rounded
                            : Icons.credit_score_rounded,
                      ),
                      title: Text('${g['label'] ?? g['provider']}'),
                      subtitle: Text('Priority #${g['priority']} • ${g['mode']}'),
                    ),
                  ),
                ),
              ],
            ),
          );
          if (picked == null) return;
          selectedProvider = picked;
        }
      } catch (_) {}

      final orderRes = await ApiService().post('/platform/billing/checkout/create-session', {
        'institute_id': '${inv['institute_id']}',
        'invoice_id': '${inv['id']}',
        'billing_cycle': '${inv['billing_cycle'] ?? 'monthly'}',
        'preferred_provider': selectedProvider,
      });
      final order = (orderRes['data'] as Map<String, dynamic>?) ?? {};
      final provider = '${order['provider'] ?? 'RAZORPAY'}'.toUpperCase();
      final prefill = (order['prefill'] as Map?) ?? {};
      final companyName = ref.read(systemConfigProvider)?.companyName ??
          'Shami Innovation & Technologies LLP';
      final desc = 'Invoice ${inv['invoice_number']} • ${inv['institute_name'] ?? ''}';

      if (provider == 'ZOHO_PAYMENTS') {
        final accountId = '${order['account_id'] ?? ''}'.trim();
        final apiKey = '${order['api_key'] ?? ''}'.trim();
        final sessionId = '${order['payments_session_id'] ?? ''}'.trim();
        if (accountId.isEmpty || apiKey.isEmpty || sessionId.isEmpty) {
          if (mounted) {
            showPlatformToast(context, 'Unable to initialize Zoho Payments session. Check Vault keys.', isError: true);
          }
          return;
        }
        final gwRes = await openZohoPaymentsCheckout(
          accountId: accountId,
          apiKey: apiKey,
          paymentsSessionId: sessionId,
          amount: '${order['amount'] ?? inv['total_amount'] ?? '0'}',
          currency: '${order['currency'] ?? 'INR'}',
          businessName: companyName,
          description: desc,
          domain: '${order['domain'] ?? 'IN'}',
          isSandbox: order['is_sandbox'] == true,
          prefillName: prefill['name']?.toString(),
          prefillEmail: prefill['email']?.toString(),
        );
        if (gwRes['status'] != 'success') {
          final msg = (gwRes['error'] ?? 'Zoho Payments checkout cancelled').toString();
          if (mounted) showPlatformToast(context, msg, isError: gwRes['status'] == 'failed');
          return;
        }
        await ApiService().post('/platform/billing/checkout/verify-payment', {
          'gateway_provider': 'ZOHO_PAYMENTS',
          'institute_id': '${inv['institute_id']}',
          'invoice_id': '${inv['id']}',
          'payments_session_id': gwRes['payments_session_id'] ?? sessionId,
          'gateway_payment_id': gwRes['payment_id'],
          'gateway_signature': gwRes['signature'],
          'billing_cycle': '${inv['billing_cycle'] ?? 'monthly'}',
          'amount': inv['total_amount'],
        });
        if (mounted) {
          showPlatformToast(context, 'Payment verified & invoice ${inv['invoice_number']} settled via Zoho Payments!');
        }
        await _load();
        return;
      }

      final keyId = '${order['key_id'] ?? ''}'.trim();
      final orderId = '${order['order_id'] ?? ''}'.trim();
      final amountPaise = (order['amount_paise'] as num?)?.toInt() ?? 0;
      if (keyId.isEmpty || orderId.isEmpty || amountPaise <= 0) {
        if (mounted) {
          showPlatformToast(context, 'Unable to initialize Razorpay order. Check Vault keys.', isError: true);
        }
        return;
      }

      final gwRes = await openRazorpayCheckout(
        keyId: keyId,
        orderId: orderId,
        amountPaise: amountPaise,
        currency: '${order['currency'] ?? 'INR'}',
        companyName: companyName,
        description: desc,
        prefillName: prefill['name']?.toString(),
        prefillEmail: prefill['email']?.toString(),
      );

      if (gwRes['status'] != 'success') {
        final msg = (gwRes['error'] ?? 'Razorpay checkout cancelled').toString();
        if (mounted) showPlatformToast(context, msg, isError: gwRes['status'] == 'failed');
        return;
      }

      await ApiService().post('/platform/billing/checkout/verify-payment', {
        'gateway_provider': 'RAZORPAY',
        'institute_id': '${inv['institute_id']}',
        'invoice_id': '${inv['id']}',
        'gateway_order_id': gwRes['razorpay_order_id'],
        'gateway_payment_id': gwRes['razorpay_payment_id'],
        'gateway_signature': gwRes['razorpay_signature'],
        'billing_cycle': '${inv['billing_cycle'] ?? 'monthly'}',
        'amount': inv['total_amount'],
      });
      if (mounted) {
        showPlatformToast(context, 'Payment verified & invoice ${inv['invoice_number']} settled via Razorpay!');
      }
      await _load();
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      if (msg.toLowerCase().contains('not configured') || msg.contains('503')) {
        final fallback = await showPlatformConfirmDialog(
          context,
          title: 'Payment Gateway Vault Keys Needed',
          message: 'Configure Razorpay or Zoho Payments keys in Platform Config → Providers / Vault Secrets. Record an offline/UTR payment instead?',
          confirmLabel: 'Record Offline Payment',
        );
        if (fallback && mounted) {
          await _recordManualPayment(inv);
        }
      } else {
        showPlatformToast(context, msg, isError: true);
      }
    }
  }

  Future<void> _sendDunningReminder(Map<String, dynamic> inv) async {
    try {
      await ApiService().post('/platform/billing/invoices/${inv['id']}/remind', {});
      if (mounted) showPlatformToast(context, 'Payment dunning notice dispatched to ${inv['institute_name']}.');
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _refundInvoice(Map<String, dynamic> inv) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Refund Invoice ${inv['invoice_number'] ?? ''}'),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: reasonCtrl,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Mandatory Refund Reason *',
              hintText: 'State reason for refund / credit adjustment...',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () {
              if (reasonCtrl.text.trim().isNotEmpty) Navigator.pop(ctx, reasonCtrl.text.trim());
            },
            child: const Text('Confirm Refund'),
          ),
        ],
      ),
    );
    if (reason == null || reason.isEmpty) return;
    try {
      await ApiService().patch('/platform/billing/invoices/${inv['id']}/status', {
        'status': 'refunded',
        'notes': reason,
      });
      if (mounted) showPlatformToast(context, 'Invoice ${inv['invoice_number']} marked refunded.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _setInvoiceStatus(Map<String, dynamic> inv, String status) async {
    try {
      await ApiService().patch('/platform/billing/invoices/${inv['id']}/status', {'status': status});
      if (mounted) showPlatformToast(context, 'Invoice ${inv['invoice_number']} marked $status.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteInvoice(Map<String, dynamic> inv) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Invoice ${inv['invoice_number']}?',
      message: 'Permanently remove this invoice from billing history?',
      confirmLabel: 'Delete Invoice',
      confirmColor: const Color(0xFFEF4444),
    );
    if (!ok) return;
    try {
      await ApiService().delete('/platform/billing/invoices/${inv['id']}');
      if (mounted) showPlatformToast(context, 'Invoice deleted.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkPlansAction(List<Map<String, dynamic>> selected, String action) async {
    if (selected.isEmpty) return;
    if (action == 'delete') {
      final ok = await showPlatformConfirmDialog(
        context,
        title: 'Delete ${selected.length} Plan(s)?',
        message: 'Only unused plans without active partner subscriptions can be deleted.',
        confirmLabel: 'Delete Plans',
        confirmColor: const Color(0xFFEF4444),
      );
      if (!ok) return;
    }
    try {
      await ApiService().post('/platform/subscriptions/plans/bulk-action', {
        'plan_ids': selected.map((e) => e['id']).toList(),
        'action': action,
      });
      if (mounted) showPlatformToast(context, 'Bulk plan "$action" completed.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkSubsAction(List<Map<String, dynamic>> selected, String action) async {
    if (selected.isEmpty) return;
    final ok = await showPlatformConfirmDialog(
      context,
      title: '${action.replaceAll('_', ' ').toUpperCase()} (${selected.length} Subscriptions)?',
      message: 'Apply "$action" across all selected partner subscriptions?',
      confirmLabel: 'Confirm',
      confirmColor: action == 'suspend' ? const Color(0xFFEF4444) : const Color(0xFF10B981),
    );
    if (!ok) return;
    try {
      await ApiService().post('/platform/subscriptions/bulk-action', {
        'institute_ids': selected.map((e) => e['institute_id'] ?? e['id']).toList(),
        'action': action,
      });
      if (mounted) showPlatformToast(context, 'Updated ${selected.length} subscription(s).');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _bulkInvoicesAction(List<Map<String, dynamic>> selected, String action) async {
    if (selected.isEmpty) return;
    if (action == 'delete' || action == 'void') {
      final ok = await showPlatformConfirmDialog(
        context,
        title: '${action == 'delete' ? 'Delete' : 'Void'} ${selected.length} Invoice(s)?',
        message: 'This action updates or deletes the selected GST invoices.',
        confirmLabel: action == 'delete' ? 'Delete Selected' : 'Void Selected',
        confirmColor: const Color(0xFFEF4444),
      );
      if (!ok) return;
    }
    try {
      await ApiService().post('/platform/billing/invoices/bulk-action', {
        'invoice_ids': selected.map((e) => e['id']).toList(),
        'action': action,
      });
      if (mounted) showPlatformToast(context, 'Applied "${action.replaceAll('_', ' ')}" to ${selected.length} invoice(s).');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    final filteredSubs = _subs.where((s) {
      if (_instituteFilterId != null && '${s['institute_id']}' != _instituteFilterId) return false;
      if (_planFilterCode != null && '${s['plan_code']}'.toLowerCase() != _planFilterCode!.toLowerCase()) return false;
      return true;
    }).toList();

    final filteredInvoices = _invoices.where((i) {
      if (_instituteFilterId != null && '${i['institute_id']}' != _instituteFilterId) return false;
      return true;
    }).toList();

    final filteredPayments = _payments.where((p) {
      if (_instituteFilterId != null && '${p['institute_id']}' != _instituteFilterId) return false;
      return true;
    }).toList();

    String? filteredInstituteName;
    if (_instituteFilterId != null) {
      for (final s in _subs) {
        if ('${s['institute_id']}' == _instituteFilterId) {
          filteredInstituteName = '${s['institute_name']}';
          break;
        }
      }
    }

    return PlatformTabbedScaffold(
      loading: _loading && _plans.isEmpty && _subs.isEmpty,
      error: (_plans.isEmpty && _subs.isEmpty) ? _error : null,
      onRetry: _load,
      headerWidgets: [
                PlatformPageHeader(
                  eyebrow: 'PARTNER COMMERCIALS, LICENSING & REVENUE SHARE',
                  title: 'Partner Plans, Subscriptions & Billing',
                  subtitle:
                      'Configure B2B Partner licensing tiers, track MRR/ARR & institute quotas, automate renewal dunning, and reconcile GST invoices.',
                  icon: Icons.workspace_premium_rounded,
                  isLoading: _loading,
                  onRefresh: _load,
                  actions: [
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: () => context.go('/platform/institutes'),
                      icon: Icons.apartment_rounded,
                      label: 'Partner Directory',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: _exportBillingCsv,
                      icon: Icons.download_rounded,
                      label: 'Export Billing CSV',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: context,
                      onPressed: () => _openCreateInvoiceDialog(),
                      icon: Icons.receipt_long_outlined,
                      label: 'Issue Invoice',
                    ),
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _openPlanDialog(),
                      icon: Icons.add_rounded,
                      label: 'New Plan',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _buildKpiStrip(primary),
                if (_instituteFilterId != null || _planFilterCode != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: primary.withValues(alpha: 0.35)),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(Icons.filter_alt_rounded, size: 17, color: primary),
                        if (_instituteFilterId != null)
                          Text('Scoped to Partner: ${filteredInstituteName ?? _instituteFilterId}',
                              style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 12.5)),
                        if (_planFilterCode != null)
                          Text('Plan Filter: ${_planFilterCode!.toUpperCase()}',
                              style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 12.5)),
                        if (_instituteFilterId != null)
                          TextButton(
                            onPressed: () => context.go('/platform/institutes/$_instituteFilterId'),
                            child: const Text('Open Partner 360 →'),
                          ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _instituteFilterId = null;
                              _planFilterCode = null;
                            });
                          },
                          child: const Text('Clear Filters'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
      ],
      tabBar: PlatformTabBar(
        controller: _tabCtrl,
        onTap: (idx) {
          const routes = [
            '/platform/subscriptions/plans',
            '/platform/subscriptions',
            '/platform/billing',
          ];
          if (idx >= 0 && idx < routes.length) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) context.go(routes[idx]);
            });
          }
        },
        tabs: const [
          PlatformTabItem('Partner Licensing Plans'),
          PlatformTabItem('Partner Subscriptions'),
          PlatformTabItem('Invoices & Revenue Share'),
        ],
      ),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _tabCtrl,
        children: [
          _buildPlansTab(isDark, primary),
          _buildInstituteSubscriptionsTab(filteredSubs, isDark, primary),
          _buildBillingTab(filteredInvoices, filteredPayments, isDark, primary),
        ],
      ),
    );
  }

  Widget _buildKpiStrip(Color primary) {
    final mrr = (_subKpis['mrr_inr'] as num?) ?? 0;
    final arr = (_subKpis['arr_inr'] as num?) ?? 0;
    final active = (_subKpis['active_count'] as num?)?.toInt() ?? 0;
    final total = (_subKpis['total_subscriptions'] as num?)?.toInt() ?? _subs.length;
    final trial = (_subKpis['trial_count'] as num?)?.toInt() ?? 0;
    final exp7 = (_subKpis['trials_expiring_7d'] as num?)?.toInt() ?? 0;
    final collected = (_billKpis['collected_inr'] as num?) ?? 0;
    final outstanding = (_billKpis['outstanding_inr'] as num?) ?? 0;
    final overdue = (_billKpis['overdue_inr'] as num?) ?? 0;
    final grace = (_subKpis['grace_period_count'] as num?)?.toInt() ?? 0;

    return LayoutBuilder(
      builder: (ctx, c) {
        final cols = c.maxWidth >= 1150 ? 5 : (c.maxWidth >= 700 ? 3 : 1);
        final w = cols == 1 ? c.maxWidth : (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            SizedBox(width: w, child: PlatformKpiCard(label: 'Monthly Recurring (MRR)', value: formatInr(mrr), sublabel: 'ARR: ${formatInr(arr)}', icon: Icons.trending_up_rounded, color: primary)),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Active Subscriptions', value: '$active / $total', sublabel: '$trial in trial • $exp7 expiring ≤7d', icon: Icons.school_rounded, color: const Color(0xFF3B82F6))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Collected Revenue', value: formatInr(collected), sublabel: '${_billKpis['paid_count'] ?? 0} settled invoices', icon: Icons.payments_rounded, color: const Color(0xFF10B981))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Open / Overdue A/R', value: formatInr(outstanding), sublabel: '${formatInr(overdue)} overdue (${_billKpis['overdue_count'] ?? 0})', icon: Icons.receipt_long_rounded, color: overdue > 0 ? const Color(0xFFEF4444) : const Color(0xFFF59E0B))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Grace & Plans', value: '$grace Grace', sublabel: '${_subKpis['active_plans_count'] ?? _plans.length} active catalog tiers', icon: Icons.shield_outlined, color: const Color(0xFF8B5CF6))),
          ],
        );
      },
    );
  }

  Widget _buildPlansTab(bool isDark, Color primary) {
    final visiblePlans = _plans.where((p) {
      if (_planCatalogFilter == 'all') return true;
      return '${p['plan_type'] ?? 'erp'}'.toLowerCase() == _planCatalogFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(selected: _planCatalogFilter == 'all', label: Text('All Plans (${_plans.length})'), onSelected: (_) => setState(() => _planCatalogFilter = 'all')),
                ChoiceChip(selected: _planCatalogFilter == 'erp', label: const Text('Partner Licensing Tiers'), onSelected: (_) => setState(() => _planCatalogFilter = 'erp')),
                ChoiceChip(selected: _planCatalogFilter == 'mail', label: const Text('Mail Add-ons'), onSelected: (_) => setState(() => _planCatalogFilter = 'mail')),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilterChip(
                  selected: _showYearlyPricing,
                  label: Text(_showYearlyPricing ? 'Showing Yearly Pricing' : 'Showing Monthly Pricing'),
                  onSelected: (v) => setState(() => _showYearlyPricing = v),
                ),
                ChoiceChip(
                  selected: _plansViewMode == 'grid',
                  label: const Text('Grid View'),
                  onSelected: (_) => setState(() => _plansViewMode = 'grid'),
                ),
                ChoiceChip(
                  selected: _plansViewMode == 'cards',
                  label: const Text('Cards View'),
                  onSelected: (_) => setState(() => _plansViewMode = 'cards'),
                ),
                ChoiceChip(
                  selected: _plansViewMode == 'matrix',
                  label: const Text('Matrix View'),
                  onSelected: (_) => setState(() => _plansViewMode = 'matrix'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _plansViewMode == 'grid'
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'Partner Licensing Plans (${visiblePlans.length})',
                  items: visiblePlans,
                  itemKey: (p) => '${p['id'] ?? p['code']}',
                  enableSelection: true,
                  loading: _loading,
                  onRefresh: _load,
                  searchMatcher: (p) => '${p['name']} ${p['code']} ${p['plan_type']} ${p['description']}',
                  extraCommandActions: [
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _openPlanDialog(),
                      icon: Icons.add_rounded,
                      label: 'Create Plan',
                    ),
                  ],
                  bulkActions: (bCtx, selected) => [
                    PlatformPageHeader.secondaryButton(
                      context: bCtx,
                      onPressed: () => _bulkPlansAction(selected, 'activate'),
                      icon: Icons.check_circle_outline,
                      label: 'Activate (${selected.length})',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: bCtx,
                      onPressed: () => _bulkPlansAction(selected, 'deactivate'),
                      icon: Icons.pause_circle_outline,
                      label: 'Pause (${selected.length})',
                    ),
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _bulkPlansAction(selected, 'delete'),
                      icon: Icons.delete_outline,
                      label: 'Delete (${selected.length})',
                      color: const Color(0xFFEF4444),
                    ),
                  ],
                  columns: [
                    CommonGridColumn(
                      label: 'Plan Tier',
                      width: 210,
                      compare: (a, b) => '${a['name']}'.compareTo('${b['name']}'),
                      cellBuilder: (p) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${p['code']} • ${'${p['plan_type'] ?? 'erp'}'.toUpperCase()}',
                              style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Monthly / Yearly',
                      width: 175,
                      compare: (a, b) => ((a['price_per_month'] as num?) ?? 0).compareTo((b['price_per_month'] as num?) ?? 0),
                      cellBuilder: (p) => Text(
                        '${formatInr(p['price_per_month'] as num?)} / ${formatInr(p['price_per_year'] as num?)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Max Institutes / Seats',
                      width: 165,
                      compare: (a, b) => ((a['max_institutes'] as num?) ?? 0).compareTo((b['max_institutes'] as num?) ?? 0),
                      cellBuilder: (p) => Text('${p['max_institutes'] ?? 25} institutes • ${p['max_students'] ?? 15000} seats'),
                    ),
                    CommonGridColumn(
                      label: 'Partners',
                      width: 90,
                      compare: (a, b) => ((a['institutes_count'] as num?) ?? 0).compareTo((b['institutes_count'] as num?) ?? 0),
                      cellBuilder: (p) => Text('${p['institutes_count'] ?? 0}'),
                    ),
                    CommonGridColumn(
                      label: 'Status',
                      width: 110,
                      compare: (a, b) => '${a['is_active'] != false ? 'active' : 'suspended'}'.compareTo('${b['is_active'] != false ? 'active' : 'suspended'}'),
                      cellBuilder: (p) => PlatformStatusBadge(p['is_active'] != false ? 'active' : 'suspended'),
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 165,
                      cellBuilder: (p) {
                        final active = p['is_active'] != false;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit Plan',
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              onPressed: () => _openPlanDialog(existing: p),
                            ),
                            IconButton(
                              tooltip: 'Clone Plan',
                              icon: const Icon(Icons.copy_rounded, size: 17),
                              onPressed: () => _clonePlan(p),
                            ),
                            IconButton(
                              tooltip: active ? 'Pause Plan' : 'Activate Plan',
                              icon: Icon(active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 17),
                              onPressed: () => _togglePlanStatus(p),
                            ),
                            IconButton(
                              tooltip: 'Delete Unused Plan',
                              icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)),
                              onPressed: () => _deletePlan(p),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                  mobileCardBuilder: (mCtx, p) => _buildPricingTierCard(p, MediaQuery.sizeOf(mCtx).width - 40, isDark, primary),
                )
              : SingleChildScrollView(
                  child: _plansViewMode == 'matrix'
                      ? _buildPlanComparisonMatrix(visiblePlans, isDark, primary)
                      : LayoutBuilder(
                          builder: (ctx, c) {
                            final cols = c.maxWidth >= 1060 ? 3 : (c.maxWidth >= 680 ? 2 : 1);
                            final w = cols == 1 ? c.maxWidth : (c.maxWidth - (cols - 1) * 14) / cols;
                            return Wrap(
                              spacing: 14,
                              runSpacing: 14,
                              children: visiblePlans.map((p) => _buildPricingTierCard(p, w, isDark, primary)).toList(),
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }

  Widget _buildPricingTierCard(Map<String, dynamic> p, double width, bool isDark, Color primary) {
    final active = p['is_active'] != false;
    final price = _showYearlyPricing ? (p['price_per_year'] as num?) : (p['price_per_month'] as num?);
    final pFeatures = (p['plan_features'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final isPopular = '${p['code']}'.toLowerCase() == 'premium';

    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPopular ? primary : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
          width: isPopular ? 1.8 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p['name']}', style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700)),
                    Text('${p['code']} • ${'${p['plan_type'] ?? 'erp'}'.toUpperCase()}', style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              PlatformStatusBadge(active ? 'active' : 'suspended'),
            ],
          ),
          if ('${p['offer_text'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFF59E0B).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
              child: Text('${p['offer_text']}', style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFFD97706))),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(formatInr(price), style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: primary)),
              const SizedBox(width: 4),
              Text(_showYearlyPricing ? '/ year' : '/ month', style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
            ],
          ),
          const SizedBox(height: 6),
          Text('${p['description'] ?? 'Multi-tenant campus license'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 10),
          InkWell(
            onTap: () {
              setState(() => _planFilterCode = '${p['code']}');
              _tabCtrl.animateTo(1);
            },
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _tag('${p['institutes_count'] ?? 0} Partners →', primary),
                _tag('${p['max_institutes'] ?? 25} Institutes', const Color(0xFF06B6D4)),
                _tag('${p['max_students'] ?? 15000} Seats', const Color(0xFF3B82F6)),
                _tag('${p['default_revenue_share_pct'] ?? 15}% RevShare', const Color(0xFF10B981)),
              ],
            ),
          ),
          const Divider(height: 20),
          ...pFeatures.take(6).map((pf) {
            final on = pf['is_enabled'] == true;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              child: Row(
                children: [
                  Icon(on ? Icons.check_circle_rounded : Icons.cancel_outlined, size: 15, color: on ? const Color(0xFF10B981) : Colors.grey),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '${pf['feature_name']}${pf['limit_value'] != null ? ' (${pf['limit_value']})' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(fontSize: 12, color: on ? null : Colors.grey),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PlatformPageHeader.secondaryButton(context: context, onPressed: () => _openPlanDialog(existing: p), icon: Icons.edit_outlined, label: 'Edit'),
              PlatformPageHeader.secondaryButton(context: context, onPressed: () => _clonePlan(p), icon: Icons.copy_rounded, label: 'Clone'),
              IconButton(
                tooltip: active ? 'Archive / Pause Plan' : 'Activate Plan',
                icon: Icon(active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 20),
                onPressed: () => _togglePlanStatus(p),
              ),
              IconButton(
                tooltip: 'Delete Unused Plan',
                icon: const Icon(Icons.delete_outline, size: 20, color: Color(0xFFEF4444)),
                onPressed: () => _deletePlan(p),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlanComparisonMatrix(List<Map<String, dynamic>> visiblePlans, bool isDark, Color primary) {
    if (visiblePlans.isEmpty) {
      return const PlatformEmptyState(title: 'No Plans Found', subtitle: 'Create a plan tier to compare features.');
    }
    return CommonGrid<Map<String, dynamic>>(
      title: 'Plan Entitlement Comparison Matrix',
      items: _featuresCatalog.cast<Map<String, dynamic>>(),
      itemKey: (f) => '${f['feature_key'] ?? f['feature_name']}',
      disableVerticalScroll: true,
      searchHint: 'Filter feature entitlements...',
      searchMatcher: (f) => '${f['feature_name'] ?? ''} ${f['feature_key'] ?? ''}',
      mobileCardBuilder: (ctx, f) {
        final fk = '${f['feature_key']}';
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${f['feature_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: visiblePlans.map((p) {
                    final list = (p['plan_features'] as List<dynamic>? ?? []).whereType<Map>();
                    Map? match;
                    for (final x in list) {
                      if ('${x['feature_key']}' == fk) {
                        match = x;
                        break;
                      }
                    }
                    final on = match?['is_enabled'] == true;
                    final lim = match?['limit_value'];
                    return Chip(
                      label: Text('${p['code']}: ${on ? (lim != null ? '$lim' : 'Yes') : 'No'}', style: const TextStyle(fontSize: 11)),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
      columns: [
        CommonGridColumn<Map<String, dynamic>>(
          label: 'Feature / Entitlement',
          width: 240,
          sortKey: 'feature_name',
          compare: (a, b) => '${a['feature_name'] ?? ''}'.compareTo('${b['feature_name'] ?? ''}'),
          cellBuilder: (f) => Text(
            '${f['feature_name'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        ...visiblePlans.map((p) {
          int entitlementRank(Map<String, dynamic> row) {
            final fk = '${row['feature_key']}';
            final list = (p['plan_features'] as List<dynamic>? ?? []).whereType<Map>();
            for (final x in list) {
              if ('${x['feature_key']}' == fk) {
                if (x['is_enabled'] != true) return -1;
                final lim = x['limit_value'];
                if (lim is num) return lim.toInt();
                return 999999999;
              }
            }
            return -1;
          }

          return CommonGridColumn<Map<String, dynamic>>(
            label: '${p['name']} (${p['code']})',
            width: 150,
            compare: (a, b) => entitlementRank(a).compareTo(entitlementRank(b)),
            cellBuilder: (f) {
              final fk = '${f['feature_key']}';
              final list = (p['plan_features'] as List<dynamic>? ?? []).whereType<Map>();
              Map? match;
              for (final x in list) {
                if ('${x['feature_key']}' == fk) {
                  match = x;
                  break;
                }
              }
              final on = match?['is_enabled'] == true;
              final lim = match?['limit_value'];
              return on
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.check_circle, size: 16, color: Color(0xFF10B981)),
                        if (lim != null) Text(' $lim', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    )
                  : const Icon(Icons.remove, size: 16, color: Colors.grey);
            },
          );
        }),
      ],
    );
  }

  Widget _buildInstituteSubscriptionsTab(List<Map<String, dynamic>> filteredSubs, bool isDark, Color primary) {
    final lookups = ref.watch(platformLookupsProvider);
    final statusOpts = lookups.optionsFor('INSTITUTE_STATUS').map((e) => e.code).toList();
    final cycleOpts = lookups.optionsFor('BILLING_CYCLE').map((e) => e.code).toList();

    final planCodes = [
      'All',
      ..._plans
          .map((p) => '${p['code'] ?? ''}'.trim())
          .where((c) => c.isNotEmpty)
          .toSet(),
    ];
    final statusChoices = [
      'All',
      ...(statusOpts.isNotEmpty
          ? statusOpts
          : const ['active', 'trial', 'grace_period', 'suspended', 'expired']),
    ];
    final cycleChoices = [
      'All',
      ...(cycleOpts.isNotEmpty ? cycleOpts : const ['monthly', 'yearly', 'trial']),
    ];

    return CommonGrid<Map<String, dynamic>>(
      title: 'Partner Subscriptions & License Health (${filteredSubs.length})',
      items: filteredSubs,
      itemKey: (s) => '${s['institute_id'] ?? s['id']}',
      loading: _loading,
      enableSelection: true,
      onRefresh: _load,
      hasActiveFilters: _subSearch.isNotEmpty ||
          _subStatusFilter != 'All' ||
          _subCycleFilter != 'All' ||
          (_planFilterCode ?? '').isNotEmpty ||
          _subSortBy != 'current_period_end' ||
          _subSortDir != 'ASC',
      searchHint: 'Search partner, code, plan, or owner...',
      onSearchChanged: (q) {
        setState(() => _subSearch = q);
        _load();
      },
      onResetFilters: () {
        setState(() {
          _subSearch = '';
          _subStatusFilter = 'All';
          _subCycleFilter = 'All';
          _planFilterCode = null;
        });
        _load();
      },
      onSortChanged: (colIdx, sortKey, asc) {
        if (sortKey != null) {
          setState(() {
            _subSortBy = sortKey;
            _subSortDir = asc ? 'ASC' : 'DESC';
          });
          _load();
        }
      },
      onRowTap: (s) => context.go('/platform/institutes/${s['institute_id']}'),
      extraCommandFilters: [
        SizedBox(
          width: 150,
          child: AppSearchableDropdown<String>(
            value: statusChoices.contains(_subStatusFilter) ? _subStatusFilter : 'All',
            label: 'Status',
            items: statusChoices,
            itemLabel: (v) => v == 'All' ? 'All Statuses' : v.replaceAll('_', ' ').toUpperCase(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _subStatusFilter = v);
                _load();
              }
            },
          ),
        ),
        SizedBox(
          width: 150,
          child: AppSearchableDropdown<String>(
            value: (_planFilterCode != null && planCodes.contains(_planFilterCode)) ? _planFilterCode! : 'All',
            label: 'Plan',
            items: planCodes,
            itemLabel: (v) => v == 'All' ? 'All Plans' : v.toUpperCase(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _planFilterCode = v == 'All' ? null : v);
                _load();
              }
            },
          ),
        ),
        SizedBox(
          width: 140,
          child: AppSearchableDropdown<String>(
            value: cycleChoices.contains(_subCycleFilter) ? _subCycleFilter : 'All',
            label: 'Cycle',
            items: cycleChoices,
            itemLabel: (v) => v == 'All' ? 'All Cycles' : v.toUpperCase(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _subCycleFilter = v);
                _load();
              }
            },
          ),
        ),
      ],
      bulkActions: (bCtx, selected) => [
        PlatformPageHeader.secondaryButton(
          context: bCtx,
          onPressed: () => _bulkSubsAction(selected, 'activate'),
          icon: Icons.check_circle_outline,
          label: 'Activate (${selected.length})',
        ),
        PlatformPageHeader.secondaryButton(
          context: bCtx,
          onPressed: () => _bulkSubsAction(selected, 'extend_trial'),
          icon: Icons.more_time_rounded,
          label: 'Extend Trial +14d',
        ),
        PlatformPageHeader.primaryButton(
          onPressed: () => _bulkSubsAction(selected, 'suspend'),
          icon: Icons.pause_circle_outline,
          label: 'Suspend (${selected.length})',
          color: const Color(0xFFEF4444),
        ),
      ],
      columns: [
        CommonGridColumn(
          label: 'Partner (Click for 360)',
          sortKey: 'institute_name',
          width: 230,
          cellBuilder: (s) => InkWell(
            onTap: () => context.go('/platform/institutes/${s['institute_id']}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${s['partner_name'] ?? s['institute_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: primary)),
                Text('${s['partner_code'] ?? s['institute_code'] ?? '-'} • ${s['owner_email'] ?? '-'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
          ),
        ),
        CommonGridColumn(label: 'Plan', sortKey: 'plan_name', width: 145, cellBuilder: (s) => Text('${s['plan_name'] ?? s['plan_code']}', style: const TextStyle(fontWeight: FontWeight.w600))),
        CommonGridColumn(label: 'Cycle', sortKey: 'billing_cycle', width: 95, cellBuilder: (s) => _tag('${s['billing_cycle']}'.toUpperCase(), const Color(0xFF3B82F6))),
        CommonGridColumn(label: 'Status', sortKey: 'status', width: 120, cellBuilder: (s) => PlatformStatusBadge('${s['status']}')),
        CommonGridColumn(
          label: 'Institute Quota Usage',
          sortKey: 'students_count',
          width: 155,
          cellBuilder: (s) {
            final cur = (s['institutes_count_reported'] as num?)?.toInt() ?? 0;
            final max = (s['max_institutes_quota'] as num?)?.toInt() ?? 25;
            final ratio = max > 0 ? (cur / max).clamp(0.0, 1.0) : 0.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$cur / $max institutes', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                LinearProgressIndicator(value: ratio, minHeight: 4, color: ratio >= 0.9 ? const Color(0xFFEF4444) : primary),
              ],
            );
          },
        ),
        CommonGridColumn(label: 'Period End', sortKey: 'current_period_end', width: 115, cellBuilder: (s) => Text('${s['current_period_end'] ?? '-'}'.split('T').first)),
        CommonGridColumn(
          label: 'Actions',
          width: 285,
          cellBuilder: (s) => Wrap(
            spacing: 2,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => _transitionSub(s),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.sync_alt, size: 15),
                label: const Text('Change'),
              ),
              IconButton(
                tooltip: 'Extend Trial / Period',
                icon: const Icon(Icons.more_time_rounded, size: 18),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(6),
                onPressed: () async {
                  if (await showExtendTrialDialog(context, instituteId: '${s['institute_id']}', instituteName: '${s['institute_name']}')) await _load();
                },
              ),
              IconButton(
                tooltip: 'View Institute Invoices',
                icon: const Icon(Icons.receipt_long_outlined, size: 18, color: Color(0xFF3B82F6)),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(6),
                onPressed: () {
                  setState(() => _instituteFilterId = '${s['institute_id']}');
                  _tabCtrl.animateTo(2);
                },
              ),
              IconButton(
                tooltip: 'Open Institute Tenant 360',
                icon: Icon(Icons.open_in_new_rounded, size: 17, color: primary),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(6),
                onPressed: () => context.go('/platform/institutes/${s['institute_id']}'),
              ),
            ],
          ),
        ),
      ],
      mobileCardBuilder: (ctx, s) => PlatformSectionCard(
        title: '${s['institute_name']}',
        subtitle: '${s['plan_name']} • ${s['billing_cycle']} • ${s['students_count']}/${s['max_students']} stu',
        trailing: [PlatformStatusBadge('${s['status']}')],
        child: Wrap(
          spacing: 8,
          children: [
            PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _transitionSub(s), icon: Icons.sync_alt, label: 'Manage'),
            PlatformPageHeader.primaryButton(onPressed: () => context.go('/platform/institutes/${s['institute_id']}'), icon: Icons.open_in_new, label: 'Open 360'),
          ],
        ),
      ),
    );
  }

  Widget _buildBillingTab(List<Map<String, dynamic>> filteredInvoices, List<Map<String, dynamic>> filteredPayments, bool isDark, Color primary) {
    final lookups = ref.watch(platformLookupsProvider);
    final invStatusOpts = lookups.optionsFor('INVOICE_STATUS').map((e) => e.code).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(selected: _billingSubView == 0, label: Text('Invoices & Dunning (${filteredInvoices.length})'), onSelected: (_) => setState(() => _billingSubView = 0)),
            ChoiceChip(selected: _billingSubView == 1, label: Text('Payments & Razorpay Webhooks (${filteredPayments.length})'), onSelected: (_) => setState(() => _billingSubView = 1)),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _billingSubView == 0
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'GST Subscription Invoices & Overdue Dunning Queue',
                  items: filteredInvoices,
                  itemKey: (i) => '${i['id'] ?? i['invoice_number']}',
                  enableSelection: true,
                  onRefresh: _load,
                  onSortChanged: (colIdx, sortKey, asc) {
                    if (sortKey != null) {
                      setState(() {
                        _invSortBy = sortKey;
                        _invSortDir = asc ? 'ASC' : 'DESC';
                      });
                      _load();
                    }
                  },
                  onRowTap: (inv) => context.go('/platform/institutes/${inv['institute_id']}'),
                  searchMatcher: (i) => '${i['invoice_number']} ${i['institute_name']} ${i['status']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: invStatusOpts.isNotEmpty
                          ? invStatusOpts
                          : const ['issued', 'paid', 'overdue', 'void', 'draft'],
                      filterFn: (i, opt) => '${i['status']}'.toLowerCase() == opt.toLowerCase(),
                    ),
                  ],
                  bulkActions: (bCtx, selected) => [
                    PlatformPageHeader.secondaryButton(
                      context: bCtx,
                      onPressed: () => _bulkInvoicesAction(selected, 'mark_paid'),
                      icon: Icons.payments_outlined,
                      label: 'Mark Paid (${selected.length})',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: bCtx,
                      onPressed: () => _bulkInvoicesAction(selected, 'remind'),
                      icon: Icons.notifications_active_outlined,
                      label: 'Remind',
                    ),
                    PlatformPageHeader.secondaryButton(
                      context: bCtx,
                      onPressed: () => _bulkInvoicesAction(selected, 'void'),
                      icon: Icons.block_rounded,
                      label: 'Void',
                    ),
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _bulkInvoicesAction(selected, 'delete'),
                      icon: Icons.delete_outline,
                      label: 'Delete (${selected.length})',
                      color: const Color(0xFFEF4444),
                    ),
                  ],
                  extraCommandActions: [
                    PlatformPageHeader.primaryButton(
                      onPressed: () => _openCreateInvoiceDialog(),
                      icon: Icons.add_rounded,
                      label: 'Create Invoice',
                    ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Invoice #', sortKey: 'invoice_number', width: 145, cellBuilder: (i) => Text('${i['invoice_number']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                    CommonGridColumn(
                      label: 'Institute (Click for 360)',
                      sortKey: 'institute_name',
                      width: 215,
                      cellBuilder: (i) => InkWell(
                        onTap: () => context.go('/platform/institutes/${i['institute_id']}'),
                        child: Text('${i['institute_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: primary)),
                      ),
                    ),
                    CommonGridColumn(label: 'Total (incl. GST)', sortKey: 'total_amount', width: 135, cellBuilder: (i) => Text(formatInr(i['total_amount'] as num?), style: const TextStyle(fontWeight: FontWeight.w700))),
                    CommonGridColumn(label: 'Cycle', sortKey: 'billing_cycle', width: 95, cellBuilder: (i) => Text('${i['billing_cycle']}'.toUpperCase())),
                    CommonGridColumn(label: 'Due Date', sortKey: 'due_date', width: 115, cellBuilder: (i) => Text('${i['due_date'] ?? '-'}'.split('T').first)),
                    CommonGridColumn(label: 'Status', sortKey: 'status', width: 110, cellBuilder: (i) => PlatformStatusBadge('${i['status']}')),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 280,
                      cellBuilder: (i) {
                        final st = '${i['status']}'.toLowerCase();
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (st != 'paid' && st != 'void') ...[
                              FilledButton.tonalIcon(
                                onPressed: () => _payOnlineWithGateway(i),
                                icon: const Icon(Icons.lock_outline_rounded, size: 14),
                                label: const Text('Pay Online', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              ),
                              IconButton(
                                tooltip: 'RTGS / NEFT Virtual Account (Smart Collect)',
                                icon: const Icon(Icons.account_balance_rounded, size: 17),
                                onPressed: () => _showSmartCollectBankDialog(i),
                              ),
                              TextButton(
                                onPressed: () => _recordManualPayment(i),
                                child: const Text('Record'),
                              ),
                            ],
                            if (st == 'issued' || st == 'overdue')
                              IconButton(
                                tooltip: 'Send Dunning Reminder',
                                icon: const Icon(Icons.notifications_active_outlined, size: 18, color: Color(0xFFF59E0B)),
                                onPressed: () => _sendDunningReminder(i),
                              ),
                            if (st == 'issued')
                              IconButton(
                                tooltip: 'Mark Overdue',
                                icon: const Icon(Icons.schedule_outlined, size: 18, color: Color(0xFFEF4444)),
                                onPressed: () => _setInvoiceStatus(i, 'overdue'),
                              ),
                            if (st == 'paid')
                              IconButton(
                                tooltip: 'Issue Refund',
                                icon: const Icon(Icons.replay_circle_filled_outlined, size: 18, color: Color(0xFFEF4444)),
                                onPressed: () => _refundInvoice(i),
                              ),
                            if (st != 'void' && st != 'paid')
                              IconButton(
                                tooltip: 'Void Invoice',
                                icon: const Icon(Icons.block_rounded, size: 18, color: Colors.grey),
                                onPressed: () => _setInvoiceStatus(i, 'void'),
                              ),
                            IconButton(
                              tooltip: 'Delete Invoice',
                              icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                              onPressed: () => _deleteInvoice(i),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                  mobileCardBuilder: (ctx, i) => PlatformSectionCard(
                    title: '${i['invoice_number']} • ${i['institute_name']}',
                    subtitle: '${formatInr(i['total_amount'] as num?)} • Due: ${'${i['due_date'] ?? ''}'.split('T').first}',
                    trailing: [PlatformStatusBadge('${i['status']}')],
                    child: i['status'] != 'paid'
                        ? Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              PlatformPageHeader.primaryButton(onPressed: () => _payOnlineWithGateway(i), icon: Icons.lock_outline_rounded, label: 'Pay Online'),
                              PlatformPageHeader.secondaryButton(context: context, onPressed: () => _showSmartCollectBankDialog(i), icon: Icons.account_balance_rounded, label: 'RTGS / NEFT VA'),
                              PlatformPageHeader.secondaryButton(context: context, onPressed: () => _recordManualPayment(i), icon: Icons.payments_outlined, label: 'Record Offline'),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                )
              : CommonGrid<Map<String, dynamic>>(
                  title: 'Payment Transactions & Verified Razorpay Webhook Log',
                  items: filteredPayments,
                  onRefresh: _load,
                  onSortChanged: (colIdx, sortKey, asc) {
                    if (sortKey != null) {
                      setState(() {
                        _paySortBy = sortKey;
                        _paySortDir = asc ? 'ASC' : 'DESC';
                      });
                      _load();
                    }
                  },
                  onRowTap: (p) => context.go('/platform/institutes/${p['institute_id']}'),
                  searchMatcher: (p) => '${p['institute_name']} ${p['gateway']} ${p['gateway_payment_id']} ${p['idempotency_key']}',
                  filters: [
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Status',
                      options: const ['captured', 'authorized', 'failed', 'refunded', 'pending'],
                      filterFn: (p, opt) => '${p['status']}'.toLowerCase() == opt.toLowerCase(),
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Gateway',
                      options: const ['razorpay', 'zoho_payments', 'razorpay_smart_collect', 'bank_transfer', 'upi', 'manual'],
                      filterFn: (p, opt) => '${p['gateway']}'.toLowerCase() == opt.toLowerCase(),
                    ),
                    CommonGridFilter<Map<String, dynamic>>(
                      label: 'Webhook',
                      options: const ['verified', 'manual'],
                      filterFn: (p, opt) => (p['webhook_verified'] == true ? 'verified' : 'manual') == opt,
                    ),
                  ],
                  columns: [
                    CommonGridColumn(label: 'Institute', sortKey: 'institute_name', width: 215, cellBuilder: (p) => Text('${p['institute_name']}', style: TextStyle(fontWeight: FontWeight.w700, color: primary))),
                    CommonGridColumn(label: 'Amount', sortKey: 'amount', width: 120, cellBuilder: (p) => Text(formatInr(p['amount'] as num?), style: const TextStyle(fontWeight: FontWeight.w700))),
                    CommonGridColumn(label: 'Gateway', sortKey: 'gateway', width: 120, cellBuilder: (p) => _tag('${p['gateway']}'.toUpperCase(), const Color(0xFF3B82F6))),
                    CommonGridColumn(label: 'Reference / Payment ID', sortKey: 'gateway_payment_id', width: 210, cellBuilder: (p) => Text('${p['gateway_payment_id'] ?? p['idempotency_key']}', style: GoogleFonts.jetBrainsMono(fontSize: 11.5))),
                    CommonGridColumn(label: 'Webhook', sortKey: 'webhook_verified', width: 110, cellBuilder: (p) => _tag(p['webhook_verified'] == true ? 'VERIFIED' : 'MANUAL', p['webhook_verified'] == true ? const Color(0xFF10B981) : const Color(0xFF64748B))),
                    CommonGridColumn(label: 'Status', sortKey: 'status', width: 115, cellBuilder: (p) => PlatformStatusBadge('${p['status']}')),
                  ],
                  mobileCardBuilder: (ctx, p) => PlatformSectionCard(
                    title: '${p['institute_name']} • ${formatInr(p['amount'] as num?)}',
                    subtitle: '${p['gateway']} • ${p['gateway_payment_id'] ?? p['idempotency_key']}',
                    trailing: [PlatformStatusBadge('${p['status']}')],
                    child: const SizedBox.shrink(),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _tag(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Text(text, style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      );
}
