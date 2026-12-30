import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';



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
  List<Map<String, dynamic>> _planVersions = [];
  List<Map<String, dynamic>> _coupons = [];
  List<Map<String, dynamic>> _partnerPayments = [];
  List<Map<String, dynamic>> _partnerApps = [];
  List<Map<String, dynamic>> _subs = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _featuresCatalog = [];
  List<Map<String, dynamic>> _fxRates = [];

  // Interactive UI controls
  String _planCatalogFilter = 'all'; // all | partner | erp | mail
  String _marketRegion = 'india'; // india | international
  String _plansViewMode = 'grid'; // grid | cards | matrix | tiers | versions
  int _billingSubView = 0; // 0: Invoices, 1: Subscription Payments, 2: Partner Onboarding Ledger
  String _partnerPaymentStatusFilter = 'all';
  String _couponRegionFilter = 'all';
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

  static const _subsTabKeys = [
    'platform.subscriptions.tab.plans.view',
    'platform.subscriptions.tab.subscriptions.view',
    'platform.subscriptions.tab.billing.view',
    'platform.subscriptions.tab.coupons.view',
  ];

  static const _subsRoutes = [
    '/platform/subscriptions/plans',
    '/platform/subscriptions',
    '/platform/billing',
    '/platform/subscriptions?tab=3',
  ];

  StreamSubscription<TabSyncEvent>? _tabSyncSub;

  bool _canViewSubsTab(int idx) {
    if (idx < 0 || idx >= _subsTabKeys.length) return false;
    return ref.read(platformAuthProvider).canViewTab(_subsTabKeys[idx]);
  }

  List<int> _visibleSubsTabs() => [
        for (int i = 0; i < _subsTabKeys.length; i++)
          if (_canViewSubsTab(i)) i,
      ];

  int _resolveSubsTab(int preferred) {
    final clamped = preferred.clamp(0, 3);
    if (_canViewSubsTab(clamped)) return clamped;
    final visible = _visibleSubsTabs();
    return visible.isNotEmpty ? visible.first : clamped;
  }

  bool get _canCreateSubs =>
      ref.read(platformAuthProvider).canCreateModule('subscriptions');
  bool get _canUpdateSubs =>
      ref.read(platformAuthProvider).canUpdateModule('subscriptions');
  bool get _canDeleteSubs =>
      ref.read(platformAuthProvider).canDeleteModule('subscriptions');

  @override
  void initState() {
    super.initState();
    final startTab = _resolveSubsTab(widget.initialTab);
    _tabCtrl = TabController(length: 4, vsync: this, initialIndex: startTab);
    _instituteFilterId = widget.initialInstituteId;
    _planFilterCode = widget.initialPlanCode;
    if (widget.initialPlansView != null && const {'grid', 'cards', 'matrix', 'tiers', 'versions'}.contains(widget.initialPlansView)) {
      _plansViewMode = widget.initialPlansView!;
    }
    if (widget.initialBillingSubView != null) {
      _billingSubView = widget.initialBillingSubView!.clamp(0, 2);
    }
    if (startTab != widget.initialTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.go(_subsRoutes[startTab]);
      });
    }
    _tabSyncSub = listenTabSyncForPath('/platform/subscriptions', (tab) {
      if (!mounted) return;
      final target = _resolveSubsTab(tab);
      if (_tabCtrl.index != target) _tabCtrl.animateTo(target);
    });
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(platformLookupsProvider.notifier).load();
    });
  }

  @override
  void didUpdateWidget(PlatformSubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabCtrl.animateTo(_resolveSubsTab(widget.initialTab));
    }
    if (oldWidget.initialInstituteId != widget.initialInstituteId ||
        oldWidget.initialPlanCode != widget.initialPlanCode ||
        oldWidget.initialPlansView != widget.initialPlansView ||
        oldWidget.initialBillingSubView != widget.initialBillingSubView) {
      setState(() {
        _instituteFilterId = widget.initialInstituteId;
        _planFilterCode = widget.initialPlanCode;
        if (widget.initialPlansView != null && const {'grid', 'cards', 'matrix', 'tiers', 'versions'}.contains(widget.initialPlansView)) {
          _plansViewMode = widget.initialPlansView!;
        }
        if (widget.initialBillingSubView != null) {
          _billingSubView = widget.initialBillingSubView!.clamp(0, 2);
        }
      });
    }
  }

  @override
  void dispose() {
    _tabSyncSub?.cancel();
    _tabCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    return (raw as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  String _formatUsd(num? amount) {
    final v = (amount ?? 0).toDouble();
    if (v == v.roundToDouble()) return '\$${v.toStringAsFixed(0)}';
    return '\$${v.toStringAsFixed(2)}';
  }

  String _currencySymbolFor(String currency) {
    switch (currency.toUpperCase()) {
      case 'INR':
        return '₹';
      case 'USD':
        return '\$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      case 'JPY':
        return '¥';
      case 'AED':
        return 'AED ';
      case 'SAR':
        return 'SAR ';
      case 'SGD':
        return 'S\$';
      case 'AUD':
        return 'A\$';
      case 'CAD':
        return 'C\$';
      default:
        return '${currency.toUpperCase()} ';
    }
  }

  String _formatMoney(num? amount, {String? currency}) {
    final c = (currency ?? (_marketRegion == 'international' ? 'USD' : 'INR')).toUpperCase();
    if (c == 'INR') return formatInr(amount);
    if (c == 'USD') return _formatUsd(amount);
    final v = (amount ?? 0).toDouble();
    final sym = _currencySymbolFor(c);
    if (v == v.roundToDouble()) return '$sym${v.toStringAsFixed(0)}';
    return '$sym${v.toStringAsFixed(2)}';
  }

  double _fxRate(String fromCurr, String toCurr) {
    final f = fromCurr.toUpperCase();
    final t = toCurr.toUpperCase();
    if (f == t) return 1.0;
    double inrPer(String c) {
      for (final r in _fxRates) {
        if ('${r['currency_code']}'.toUpperCase() == c) {
          final v = (r['inr_per_unit'] as num?)?.toDouble();
          if (v != null && v > 0) return v;
        }
      }
      switch (c) {
        case 'INR':
          return 1.0;
        case 'USD':
          return 85.0;
        case 'EUR':
          return 92.0;
        case 'GBP':
          return 108.0;
        case 'AED':
          return 23.15;
        case 'SAR':
          return 22.65;
        case 'SGD':
          return 63.0;
        case 'AUD':
          return 54.0;
        case 'CAD':
          return 60.0;
        default:
          return 85.0;
      }
    }

    return inrPer(f) / inrPer(t);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiService().get(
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
        ),
        ApiService().get(
          '/platform/billing',
          query: {
            'inv_sort_by': _invSortBy,
            'inv_sort_dir': _invSortDir,
            'pay_sort_by': _paySortBy,
            'pay_sort_dir': _paySortDir,
          },
          useCache: false,
        ),
        ApiService().get('/platform/subscriptions/coupons', useCache: false).catchError((_) => <String, dynamic>{'data': []}),
        ApiService().get(
          '/v1/admin/partners/payments',
          query: {
            if (_partnerPaymentStatusFilter != 'all') 'status': _partnerPaymentStatusFilter,
          },
          useCache: false,
        ).catchError((_) => <String, dynamic>{'data': []}),
        ApiService().get(
          '/v1/admin/partners/applications',
          query: {'page': 1, 'page_size': 50},
          useCache: false,
        ).catchError((_) => <String, dynamic>{'data': {'items': []}}),
      ]);
      final subRes = results[0];
      final billRes = results[1];
      final coupRes = results[2];
      final pPayRes = results[3];
      final pAppRes = results[4];
      setState(() {
        _subKpis = Map<String, dynamic>.from(subRes['data']?['kpis'] as Map? ?? {});
        _subs = _mapList(subRes['data']?['subscriptions']);
        _plans = _mapList(subRes['data']?['plans']);
        _planVersions = _mapList(subRes['data']?['plan_versions']);
        _featuresCatalog = _mapList(subRes['data']?['features_catalog']);
        _fxRates = _mapList(subRes['data']?['fx_rates']);
        _billKpis = Map<String, dynamic>.from(billRes['data']?['kpis'] as Map? ?? {});
        _invoices = _mapList(billRes['data']?['invoices']);
        _payments = _mapList(billRes['data']?['payments']);
        _coupons = _mapList(coupRes['data']);
        _partnerPayments = _mapList(pPayRes['data']);
        final appData = pAppRes['data'];
        _partnerApps = appData is Map ? _mapList(appData['items']) : _mapList(appData);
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
    if (ref.read(platformLookupsProvider).optionsFor('PLAN_TYPE').isEmpty) {
      await ref.read(platformLookupsProvider.notifier).load();
      if (!mounted) return;
    }
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final codeCtrl = TextEditingController(text: '${existing?['code'] ?? ''}');
    final descCtrl = TextEditingController(text: '${existing?['description'] ?? ''}');
    final offerCtrl = TextEditingController(text: '${existing?['offer_text'] ?? ''}');
    String marketRegion = '${existing?['market_region'] ?? 'all'}';
    if (!const {'all', 'india', 'international'}.contains(marketRegion)) marketRegion = 'all';
    String planCurrency = '${existing?['currency'] ?? (marketRegion == 'international' ? 'USD' : 'INR')}'.toUpperCase();
    final countryNameCtrl = TextEditingController(text: '${existing?['country_name'] ?? ''}');
    final countryCodeCtrl = TextEditingController(text: '${existing?['country_code'] ?? ''}');

    final actInrCtrl = TextEditingController(text: '${existing?['actual_price_inr'] ?? 58990}');
    final curInrCtrl = TextEditingController(text: '${existing?['current_price_inr'] ?? existing?['price_per_year'] ?? 49990}');
    final actUsdCtrl = TextEditingController(text: '${existing?['actual_price_usd'] ?? 699}');
    final curUsdCtrl = TextEditingController(text: '${existing?['current_price_usd'] ?? 599}');
    final actPrimCtrl = TextEditingController(text: '${existing?['actual_price'] ?? (planCurrency == 'INR' ? (existing?['actual_price_inr'] ?? 58990) : (existing?['actual_price_usd'] ?? 699))}');
    final curPrimCtrl = TextEditingController(text: '${existing?['current_price'] ?? (planCurrency == 'INR' ? (existing?['current_price_inr'] ?? 49990) : (existing?['current_price_usd'] ?? 599))}');

    String optField(String key) {
      if (!isEdit) return '';
      final v = existing[key];
      return v == null ? '' : '$v';
    }

    final taxCtrl = TextEditingController(text: optField('tax_rate_pct'));
    final revCtrl = TextEditingController(text: optField('default_revenue_share_pct'));
    final instCtrl = TextEditingController(text: optField('max_institutes'));
    final rawUsersVal = isEdit ? (existing['max_users'] ?? existing['max_students']) : null;
    final stuCtrl = TextEditingController(text: rawUsersVal == null ? '' : '$rawUsersVal');
    final teaCtrl = TextEditingController(text: optField('max_teachers'));
    final stoCtrl = TextEditingController(text: optField('max_storage_mb'));
    final graceCtrl = TextEditingController(text: optField('grace_period_days'));
    final trialCtrl = TextEditingController(text: optField('trial_days'));
    final supportCtrl = TextEditingController(text: optField('support_level'));
    final summaryCtrl = TextEditingController(text: isEdit ? 'Updated yearly plan configuration' : 'Initial yearly plan');
    String planType = '${existing?['plan_type'] ?? 'partner'}'.trim().toLowerCase();
    final rawCatOpts = ref.read(platformLookupsProvider).optionsFor('PLAN_TYPE');
    final lookupCatOpts = rawCatOpts.isNotEmpty
        ? rawCatOpts
        : const [
            PlatformLookupItem(id: 'partner', code: 'partner', label: 'Partner Plan'),
            PlatformLookupItem(id: 'erp', code: 'erp', label: 'ERP Subscription'),
            PlatformLookupItem(id: 'mail', code: 'mail', label: 'Mail Server Subscription'),
          ];
    final categoryItems = <String>[
      for (final o in lookupCatOpts)
        if (o.code.trim().isNotEmpty) o.code.trim().toLowerCase(),
    ];
    if (!categoryItems.contains(planType)) {
      categoryItems.add(planType);
    }
    String categoryLabel(String code) {
      final hit = lookupCatOpts.where((e) => e.code.trim().toLowerCase() == code.toLowerCase());
      return hit.isNotEmpty ? hit.first.label : code.toUpperCase();
    }

    bool isRecommended = existing?['is_recommended'] == true;
    bool exclusiveZone = existing?['exclusive_zone_eligible'] == true;
    bool isUnlimitedStudents = existing?['is_unlimited_students'] == true;
    bool autoConvertFx = true;
    bool fxLoading = false;
    String fxBanner = '1 USD ≈ ${_formatMoney(_fxRate('USD', 'INR'), currency: 'INR')}';

    String? expiresAtIso = '${existing?['expires_at'] ?? ''}'.trim().isEmpty ? null : '${existing?['expires_at']}';
    String? discExpiresAtIso = '${existing?['discount_expires_at'] ?? ''}'.trim().isEmpty ? null : '${existing?['discount_expires_at']}';

    // Load dynamic custom features for this plan
    final customFeatures = <Map<String, dynamic>>[];
    final rawCf = existing?['custom_features'] as List<dynamic>?;
    if (rawCf != null && rawCf.isNotEmpty) {
      for (final item in rawCf) {
        if (item is Map) customFeatures.add(Map<String, dynamic>.from(item));
      }
    } else {
      final legacyBenefits = ((existing?['benefits'] as List?) ?? (existing?['features'] as List?) ?? []);
      for (var i = 0; i < legacyBenefits.length; i++) {
        customFeatures.add({
          'feature_name': legacyBenefits[i].toString(),
          'feature_value': '',
          'is_included': true,
          'sort_order': (i + 1) * 10,
        });
      }
    }
    final newFeatNameCtrl = TextEditingController();
    final newFeatValCtrl = TextEditingController();

    final enabledFeatures = <String>{
      for (final pf in (existing?['plan_features'] as List<dynamic>? ?? []))
        if (pf['is_enabled'] == true) pf['feature_key'].toString()
    };
    if (!isEdit) {
      for (final f in _featuresCatalog) {
        enabledFeatures.add(f['feature_key'].toString());
      }
    }

    const currencyChoices = ['INR', 'USD', 'AED', 'GBP', 'EUR', 'SGD', 'AUD', 'CAD', 'SAR', 'JPY', 'MYR', 'NGN', 'KES', 'ZAR'];

    String fmtDateShort(String? iso) {
      if (iso == null || iso.trim().isEmpty) return 'No Deadline';
      return iso.split('T').first;
    }

    void syncAutoConversion(void Function(VoidCallback) setS, {String? sourceCurr}) {
      if (!autoConvertFx) return;
      final src = (sourceCurr ?? (marketRegion == 'india' ? 'INR' : planCurrency)).toUpperCase();
      if (src == 'INR') {
        final ai = double.tryParse(actInrCtrl.text) ?? 0;
        final ci = double.tryParse(curInrCtrl.text) ?? 0;
        final rUsd = _fxRate('INR', 'USD');
        if (ai > 0) actUsdCtrl.text = (ai * rUsd).toStringAsFixed(2);
        if (ci > 0) curUsdCtrl.text = (ci * rUsd).toStringAsFixed(2);
        if (planCurrency != 'INR') {
          final rCur = _fxRate('INR', planCurrency);
          if (ai > 0) actPrimCtrl.text = (ai * rCur).toStringAsFixed(2);
          if (ci > 0) curPrimCtrl.text = (ci * rCur).toStringAsFixed(2);
        } else {
          actPrimCtrl.text = actInrCtrl.text;
          curPrimCtrl.text = curInrCtrl.text;
        }
      } else {
        final ap = src == 'USD' && planCurrency == 'INR'
            ? (double.tryParse(actUsdCtrl.text) ?? 0)
            : (double.tryParse(actPrimCtrl.text) ?? (double.tryParse(actUsdCtrl.text) ?? 0));
        final cp = src == 'USD' && planCurrency == 'INR'
            ? (double.tryParse(curUsdCtrl.text) ?? 0)
            : (double.tryParse(curPrimCtrl.text) ?? (double.tryParse(curUsdCtrl.text) ?? 0));
        final rInr = _fxRate(src, 'INR');
        final rUsd = _fxRate(src, 'USD');
        if (ap > 0) actInrCtrl.text = (ap * rInr).toStringAsFixed(0);
        if (cp > 0) curInrCtrl.text = (cp * rInr).toStringAsFixed(0);
        if (src == 'USD') {
          actUsdCtrl.text = ap.toStringAsFixed(2);
          curUsdCtrl.text = cp.toStringAsFixed(2);
        } else {
          if (ap > 0) actUsdCtrl.text = (ap * rUsd).toStringAsFixed(2);
          if (cp > 0) curUsdCtrl.text = (cp * rUsd).toStringAsFixed(2);
        }
      }
      setS(() {});
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final ai = double.tryParse(actInrCtrl.text) ?? 0;
          final ci = double.tryParse(curInrCtrl.text) ?? 0;
          final discInr = (ai > 0 && ci < ai) ? (((ai - ci) / ai) * 100).toStringAsFixed(1) : '0';
          final secCurr = planCurrency == 'INR' ? 'USD' : planCurrency;
          final secAct = secCurr == 'USD' ? (double.tryParse(actUsdCtrl.text) ?? 0) : (double.tryParse(actPrimCtrl.text) ?? 0);
          final secCur = secCurr == 'USD' ? (double.tryParse(curUsdCtrl.text) ?? 0) : (double.tryParse(curPrimCtrl.text) ?? 0);
          final discSec = (secAct > 0 && secCur < secAct) ? (((secAct - secCur) / secAct) * 100).toStringAsFixed(1) : '0';

          return AlertDialog(
            insetPadding: const ResponsiveInsetPadding(maxWidth: 820),
            title: Text(isEdit ? 'Edit Yearly Plan • ${existing['name']} (v${existing['version_number'] ?? 1})' : 'Create Yearly Partner Plan', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(2, 16, 6, 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(flex: 2, child: TextField(controller: nameCtrl, decoration: complianceInputDecoration(ctx, 'Plan Name *', hint: 'e.g. Starter Plan'))),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: TextField(controller: codeCtrl, decoration: complianceInputDecoration(ctx, 'Slug Code *', hint: 'e.g. edushamiit_starter'))),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: AppSearchableDropdown<String>(
                            label: 'Category *',
                            value: categoryItems.contains(planType) ? planType : categoryItems.first,
                            items: categoryItems,
                            itemLabel: categoryLabel,
                            compact: false,
                            pinAllOption: false,
                            onChanged: (v) => setS(() => planType = v ?? planType),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(flex: 2, child: TextField(controller: descCtrl, decoration: complianceInputDecoration(ctx, 'Value Proposition Description (Optional)', hint: 'Leave blank to hide on public pages'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: offerCtrl, decoration: complianceInputDecoration(ctx, 'Offer Ribbon (Opt)', hint: 'Save $discInr% Yearly'))),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          flex: 2,
                          child: AppSearchableDropdown<String>(
                            label: 'Market Region',
                            value: marketRegion,
                            items: const ['all', 'india', 'international'],
                            itemLabel: (v) => v == 'all' ? 'All Markets' : (v == 'india' ? 'India Only' : 'International'),
                            compact: false,
                            pinAllOption: false,
                            onChanged: (v) {
                              setS(() {
                                marketRegion = v ?? 'all';
                                if (marketRegion == 'india') {
                                  planCurrency = 'INR';
                                } else if (marketRegion == 'international' && planCurrency == 'INR') {
                                  planCurrency = 'USD';
                                  syncAutoConversion(setS, sourceCurr: 'INR');
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: AppSearchableDropdown<String>(
                            label: 'Currency',
                            value: currencyChoices.contains(planCurrency) ? planCurrency : 'USD',
                            items: currencyChoices,
                            itemLabel: (v) => '$v (${_currencySymbolFor(v).trim()})',
                            compact: false,
                            pinAllOption: false,
                            onChanged: (v) {
                              final next = v ?? planCurrency;
                              setS(() => planCurrency = next);
                              syncAutoConversion(setS, sourceCurr: 'INR');
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: TextField(controller: countryNameCtrl, decoration: complianceInputDecoration(ctx, 'Country (Opt)', hint: 'UAE / Global'))),
                        const SizedBox(width: 10),
                        SizedBox(width: 84, child: TextField(controller: countryCodeCtrl, textCapitalization: TextCapitalization.characters, decoration: complianceInputDecoration(ctx, 'ISO', hint: 'AE'))),
                      ]),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.06),
                          border: Border.all(color: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.2)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Yearly Pricing • INR: $discInr% Off | $secCurr: $discSec% Off ($fxBanner)',
                                  style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 12.5),
                                ),
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Checkbox(value: autoConvertFx, onChanged: (v) => setS(() => autoConvertFx = v ?? true)),
                                        const Text('Auto FX', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: fxLoading
                                          ? null
                                          : () async {
                                              setS(() => fxLoading = true);
                                              try {
                                                final res = await ApiService().get('/platform/subscriptions/fx-rate', query: {'from_currency': 'INR', 'to_currency': planCurrency == 'INR' ? 'USD' : planCurrency, 'refresh': 'true'}, useCache: false);
                                                final data = res['data'] as Map? ?? {};
                                                final rates = (data['rates'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
                                                if (rates.isNotEmpty) _fxRates = rates;
                                                final rateVal = (data['rate'] as num?)?.toDouble();
                                                final toCurr = planCurrency == 'INR' ? 'USD' : planCurrency;
                                                fxBanner = rateVal != null ? '1 INR = ${rateVal.toStringAsFixed(4)} $toCurr' : fxBanner;
                                                syncAutoConversion(setS, sourceCurr: 'INR');
                                              } catch (_) {
                                                syncAutoConversion(setS, sourceCurr: 'INR');
                                              } finally {
                                                setS(() => fxLoading = false);
                                              }
                                            },
                                      icon: fxLoading ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.currency_exchange_rounded, size: 15),
                                      label: const Text('Live FX Convert', style: TextStyle(fontSize: 11.5)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(children: [
                              Expanded(child: TextField(controller: actInrCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: 'INR'), decoration: complianceInputDecoration(ctx, 'Actual Price (INR) *'))),
                              const SizedBox(width: 10),
                              Expanded(child: TextField(controller: curInrCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: 'INR'), decoration: complianceInputDecoration(ctx, 'Discounted (INR) *'))),
                              const SizedBox(width: 10),
                              if (planCurrency == 'INR') ...[
                                Expanded(child: TextField(controller: actUsdCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: 'USD'), decoration: complianceInputDecoration(ctx, 'Actual (USD)'))),
                                const SizedBox(width: 10),
                                Expanded(child: TextField(controller: curUsdCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: 'USD'), decoration: complianceInputDecoration(ctx, 'Discounted (USD)'))),
                              ] else ...[
                                Expanded(child: TextField(controller: actPrimCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: planCurrency), decoration: complianceInputDecoration(ctx, 'Actual ($planCurrency) *'))),
                                const SizedBox(width: 10),
                                Expanded(child: TextField(controller: curPrimCtrl, keyboardType: TextInputType.number, onChanged: (_) => syncAutoConversion(setS, sourceCurr: planCurrency), decoration: complianceInputDecoration(ctx, 'Discounted ($planCurrency) *'))),
                              ],
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: TextField(controller: instCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Institutes (Opt)', hint: 'Blank = Hide'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: stuCtrl, enabled: !isUnlimitedStudents, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, isUnlimitedStudents ? 'Users Capacity (∞)' : 'Users Capacity (Opt)', hint: isUnlimitedStudents ? 'Unlimited' : 'Blank = Hide'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: taxCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'GST % (Opt)', hint: 'Blank = None'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: revCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Rev Share % (Opt)', hint: 'Blank = Hide'))),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(child: TextField(controller: trialCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Trial Days (Opt)', hint: 'Optional'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: graceCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Grace Days (Opt)', hint: 'Optional'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: teaCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Staff (Opt)', hint: 'Optional'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: stoCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Storage MB (Opt)', hint: 'Optional'))),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: DateTime.tryParse(expiresAtIso ?? '') ?? DateTime.now().add(const Duration(days: 30)),
                                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                                lastDate: DateTime.now().add(const Duration(days: 3650)),
                              );
                              if (picked != null) setS(() => expiresAtIso = '${picked.toIso8601String().split('T').first}T23:59:59Z');
                            },
                            icon: const Icon(Icons.event_busy_rounded, size: 16),
                            label: Text('Plan Deadline: ${fmtDateShort(expiresAtIso)}', overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        if (expiresAtIso != null)
                          IconButton(tooltip: 'Clear Plan Deadline', icon: const Icon(Icons.close, size: 16), onPressed: () => setS(() => expiresAtIso = null)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: DateTime.tryParse(discExpiresAtIso ?? '') ?? DateTime.now().add(const Duration(days: 15)),
                                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                                lastDate: DateTime.now().add(const Duration(days: 3650)),
                              );
                              if (picked != null) setS(() => discExpiresAtIso = '${picked.toIso8601String().split('T').first}T23:59:59Z');
                            },
                            icon: const Icon(Icons.local_offer_outlined, size: 16),
                            label: Text('Discount Ends: ${fmtDateShort(discExpiresAtIso)}', overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        if (discExpiresAtIso != null)
                          IconButton(tooltip: 'Clear Discount Deadline', icon: const Icon(Icons.close, size: 16), onPressed: () => setS(() => discExpiresAtIso = null)),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: TextField(controller: supportCtrl, decoration: complianceInputDecoration(ctx, 'Support Level'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: summaryCtrl, decoration: complianceInputDecoration(ctx, 'Version Change Summary *'))),
                      ]),
                      const SizedBox(height: 8),
                      Wrap(spacing: 12, children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [Checkbox(value: isRecommended, onChanged: (v) => setS(() => isRecommended = v ?? false)), const Text('Recommended')]),
                        Row(mainAxisSize: MainAxisSize.min, children: [Checkbox(value: exclusiveZone, onChanged: (v) => setS(() => exclusiveZone = v ?? false)), const Text('Exclusive Zone')]),
                        Row(mainAxisSize: MainAxisSize.min, children: [Checkbox(value: isUnlimitedStudents, onChanged: (v) => setS(() => isUnlimitedStudents = v ?? false)), const Text('Unlimited Users Capacity')]),
                      ]),
                      const Divider(height: 20),
                      Text('Dynamic Plan Features (Full CRUD — Custom per Plan)', style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(flex: 2, child: TextField(controller: newFeatNameCtrl, decoration: complianceInputDecoration(ctx, 'Feature Name (e.g. Custom White-label Domain)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: newFeatValCtrl, decoration: complianceInputDecoration(ctx, 'Value / Badge (opt)'))),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () {
                            final n = newFeatNameCtrl.text.trim();
                            if (n.isEmpty) return;
                            setS(() {
                              customFeatures.add({
                                'feature_name': n,
                                'feature_value': newFeatValCtrl.text.trim(),
                                'is_included': true,
                                'sort_order': (customFeatures.length + 1) * 10,
                              });
                              newFeatNameCtrl.clear();
                              newFeatValCtrl.clear();
                            });
                          },
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Add Feature'),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      for (var i = 0; i < customFeatures.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: customFeatures[i]['is_included'] != false,
                                onChanged: (v) => setS(() => customFeatures[i]['is_included'] = v ?? true),
                              ),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  initialValue: '${customFeatures[i]['feature_name'] ?? ''}',
                                  decoration: const InputDecoration(labelText: 'Feature Name', isDense: true),
                                  onChanged: (v) => customFeatures[i]['feature_name'] = v,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextFormField(
                                  initialValue: '${customFeatures[i]['feature_value'] ?? ''}',
                                  decoration: const InputDecoration(labelText: 'Value (opt)', isDense: true),
                                  onChanged: (v) => customFeatures[i]['feature_value'] = v,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove Feature',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                                onPressed: () => setS(() => customFeatures.removeAt(i)),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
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
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton.icon(
                onPressed: () async {
                  try {
                    int? parseOptInt(String raw) {
                      final t = raw.trim();
                      return t.isEmpty ? null : int.tryParse(t);
                    }
                    double? parseOptDbl(String raw) {
                      final t = raw.trim();
                      return t.isEmpty ? null : double.tryParse(t);
                    }

                    final maxUsers = isUnlimitedStudents ? null : parseOptInt(stuCtrl.text);
                    final maxTea = parseOptInt(teaCtrl.text);
                    final maxSto = parseOptInt(stoCtrl.text);
                    final maxInst = parseOptInt(instCtrl.text);
                    final revVal = parseOptDbl(revCtrl.text);
                    final taxVal = parseOptDbl(taxCtrl.text);
                    final trialDays = parseOptInt(trialCtrl.text);
                    final graceDays = parseOptInt(graceCtrl.text);
                    final supLvl = supportCtrl.text.trim().isEmpty ? null : supportCtrl.text.trim();
                    final cleanCustomFeatures = [
                      for (var i = 0; i < customFeatures.length; i++)
                        if ('${customFeatures[i]['feature_name'] ?? ''}'.trim().isNotEmpty)
                          {
                            'feature_name': '${customFeatures[i]['feature_name']}'.trim(),
                            'feature_value': '${customFeatures[i]['feature_value'] ?? ''}'.trim(),
                            'is_included': customFeatures[i]['is_included'] != false,
                            'sort_order': (i + 1) * 10,
                          }
                    ];
                    final benefitsList = cleanCustomFeatures
                        .where((f) => f['is_included'] == true)
                        .map((f) => '${f['feature_value']}'.isNotEmpty ? '${f['feature_name']} (${f['feature_value']})' : '${f['feature_name']}')
                        .toList();
                    final pfList = [
                      for (final f in _featuresCatalog)
                        {
                          'feature_key': f['feature_key'],
                          'is_enabled': f['value_type'] == 'limit' ? true : enabledFeatures.contains(f['feature_key']),
                          'limit_value': f['feature_key'] == 'limit.max_students'
                              ? (isUnlimitedStudents ? 999999 : maxUsers)
                              : (f['feature_key'] == 'limit.max_teachers'
                                  ? maxTea
                                  : (f['feature_key'] == 'limit.max_storage_mb' ? maxSto : null)),
                        }
                    ];
                    final actUsdVal = planCurrency == 'USD' ? (double.tryParse(actPrimCtrl.text) ?? 0) : (double.tryParse(actUsdCtrl.text) ?? 0);
                    final curUsdVal = planCurrency == 'USD' ? (double.tryParse(curPrimCtrl.text) ?? 0) : (double.tryParse(curUsdCtrl.text) ?? 0);
                    await ApiService().post('/platform/subscriptions/plans', {
                      if (isEdit) 'plan_id': existing['id'],
                      'name': nameCtrl.text.trim(),
                      'code': codeCtrl.text.trim(),
                      'plan_type': planType,
                      'market_region': marketRegion,
                      'currency': planCurrency,
                      'country_name': countryNameCtrl.text.trim().isEmpty ? null : countryNameCtrl.text.trim(),
                      'country_code': countryCodeCtrl.text.trim().isEmpty ? null : countryCodeCtrl.text.trim().toUpperCase(),
                      'actual_price': planCurrency == 'INR' ? (double.tryParse(actInrCtrl.text) ?? 0) : (double.tryParse(actPrimCtrl.text) ?? 0),
                      'current_price': planCurrency == 'INR' ? (double.tryParse(curInrCtrl.text) ?? 0) : (double.tryParse(curPrimCtrl.text) ?? 0),
                      'description': descCtrl.text.trim(),
                      'offer_text': offerCtrl.text.trim().isEmpty ? null : offerCtrl.text.trim(),
                      'actual_price_inr': double.tryParse(actInrCtrl.text) ?? 0,
                      'current_price_inr': double.tryParse(curInrCtrl.text) ?? 0,
                      'actual_price_usd': actUsdVal,
                      'current_price_usd': curUsdVal,
                      'tax_rate_pct': taxVal,
                      'default_revenue_share_pct': revVal,
                      'trial_days': trialDays,
                      'grace_period_days': graceDays,
                      'max_institutes': maxInst,
                      'max_students': maxUsers,
                      'is_unlimited_students': isUnlimitedStudents,
                      'max_teachers': maxTea,
                      'max_users': maxUsers,
                      'max_storage_mb': maxSto,
                      'support_level': supLvl,
                      'exclusive_zone_eligible': exclusiveZone,
                      'is_recommended': isRecommended,
                      'is_active': existing?['is_active'] != false,
                      'expires_at': expiresAtIso,
                      'discount_expires_at': discExpiresAtIso,
                      'custom_features': cleanCustomFeatures,
                      'benefits': benefitsList.isNotEmpty ? benefitsList : enabledFeatures.toList(),
                      'features': benefitsList.isNotEmpty ? benefitsList : enabledFeatures.toList(),
                      'plan_features': pfList,
                      'change_summary': summaryCtrl.text.trim().isEmpty ? 'Updated yearly plan' : summaryCtrl.text.trim(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                  }
                },
                icon: const Icon(Icons.save_rounded, size: 17),
                label: const Text('Save & Version Plan'),
              ),
            ],
          );
        },
      ),
    );
    if (saved == true) {
      if (mounted) showPlatformToast(context, 'Yearly plan, pricing & features saved.');
      _load();
    }
  }

  Future<void> _openStudentTierDialog({Map<String, dynamic>? existing, String? preselectedPlanId}) async {
    if (_plans.isEmpty) return;
    String planId = '${existing?['plan_id'] ?? preselectedPlanId ?? _plans.first['id']}';
    final codeCtrl = TextEditingController(text: '${existing?['tier_code'] ?? ''}');
    final labelCtrl = TextEditingController(text: '${existing?['tier_label'] ?? ''}');
    final maxStuCtrl = TextEditingController(text: '${existing?['max_students'] ?? 2000}');
    final actInrCtrl = TextEditingController(text: '${existing?['actual_price_inr'] ?? 69990}');
    final curInrCtrl = TextEditingController(text: '${existing?['current_price_inr'] ?? 49990}');
    final actUsdCtrl = TextEditingController(text: '${existing?['actual_price_usd'] ?? 999}');
    final curUsdCtrl = TextEditingController(text: '${existing?['current_price_usd'] ?? 699}');
    final offerCtrl = TextEditingController(text: '${existing?['offer_text'] ?? ''}');
    final sortCtrl = TextEditingController(text: '${existing?['sort_order'] ?? 10}');
    bool isUnlimited = existing?['is_unlimited'] == true;
    bool isActive = existing?['is_active'] != false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 540),
          title: Text(existing != null ? 'Edit Users Pricing Tier' : 'Add Users Capacity Pricing Tier', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSearchableDropdown<String>(
                    label: 'Partner Plan *',
                    value: _plans.any((p) => '${p['id']}' == planId) ? planId : '${_plans.first['id']}',
                    items: _plans.map((p) => '${p['id']}').toList(),
                    itemLabel: (id) {
                      final m = _plans.firstWhere((e) => '${e['id']}' == id, orElse: () => {});
                      return '${m['name'] ?? id} (${m['code'] ?? ''})';
                    },
                    compact: false,
                    pinAllOption: false,
                    onChanged: (v) => setS(() => planId = v ?? planId),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: labelCtrl, decoration: complianceInputDecoration(ctx, 'Tier Label * (e.g. Up to 2,000 Users)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: codeCtrl, decoration: complianceInputDecoration(ctx, 'Tier Code (e.g. users_2000)'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: maxStuCtrl, enabled: !isUnlimited, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Users'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: sortCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Sort Order'))),
                    const SizedBox(width: 8),
                    Checkbox(value: isUnlimited, onChanged: (v) => setS(() {
                      isUnlimited = v ?? false;
                      if (isUnlimited && labelCtrl.text.trim().isEmpty) labelCtrl.text = 'Unlimited Users';
                      if (isUnlimited && codeCtrl.text.trim().isEmpty) codeCtrl.text = 'users_unlimited';
                    })),
                    const Text('Unlimited'),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: actInrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Actual Price (INR) *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: curInrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Current Price (INR) *'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: actUsdCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Actual Price (USD) *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: curUsdCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Current Price (USD) *'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: offerCtrl, decoration: complianceInputDecoration(ctx, 'Offer Label (optional)'))),
                    const SizedBox(width: 8),
                    Checkbox(value: isActive, onChanged: (v) => setS(() => isActive = v ?? true)),
                    const Text('Active'),
                  ]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                try {
                  await ApiService().post('/platform/subscriptions/student-tiers', {
                    if (existing?['id'] != null) 'tier_id': existing!['id'],
                    'plan_id': planId,
                    if (codeCtrl.text.trim().isNotEmpty) 'tier_code': codeCtrl.text.trim(),
                    if (labelCtrl.text.trim().isNotEmpty) 'tier_label': labelCtrl.text.trim(),
                    if (!isUnlimited) 'max_students': int.tryParse(maxStuCtrl.text.trim()) ?? 2000,
                    'is_unlimited': isUnlimited,
                    'actual_price_inr': double.tryParse(actInrCtrl.text.trim()) ?? 0,
                    'current_price_inr': double.tryParse(curInrCtrl.text.trim()) ?? 0,
                    'actual_price_usd': double.tryParse(actUsdCtrl.text.trim()) ?? 0,
                    'current_price_usd': double.tryParse(curUsdCtrl.text.trim()) ?? 0,
                    'offer_text': offerCtrl.text.trim(),
                    'sort_order': int.tryParse(sortCtrl.text.trim()) ?? 10,
                    'is_active': isActive,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Save Tier'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted) showPlatformToast(context, 'Student capacity tier saved.');
      _load();
    }
  }

  Future<void> _deleteStudentTier(Map<String, dynamic> t) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Tier "${t['tier_label']}"?',
      message: 'Remove student capacity tier pricing from ${t['plan_name'] ?? t['plan_code']}.',
      confirmLabel: 'Delete Tier',
    );
    if (!ok) return;
    try {
      await ApiService().delete('/platform/subscriptions/student-tiers/${t['id']}');
      if (mounted) showPlatformToast(context, 'Student tier removed.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deletePlanVersion(Map<String, dynamic> v) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Version v${v['version_number']}?',
      message: 'Delete audit snapshot for ${v['plan_code']}.',
      confirmLabel: 'Delete Version',
    );
    if (!ok) return;
    try {
      await ApiService().delete('/platform/subscriptions/plan-versions/${v['id']}');
      if (mounted) showPlatformToast(context, 'Version snapshot deleted.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openCouponDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final codeCtrl = TextEditingController(text: '${existing?['code'] ?? ''}');
    final titleCtrl = TextEditingController(text: '${existing?['title'] ?? ''}');
    final descCtrl = TextEditingController(text: '${existing?['description'] ?? ''}');
    final valCtrl = TextEditingController(text: '${existing?['discount_value'] ?? 10}');
    final valUsdCtrl = TextEditingController(text: '${existing?['discount_value_usd'] ?? 10}');
    final capInrCtrl = TextEditingController(text: '${existing?['max_discount_inr'] ?? ''}');
    final capUsdCtrl = TextEditingController(text: '${existing?['max_discount_usd'] ?? ''}');
    final minInrCtrl = TextEditingController(text: '${existing?['min_order_amount_inr'] ?? 0}');
    final minUsdCtrl = TextEditingController(text: '${existing?['min_order_amount_usd'] ?? 0}');
    final maxRedCtrl = TextEditingController(text: '${existing?['max_redemptions'] ?? ''}');
    final validUntilCtrl = TextEditingController(text: '${existing?['valid_until'] ?? ''}'.split('T').first);
    String discType = '${existing?['discount_type'] ?? 'percent'}';
    String region = '${existing?['applicable_region'] ?? 'all'}';
    bool isActive = existing?['is_active'] != false;
    final selectedPlans = <String>{
      for (final p in (existing?['applicable_plan_codes'] as List? ?? [])) p.toString(),
    };

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: const ResponsiveInsetPadding(maxWidth: 640),
          title: Text(isEdit ? 'Edit Coupon • ${existing['code']}' : 'Create Promo Coupon', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: TextField(controller: codeCtrl, textCapitalization: TextCapitalization.characters, decoration: complianceInputDecoration(ctx, 'Coupon Code *', hint: 'PARTNER15'))),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: TextField(controller: titleCtrl, decoration: complianceInputDecoration(ctx, 'Campaign Title *'))),
                  ]),
                  const SizedBox(height: 10),
                  TextField(controller: descCtrl, decoration: complianceInputDecoration(ctx, 'Description / Terms')),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: AppSearchableDropdown<String>(
                        label: 'Discount Type',
                        value: discType,
                        items: const ['percent', 'fixed'],
                        itemLabel: (v) => v == 'percent' ? 'Percentage (%)' : 'Fixed Amount',
                        compact: false,
                        pinAllOption: false,
                        onChanged: (v) => setS(() => discType = v ?? 'percent'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppSearchableDropdown<String>(
                        label: 'Market Region',
                        value: region,
                        items: const ['all', 'india', 'international'],
                        itemLabel: (v) => v == 'all' ? 'All Markets' : (v == 'india' ? 'India (INR)' : 'International (USD)'),
                        compact: false,
                        pinAllOption: false,
                        onChanged: (v) => setS(() => region = v ?? 'all'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: valCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, discType == 'percent' ? 'Discount % *' : 'Flat INR *'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: valUsdCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, discType == 'percent' ? 'Intl % *' : 'Flat USD *'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: capInrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Cap INR (Optional)'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: capUsdCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Cap USD (Optional)'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: minInrCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Min Order INR'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: minUsdCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Min Order USD'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(controller: maxRedCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Max Uses', hint: 'Blank = Unlimited'))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16)),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: DateTime.tryParse(validUntilCtrl.text.trim()) ?? DateTime.now().add(const Duration(days: 30)),
                            firstDate: DateTime.now().subtract(const Duration(days: 365)),
                            lastDate: DateTime.now().add(const Duration(days: 3650)),
                          );
                          if (picked != null) {
                            setS(() => validUntilCtrl.text = picked.toIso8601String().split('T').first);
                          }
                        },
                        icon: const Icon(Icons.calendar_today_outlined, size: 16),
                        label: Text(
                          validUntilCtrl.text.trim().isEmpty ? 'Expiry Date (Optional)' : 'Expires: ${validUntilCtrl.text.trim()}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (validUntilCtrl.text.trim().isNotEmpty)
                      IconButton(
                        tooltip: 'Clear Expiry',
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setS(() => validUntilCtrl.clear()),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  Text('Restrict to Plans (leave empty for all plans)', style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _plans.map((p) {
                      final pc = '${p['code']}';
                      return FilterChip(
                        label: Text('${p['name']}'),
                        selected: selectedPlans.contains(pc),
                        onSelected: (v) => setS(() => v ? selectedPlans.add(pc) : selectedPlans.remove(pc)),
                      );
                    }).toList(),
                  ),
                  Row(children: [Checkbox(value: isActive, onChanged: (v) => setS(() => isActive = v ?? true)), const Text('Active Coupon')]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (codeCtrl.text.trim().isEmpty || titleCtrl.text.trim().isEmpty) return;
                try {
                  final body = {
                    'code': codeCtrl.text.trim().toUpperCase(),
                    'title': titleCtrl.text.trim(),
                    'description': descCtrl.text.trim(),
                    'discount_type': discType,
                    'discount_value': double.tryParse(valCtrl.text.trim()) ?? 10,
                    'discount_value_usd': double.tryParse(valUsdCtrl.text.trim()) ?? 10,
                    if (double.tryParse(capInrCtrl.text.trim()) != null) 'max_discount_inr': double.tryParse(capInrCtrl.text.trim()),
                    if (double.tryParse(capUsdCtrl.text.trim()) != null) 'max_discount_usd': double.tryParse(capUsdCtrl.text.trim()),
                    'min_order_amount_inr': double.tryParse(minInrCtrl.text.trim()) ?? 0,
                    'min_order_amount_usd': double.tryParse(minUsdCtrl.text.trim()) ?? 0,
                    'applicable_region': region,
                    'applicable_plan_codes': selectedPlans.toList(),
                    if (int.tryParse(maxRedCtrl.text.trim()) != null) 'max_redemptions': int.tryParse(maxRedCtrl.text.trim()),
                    if (validUntilCtrl.text.trim().isNotEmpty) 'valid_until': '${validUntilCtrl.text.trim()}T23:59:59Z',
                    'is_active': isActive,
                  };
                  if (isEdit) {
                    await ApiService().put('/platform/subscriptions/coupons/${existing['id']}', body);
                  } else {
                    await ApiService().post('/platform/subscriptions/coupons', body);
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showPlatformToast(ctx, e.toString(), isError: true);
                }
              },
              child: const Text('Save Coupon'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      if (mounted) showPlatformToast(context, 'Coupon saved.');
      _load();
    }
  }

  Future<void> _toggleCoupon(Map<String, dynamic> c) async {
    final next = c['is_active'] != true;
    try {
      await ApiService().patch('/platform/subscriptions/coupons/${c['id']}/status', {'is_active': next});
      if (mounted) showPlatformToast(context, next ? 'Coupon activated.' : 'Coupon paused.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deleteCoupon(Map<String, dynamic> c) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Coupon ${c['code']}?',
      message: 'Remove coupon "${c['title']}" permanently.',
      confirmLabel: 'Delete Coupon',
    );
    if (!ok) return;
    try {
      await ApiService().delete('/platform/subscriptions/coupons/${c['id']}');
      if (mounted) showPlatformToast(context, 'Coupon deleted.');
      _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openPartnerPaymentReconcileDialog(Map<String, dynamic> payment, String initialAction) async {
    String action = initialAction;
    final refCtrl = TextEditingController(text: '${payment['gateway_payment_id'] ?? payment['transaction_ref'] ?? ''}');
    final amtCtrl = TextEditingController(text: '${payment['total_amount'] ?? 0}');
    final reasonCtrl = TextEditingController(text: 'Admin reconciliation from Partner Plans & Billing');
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Reconcile ${payment['transaction_ref'] ?? ''}'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSearchableDropdown<String>(
                  label: 'Action',
                  value: action,
                  items: const ['verify', 'fail', 'refund', 'partial_refund'],
                  itemLabel: (v) => v == 'verify' ? 'Verify & Activate Partner' : (v == 'fail' ? 'Mark Failed' : (v == 'refund' ? 'Full Refund' : 'Partial Refund')),
                  compact: false,
                  pinAllOption: false,
                  onChanged: (v) => setS(() => action = v ?? 'verify'),
                ),
                const SizedBox(height: 10),
                if (action == 'verify') ...[
                  TextField(controller: refCtrl, decoration: complianceInputDecoration(ctx, 'Gateway / UTR Reference')),
                  const SizedBox(height: 10),
                ],
                if (action == 'partial_refund') ...[
                  TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Partial Refund Amount')),
                  const SizedBox(height: 10),
                ],
                TextField(controller: reasonCtrl, decoration: complianceInputDecoration(ctx, 'Audit Reason')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, {
                'action': action,
                if (refCtrl.text.trim().isNotEmpty) 'reference': refCtrl.text.trim(),
                if (action == 'partial_refund') 'refund_amount': double.tryParse(amtCtrl.text.trim()) ?? 0.0,
                'reason': reasonCtrl.text.trim(),
              }),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    if (payload == null) return;
    try {
      await ApiService().post('/v1/admin/partners/payments/${payment['id']}/reconcile', payload);
      if (mounted) showMasterToast(context, 'Partner payment (${payload['action']}) processed.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _openPartnerPaymentUpsertDialog({Map<String, dynamic>? existing}) async {
    String appId = '${existing?['application_id'] ?? (_partnerApps.isNotEmpty ? _partnerApps.first['id'] : '')}';
    String method = '${existing?['payment_method'] ?? 'upi'}'.toLowerCase();
    String status = '${existing?['status'] ?? 'pending'}'.toLowerCase();
    String planCode = '${existing?['plan_code'] ?? ''}';
    final gwCtrl = TextEditingController(text: '${existing?['gateway_name'] ?? 'manual'}');
    final refCtrl = TextEditingController(text: '${existing?['gateway_payment_id'] ?? existing?['gateway_order_id'] ?? ''}');
    final baseCtrl = TextEditingController(text: '${existing?['base_amount'] ?? 0}');
    final taxCtrl = TextEditingController(text: '${existing?['tax_amount'] ?? 0}');
    final totalCtrl = TextEditingController(text: '${existing?['total_amount'] ?? 0}');
    final noteCtrl = TextEditingController(text: '${existing?['failure_reason'] ?? existing?['refund_reason'] ?? ''}');

    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? 'Add Partner Payment Entry' : 'Edit ${existing['transaction_ref']}'),
          content: SizedBox(
            width: 470,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (existing == null && _partnerApps.isNotEmpty) ...[
                    AppSearchableDropdown<String>(
                      label: 'Application *',
                      value: _partnerApps.any((a) => '${a['id']}' == appId) ? appId : '${_partnerApps.first['id']}',
                      items: _partnerApps.map((a) => '${a['id']}').toList(),
                      itemLabel: (id) {
                        final m = _partnerApps.firstWhere((e) => '${e['id']}' == id, orElse: () => {});
                        return '${m['application_code'] ?? id} • ${m['applicant_name'] ?? m['full_name'] ?? ''}';
                      },
                      compact: false,
                      pinAllOption: false,
                      onChanged: (v) => setS(() => appId = v ?? appId),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(children: [
                    Expanded(
                      child: AppSearchableDropdown<String>(
                        label: 'Method',
                        value: method,
                        items: const ['upi', 'card', 'netbanking', 'bank_transfer', 'razorpay'],
                        itemLabel: (v) => v.toUpperCase(),
                        compact: false,
                        pinAllOption: false,
                        onChanged: (v) => setS(() => method = v ?? 'upi'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppSearchableDropdown<String>(
                        label: 'Status',
                        value: status,
                        items: const ['pending', 'initiated', 'successful', 'failed', 'refunded', 'partially_refunded'],
                        itemLabel: (v) => v,
                        compact: false,
                        pinAllOption: false,
                        onChanged: (v) => setS(() => status = v ?? 'pending'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: gwCtrl, decoration: complianceInputDecoration(ctx, 'Gateway Name'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: refCtrl, decoration: complianceInputDecoration(ctx, 'Gateway / UTR Ref'))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: baseCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Base'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: taxCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Tax'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: totalCtrl, keyboardType: TextInputType.number, decoration: complianceInputDecoration(ctx, 'Total *'))),
                  ]),
                  const SizedBox(height: 8),
                  TextField(controller: noteCtrl, decoration: complianceInputDecoration(ctx, 'Notes / Failure / Refund Reason')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, {
                if (appId.isNotEmpty) 'application_id': appId,
                if (planCode.isNotEmpty) 'plan_code': planCode,
                'payment_method': method,
                'gateway_name': gwCtrl.text.trim(),
                if (refCtrl.text.trim().isNotEmpty) 'gateway_payment_id': refCtrl.text.trim(),
                'base_amount': double.tryParse(baseCtrl.text.trim()) ?? 0.0,
                'tax_amount': double.tryParse(taxCtrl.text.trim()) ?? 0.0,
                'total_amount': double.tryParse(totalCtrl.text.trim()) ?? 0.0,
                'status': status,
                if (noteCtrl.text.trim().isNotEmpty) 'failure_reason': noteCtrl.text.trim(),
              }),
              child: const Text('Save Payment'),
            ),
          ],
        ),
      ),
    );
    if (payload == null) return;
    try {
      if (existing != null && '${existing['id'] ?? ''}'.isNotEmpty) {
        await ApiService().put('/v1/admin/partners/payments/${existing['id']}', payload);
      } else {
        await ApiService().post('/v1/admin/partners/payments', payload);
      }
      if (mounted) showMasterToast(context, 'Partner payment entry saved.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    }
  }

  Future<void> _deletePartnerPayment(Map<String, dynamic> p) async {
    final ok = await showPlatformConfirmDialog(
      context,
      title: 'Delete Payment ${p['transaction_ref']}?',
      message: 'Remove partner payment ledger entry permanently.',
      confirmLabel: 'Delete Payment',
    );
    if (!ok) return;
    try {
      await ApiService().delete('/v1/admin/partners/payments/${p['id']}');
      if (mounted) showPlatformToast(context, 'Partner payment deleted.');
      await _load();
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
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
    final otherPlans = _plans.where((x) => '${x['id']}' != '${p['id']}' && x['is_active'] != false).toList();
    final attachedCount = (p['institutes_count'] as num?)?.toInt() ?? 0;
    String? reassignId = otherPlans.isNotEmpty ? '${otherPlans.first['id']}' : null;
    bool forceDelete = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Delete Plan "${p['name']}"?', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  attachedCount > 0
                      ? 'This plan currently has $attachedCount attached partner subscription(s). Reassign them to another plan before deleting, or force-delete.'
                      : 'This plan will be permanently removed from the catalog.',
                  style: GoogleFonts.dmSans(fontSize: 13),
                ),
                if (attachedCount > 0 && otherPlans.isNotEmpty && !forceDelete) ...[
                  const SizedBox(height: 12),
                  AppSearchableDropdown<String>(
                    label: 'Reassign Attached Subscriptions To',
                    value: reassignId ?? '${otherPlans.first['id']}',
                    items: otherPlans.map((e) => '${e['id']}').toList(),
                    itemLabel: (id) {
                      final match = otherPlans.firstWhere((e) => '${e['id']}' == id, orElse: () => {});
                      return '${match['name'] ?? id} (${match['code'] ?? ''})';
                    },
                    compact: false,
                    pinAllOption: false,
                    onChanged: (v) => setS(() => reassignId = v),
                  ),
                ],
                if (attachedCount > 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Checkbox(value: forceDelete, onChanged: (v) => setS(() => forceDelete = v ?? false)),
                      const Expanded(child: Text('Force delete without reassigning', style: TextStyle(fontSize: 12.5))),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete Plan'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      final q = <String>[
        if (forceDelete) 'force=true',
        if (!forceDelete && attachedCount > 0 && reassignId != null)
          'reassign_plan_id=${Uri.encodeComponent(reassignId!)}',
      ];
      final suffix = q.isEmpty ? '' : '?${q.join('&')}';
      await ApiService().delete('/platform/subscriptions/plans/${p['id']}$suffix');
      if (mounted) showPlatformToast(context, 'Plan deleted cleanly.');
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
                    if (ref.read(platformAuthProvider).canReadModule('institutes'))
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
                    if (_canCreateSubs) ...[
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
      tabBar: Builder(builder: (context) {
        final visibleTabs = _visibleSubsTabs();
        if (visibleTabs.isNotEmpty && !visibleTabs.contains(_tabCtrl.index)) {
          final fallback = visibleTabs.first;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _tabCtrl.index != fallback) {
              context.go(_subsRoutes[fallback]);
            }
          });
        }
        return PlatformTabBar(
          controller: _tabCtrl,
          visibleIndices: visibleTabs,
          onTap: (idx) {
            if (idx >= 0 && idx < _subsRoutes.length) {
              syncAdminTabUrl('/platform/subscriptions', idx);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) context.go(_subsRoutes[idx]);
              });
            }
          },
          tabs: [
            const PlatformTabItem('Yearly Plans & Tiers'),
            const PlatformTabItem('Partner Subscriptions'),
            const PlatformTabItem('Invoices & Ledger'),
            PlatformTabItem('Coupons (${_coupons.length})'),
          ],
        );
      }),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: _tabCtrl,
        children: [
          _buildPlansTab(isDark, primary),
          _buildInstituteSubscriptionsTab(filteredSubs, isDark, primary),
          _buildBillingTab(filteredInvoices, filteredPayments, isDark, primary),
          _buildCouponsTab(isDark, primary),
        ],
      ),
    );
  }

  Widget _buildKpiStrip(Color primary) {
    final arr = (_subKpis['arr_inr'] as num?) ?? 0;
    final active = (_subKpis['active_count'] as num?)?.toInt() ?? 0;
    final total = (_subKpis['total_subscriptions'] as num?)?.toInt() ?? _subs.length;
    final trial = (_subKpis['trial_count'] as num?)?.toInt() ?? 0;
    final exp7 = (_subKpis['trials_expiring_7d'] as num?)?.toInt() ?? 0;
    final collected = (_billKpis['collected_inr'] as num?) ?? 0;
    final outstanding = (_billKpis['outstanding_inr'] as num?) ?? 0;
    final overdue = (_billKpis['overdue_inr'] as num?) ?? 0;
    final partnerSettled = _partnerPayments
        .where((p) => '${p['status']}'.toLowerCase() == 'successful')
        .fold<double>(0, (s, p) => s + ((p['total_amount'] as num?) ?? 0).toDouble());
    final pendingPartnerVerify = _partnerPayments
        .where((p) => '${p['status']}'.toLowerCase().contains('pending'))
        .length;

    return LayoutBuilder(
      builder: (ctx, c) {
        final cols = c.maxWidth >= 1150 ? 5 : (c.maxWidth >= 700 ? 3 : 1);
        final w = cols == 1 ? c.maxWidth : (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            SizedBox(width: w, child: PlatformKpiCard(label: 'Annual Contract Value (ARR)', value: formatInr(arr), sublabel: 'Yearly-only partner billing', icon: Icons.trending_up_rounded, color: primary)),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Active Subscriptions', value: '$active / $total', sublabel: '$trial in trial • $exp7 expiring ≤7d', icon: Icons.school_rounded, color: const Color(0xFF3B82F6))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Settled Revenue & Fees', value: formatInr(collected + partnerSettled), sublabel: '$pendingPartnerVerify partner txns pending', icon: Icons.payments_rounded, color: const Color(0xFF10B981))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Open / Overdue A/R', value: formatInr(outstanding), sublabel: '${formatInr(overdue)} overdue (${_billKpis['overdue_count'] ?? 0})', icon: Icons.receipt_long_rounded, color: overdue > 0 ? const Color(0xFFEF4444) : const Color(0xFFF59E0B))),
            SizedBox(width: w, child: PlatformKpiCard(label: 'Plans & Coupons', value: '${_plans.length} Plans', sublabel: '${_coupons.where((e) => e['is_active'] == true).length} active coupons • ${_planVersions.length} versions', icon: Icons.local_offer_outlined, color: const Color(0xFF8B5CF6))),
          ],
        );
      },
    );
  }

  Widget _buildPlansTab(bool isDark, Color primary) {
    final lookupState = ref.watch(platformLookupsProvider);
    final rawPlanCatOpts = lookupState.optionsFor('PLAN_TYPE');
    final planCategoryOpts = rawPlanCatOpts.isNotEmpty
        ? rawPlanCatOpts
        : const [
            PlatformLookupItem(id: 'partner', code: 'partner', label: 'Partner Plan'),
            PlatformLookupItem(id: 'erp', code: 'erp', label: 'ERP Subscription'),
            PlatformLookupItem(id: 'mail', code: 'mail', label: 'Mail Server Subscription'),
          ];
    final visiblePlans = _plans.where((p) {
      if (_planCatalogFilter == 'all') return true;
      return '${p['plan_type'] ?? 'partner'}'.toLowerCase() == _planCatalogFilter;
    }).toList();

    final allStudentTiers = <Map<String, dynamic>>[
      for (final p in visiblePlans)
        for (final t in (p['student_tiers'] as List<dynamic>? ?? []))
          if (t is Map)
            {
              ...Map<String, dynamic>.from(t),
              'plan_id': p['id'],
              'plan_name': p['name'],
              'plan_code': p['code'],
            },
    ];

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
                ChoiceChip(selected: _planCatalogFilter == 'all', label: Text('All Yearly Plans (${_plans.length})'), onSelected: (_) => setState(() => _planCatalogFilter = 'all')),
                for (final opt in planCategoryOpts)
                  ChoiceChip(
                    selected: _planCatalogFilter == opt.code.trim().toLowerCase(),
                    label: Text(opt.label),
                    onSelected: (_) => setState(() => _planCatalogFilter = opt.code.trim().toLowerCase()),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(selected: _marketRegion == 'india', label: const Text('India (INR)'), onSelected: (_) => setState(() => _marketRegion = 'india')),
                ChoiceChip(selected: _marketRegion == 'international', label: const Text('International (USD)'), onSelected: (_) => setState(() => _marketRegion = 'international')),
                ChoiceChip(selected: _plansViewMode == 'grid', label: const Text('Grid'), onSelected: (_) => setState(() => _plansViewMode = 'grid')),
                ChoiceChip(selected: _plansViewMode == 'cards', label: const Text('Cards'), onSelected: (_) => setState(() => _plansViewMode = 'cards')),
                ChoiceChip(selected: _plansViewMode == 'tiers', label: Text('Users Tiers (${allStudentTiers.length})'), onSelected: (_) => setState(() => _plansViewMode = 'tiers')),
                ChoiceChip(selected: _plansViewMode == 'versions', label: Text('History (${_planVersions.length})'), onSelected: (_) => setState(() => _plansViewMode = 'versions')),
                ChoiceChip(selected: _plansViewMode == 'matrix', label: const Text('Matrix'), onSelected: (_) => setState(() => _plansViewMode = 'matrix')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _plansViewMode == 'tiers'
              ? CommonGrid<Map<String, dynamic>>(
                  title: 'Users-Capacity Yearly Pricing Tiers (2,000 / 5,000 / 10,000 / Unlimited)',
                  items: allStudentTiers,
                  itemKey: (t) => '${t['id'] ?? '${t['plan_code']}_${t['tier_code']}'}',
                  loading: _loading,
                  onRefresh: _load,
                  searchMatcher: (t) => '${t['plan_name']} ${t['plan_code']} ${t['tier_label']} ${t['tier_code']}',
                  extraCommandActions: [
                    if (_canCreateSubs)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _openStudentTierDialog(),
                        icon: Icons.add_rounded,
                        label: 'Add Users Tier',
                      ),
                  ],
                  columns: [
                    CommonGridColumn(
                      label: 'Partner Plan',
                      width: 195,
                      cellBuilder: (t) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${t['plan_name'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${t['plan_code'] ?? ''}', style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Users Capacity',
                      width: 185,
                      cellBuilder: (t) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${t['tier_label'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(t['is_unlimited'] == true ? 'UNLIMITED USERS' : 'Max ${t['max_students'] ?? 0} users', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'India Yearly (Actual vs Curr)',
                      width: 225,
                      cellBuilder: (t) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(children: [
                            Text(formatInr(t['actual_price_inr'] as num?), style: const TextStyle(decoration: TextDecoration.lineThrough, fontSize: 11.5, color: Colors.grey)),
                            const SizedBox(width: 6),
                            Text(formatInr(t['current_price_inr'] as num?), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ]),
                          Text('${((t['discount_pct_inr'] as num?) ?? 0).toStringAsFixed(0)}% Off • Yearly', style: const TextStyle(fontSize: 11, color: Color(0xFF10B981), fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Intl Yearly (Actual vs Curr)',
                      width: 215,
                      cellBuilder: (t) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(children: [
                            Text(_formatUsd(t['actual_price_usd'] as num?), style: const TextStyle(decoration: TextDecoration.lineThrough, fontSize: 11.5, color: Colors.grey)),
                            const SizedBox(width: 6),
                            Text(_formatUsd(t['current_price_usd'] as num?), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ]),
                          Text('${((t['discount_pct_usd'] as num?) ?? 0).toStringAsFixed(0)}% Off • Yearly', style: const TextStyle(fontSize: 11, color: Color(0xFF3B82F6), fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    CommonGridColumn(
                      label: 'Status',
                      width: 100,
                      cellBuilder: (t) => PlatformStatusBadge(t['is_active'] != false ? 'active' : 'suspended'),
                    ),
                    CommonGridColumn(
                      label: 'Actions',
                      width: 120,
                      cellBuilder: (t) => Row(mainAxisSize: MainAxisSize.min, children: [
                        if (_canUpdateSubs)
                          IconButton(tooltip: 'Edit Tier', icon: const Icon(Icons.edit_outlined, size: 17), onPressed: () => _openStudentTierDialog(existing: t)),
                        if (_canDeleteSubs)
                          IconButton(tooltip: 'Delete Tier', icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)), onPressed: () => _deleteStudentTier(t)),
                      ]),
                    ),
                  ],
                  mobileCardBuilder: (ctx, t) => PlatformSectionCard(
                    title: '${t['plan_name']} • ${t['tier_label']}',
                    subtitle: 'INR ${formatInr(t['current_price_inr'] as num?)} | USD ${_formatUsd(t['current_price_usd'] as num?)} / yr',
                    trailing: [PlatformStatusBadge(t['is_active'] != false ? 'active' : 'suspended')],
                    child: Wrap(spacing: 8, children: [
                      if (_canUpdateSubs)
                        PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _openStudentTierDialog(existing: t), icon: Icons.edit_outlined, label: 'Edit'),
                      if (_canDeleteSubs)
                        PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _deleteStudentTier(t), icon: Icons.delete_outline, label: 'Delete'),
                    ]),
                  ),
                )
              : _plansViewMode == 'versions'
                  ? CommonGrid<Map<String, dynamic>>(
                      title: 'Immutable Plan Version History (${_planVersions.length})',
                      items: _planVersions,
                      itemKey: (v) => '${v['id'] ?? '${v['plan_code']}_${v['version_number']}'}',
                      onRefresh: _load,
                      searchMatcher: (v) => '${v['plan_code']} ${v['change_summary']}',
                      columns: [
                        CommonGridColumn(label: 'Plan Code', width: 200, cellBuilder: (v) => Text('${v['plan_code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12))),
                        CommonGridColumn(label: 'Version', width: 100, cellBuilder: (v) => _tag('v${v['version_number']}', primary)),
                        CommonGridColumn(label: 'Change Summary', width: 340, cellBuilder: (v) => Text('${v['change_summary'] ?? 'Updated configuration'}')),
                        CommonGridColumn(label: 'Recorded At', width: 200, cellBuilder: (v) => Text('${v['created_at'] ?? '-'}'.split('.').first)),
                        if (_canDeleteSubs)
                          CommonGridColumn(
                            label: 'Action',
                            width: 90,
                            cellBuilder: (v) => IconButton(
                              tooltip: 'Delete Version Entry',
                              icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)),
                              onPressed: () => _deletePlanVersion(v),
                            ),
                          ),
                      ],
                      mobileCardBuilder: (ctx, v) => ListTile(
                        title: Text('${v['plan_code']} • v${v['version_number']}'),
                        subtitle: Text('${v['change_summary'] ?? ''} • ${v['created_at'] ?? ''}'),
                        trailing: _canDeleteSubs
                            ? IconButton(icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)), onPressed: () => _deletePlanVersion(v))
                            : null,
                      ),
                    )
                  : _plansViewMode == 'grid'
                      ? CommonGrid<Map<String, dynamic>>(
                          title: 'Yearly Partner Licensing Plans (${visiblePlans.length})',
                          items: visiblePlans,
                          itemKey: (p) => '${p['id'] ?? p['code']}',
                          enableSelection: true,
                          loading: _loading,
                          onRefresh: _load,
                          searchMatcher: (p) => '${p['name']} ${p['code']} ${p['plan_type']} ${p['description']}',
                          extraCommandActions: [
                            if (_canCreateSubs)
                              PlatformPageHeader.primaryButton(
                                onPressed: () => _openPlanDialog(),
                                icon: Icons.add_rounded,
                                label: 'Create Yearly Plan',
                              ),
                          ],
                          bulkActions: (bCtx, selected) => [
                            if (_canUpdateSubs) ...[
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
                            ],
                            if (_canDeleteSubs)
                              PlatformPageHeader.primaryButton(
                                onPressed: () => _bulkPlansAction(selected, 'delete'),
                                icon: Icons.delete_outline,
                                label: 'Delete (${selected.length})',
                                color: const Color(0xFFEF4444),
                              ),
                          ],
                          columns: [
                            CommonGridColumn(
                              label: 'Plan & Version',
                              width: 225,
                              compare: (a, b) => '${a['name']}'.compareTo('${b['name']}'),
                              cellBuilder: (p) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text('${p['name']} • v${p['version_number'] ?? 1}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('${p['code']} • ${'${p['plan_type'] ?? 'partner'}'.toUpperCase()}',
                                      style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary)),
                                ],
                              ),
                            ),
                            CommonGridColumn(
                              label: 'Market & Yearly Rate',
                              width: 245,
                              compare: (a, b) {
                                final k = _marketRegion == 'international' ? 'effective_price_usd' : 'effective_price_inr';
                                return ((a[k] as num?) ?? (a['current_price_inr'] as num?) ?? 0)
                                    .compareTo((b[k] as num?) ?? (b['current_price_inr'] as num?) ?? 0);
                              },
                              cellBuilder: (p) {
                                final isIntl = _marketRegion == 'international';
                                final pCurr = '${p['currency'] ?? 'INR'}'.toUpperCase();
                                final useCustomIntlCurr = isIntl && pCurr != 'INR' && ((p['actual_price'] as num?) ?? 0) > 0;
                                final dispCurr = useCustomIntlCurr ? pCurr : (isIntl ? 'USD' : 'INR');
                                final act = useCustomIntlCurr
                                    ? ((p['actual_price'] as num?) ?? 0)
                                    : ((p[isIntl ? 'actual_price_usd' : 'actual_price_inr'] as num?) ?? 0);
                                final cur = useCustomIntlCurr
                                    ? ((p['effective_current_price'] as num?) ?? (p['current_price'] as num?) ?? 0)
                                    : ((p[isIntl ? 'effective_price_usd' : 'effective_price_inr'] as num?) ?? (p[isIntl ? 'current_price_usd' : 'current_price_inr'] as num?) ?? 0);
                                final disc = useCustomIntlCurr
                                    ? ((p['effective_discount_pct'] as num?) ?? 0)
                                    : ((p[isIntl ? 'usd_discount_percent' : 'discount_percent'] as num?) ?? 0);
                                final discExpired = p['is_discount_expired'] == true;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(children: [
                                      if (act > cur)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: Text(_formatMoney(act, currency: dispCurr), style: const TextStyle(decoration: TextDecoration.lineThrough, fontSize: 11.5, color: Colors.grey)),
                                        ),
                                      Text('${_formatMoney(cur, currency: dispCurr)} / yr', style: const TextStyle(fontWeight: FontWeight.w800)),
                                    ]),
                                    Text(
                                      discExpired
                                          ? 'Discount Deadline Passed (Real Price)'
                                          : (disc > 0 ? '${disc.toStringAsFixed(0)}% Off • ${'${p['market_region'] ?? 'all'}'.toUpperCase()}${p['country_name'] != null ? ' (${p['country_name']})' : ''}' : '${'${p['market_region'] ?? 'all'}'.toUpperCase()} Yearly'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: discExpired ? const Color(0xFFF59E0B) : const Color(0xFF10B981), fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                );
                              },
                            ),
                            CommonGridColumn(
                              label: 'Capacity & Limits',
                              width: 195,
                              cellBuilder: (p) {
                                final parts = <String>[];
                                if (p['max_institutes'] != null) parts.add('${p['max_institutes']} inst');
                                final uCount = p['max_users'] ?? p['max_students'];
                                if (p['is_unlimited_students'] == true) {
                                  parts.add('Unlimited Users');
                                } else if (uCount != null) {
                                  parts.add('$uCount Users');
                                }
                                return Text(parts.isEmpty ? 'Not Specified' : parts.join(' • '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12));
                              },
                            ),
                            CommonGridColumn(
                              label: 'GST & RevShare',
                              width: 150,
                              cellBuilder: (p) {
                                final tax = p['tax_rate_pct'];
                                final rev = p['default_revenue_share_pct'];
                                final parts = <String>[
                                  if (tax != null) 'GST $tax%',
                                  if (rev != null) 'Rev $rev%',
                                ];
                                return Text(
                                  parts.isEmpty ? '—' : parts.join(' • '),
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                );
                              },
                            ),
                            CommonGridColumn(
                              label: 'Partners',
                              width: 80,
                              compare: (a, b) => ((a['institutes_count'] as num?) ?? 0).compareTo((b['institutes_count'] as num?) ?? 0),
                              cellBuilder: (p) => Text('${p['institutes_count'] ?? 0}'),
                            ),
                            CommonGridColumn(
                              label: 'Status / Deadline',
                              width: 145,
                              cellBuilder: (p) {
                                final exp = '${p['expires_at'] ?? ''}'.split('T').first;
                                final isExpired = p['is_expired'] == true;
                                return Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    PlatformStatusBadge(isExpired ? 'expired' : (p['is_active'] != false ? 'active' : 'suspended')),
                                    if (exp.isNotEmpty)
                                      Text('Ends: $exp', style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                                  ],
                                );
                              },
                            ),
                            CommonGridColumn(
                              label: 'Actions',
                              width: 190,
                              cellBuilder: (p) {
                                final active = p['is_active'] != false;
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_canUpdateSubs)
                                      IconButton(tooltip: 'Edit Yearly Plan & Tiers', icon: const Icon(Icons.edit_outlined, size: 17), onPressed: () => _openPlanDialog(existing: p)),
                                    if (_canCreateSubs) ...[
                                      IconButton(tooltip: 'Add Users Tier', icon: const Icon(Icons.groups_outlined, size: 17, color: Color(0xFF3B82F6)), onPressed: () => _openStudentTierDialog(preselectedPlanId: '${p['id']}')),
                                      IconButton(tooltip: 'Clone Plan', icon: const Icon(Icons.copy_rounded, size: 17), onPressed: () => _clonePlan(p)),
                                    ],
                                    if (_canUpdateSubs)
                                      IconButton(tooltip: active ? 'Pause Plan' : 'Activate Plan', icon: Icon(active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 17), onPressed: () => _togglePlanStatus(p)),
                                    if (_canDeleteSubs)
                                      IconButton(tooltip: 'Delete Unused Plan', icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)), onPressed: () => _deletePlan(p)),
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
    final isExpired = p['is_expired'] == true;
    final active = p['is_active'] != false && !isExpired;
    final isIntl = _marketRegion == 'international';
    final pCurr = '${p['currency'] ?? 'INR'}'.toUpperCase();
    final useCustomIntlCurr = isIntl && pCurr != 'INR' && ((p['actual_price'] as num?) ?? 0) > 0;
    final dispCurr = useCustomIntlCurr ? pCurr : (isIntl ? 'USD' : 'INR');
    final actPrice = useCustomIntlCurr
        ? ((p['actual_price'] as num?) ?? 0)
        : ((p[isIntl ? 'actual_price_usd' : 'actual_price_inr'] as num?) ?? 0);
    final curPrice = useCustomIntlCurr
        ? ((p['effective_current_price'] as num?) ?? (p['current_price'] as num?) ?? 0)
        : ((p[isIntl ? 'effective_price_usd' : 'effective_price_inr'] as num?) ?? (p[isIntl ? 'current_price_usd' : 'current_price_inr'] as num?) ?? (p['price_per_year'] as num?) ?? 0);
    final discPct = useCustomIntlCurr
        ? ((p['effective_discount_pct'] as num?) ?? 0)
        : ((p[isIntl ? 'usd_discount_percent' : 'discount_percent'] as num?) ?? 0);
    final customFeats = (p['custom_features'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final pFeatures = (p['plan_features'] as List<dynamic>? ?? []).whereType<Map>().toList();
    final revShare = p['default_revenue_share_pct'];
    final uCount = p['max_users'] ?? p['max_students'];
    final isUnlimUsers = p['is_unlimited_students'] == true;
    final maxInstVal = p['max_institutes'];
    final descTxt = '${p['description'] ?? ''}'.trim();
    final isPopular = p['is_recommended'] == true || '${p['code']}'.toLowerCase().contains('premium');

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
                    Text('${p['name']} • v${p['version_number'] ?? 1}', style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700)),
                    Text(
                      '${p['code']} • ${'${p['market_region'] ?? 'all'}'.toUpperCase()}${p['country_name'] != null ? ' (${p['country_name']})' : ''}',
                      style: GoogleFonts.jetBrainsMono(fontSize: 11, color: primary, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              PlatformStatusBadge(isExpired ? 'expired' : (active ? 'active' : 'suspended')),
            ],
          ),
          if (discPct > 0 || '${p['offer_text'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFF10B981).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
              child: Text(
                discPct > 0 ? 'Save ${discPct.toStringAsFixed(0)}% Yearly' : '${p['offer_text']}',
                style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF059669)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (actPrice > curPrice)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(_formatMoney(actPrice, currency: dispCurr), style: GoogleFonts.outfit(fontSize: 16, color: Colors.grey, decoration: TextDecoration.lineThrough)),
                ),
              Text(_formatMoney(curPrice, currency: dispCurr), style: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w800, color: primary)),
              const SizedBox(width: 4),
              Text('/ year', style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
            ],
          ),
          if (descTxt.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(descTxt, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
          ],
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
                if (isUnlimUsers)
                  _tag('Unlimited Users', const Color(0xFF6366F1))
                else if (uCount is num && uCount > 0)
                  _tag('Up to $uCount Users', const Color(0xFF6366F1)),
                if (maxInstVal is num && maxInstVal > 0)
                  _tag('$maxInstVal Institutes', const Color(0xFF06B6D4)),
                if (revShare != null && (revShare as num) > 0)
                  _tag('$revShare% RevShare', const Color(0xFF10B981)),
                if ('${p['expires_at'] ?? ''}'.isNotEmpty)
                  _tag('Plan Ends ${'${p['expires_at']}'.split('T').first}', const Color(0xFFEF4444)),
                if ('${p['discount_expires_at'] ?? ''}'.isNotEmpty)
                  _tag('Offer Ends ${'${p['discount_expires_at']}'.split('T').first}', const Color(0xFFF59E0B)),
              ],
            ),
          ),
          const Divider(height: 20),
          if (customFeats.isNotEmpty)
            ...customFeats.take(6).map((cf) {
              final on = cf['is_included'] != false;
              final fv = '${cf['feature_value'] ?? ''}'.trim();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2.5),
                child: Row(
                  children: [
                    Icon(on ? Icons.check_circle_rounded : Icons.cancel_outlined, size: 15, color: on ? const Color(0xFF10B981) : Colors.grey),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        fv.isNotEmpty ? '${cf['feature_name']} ($fv)' : '${cf['feature_name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(fontSize: 12, color: on ? null : Colors.grey),
                      ),
                    ),
                  ],
                ),
              );
            })
          else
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
              if (_canUpdateSubs)
                PlatformPageHeader.secondaryButton(context: context, onPressed: () => _openPlanDialog(existing: p), icon: Icons.edit_outlined, label: 'Edit'),
              if (_canCreateSubs)
                PlatformPageHeader.secondaryButton(context: context, onPressed: () => _clonePlan(p), icon: Icons.copy_rounded, label: 'Clone'),
              if (_canUpdateSubs)
                IconButton(
                  tooltip: active ? 'Archive / Pause Plan' : 'Activate Plan',
                  icon: Icon(active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 20),
                  onPressed: () => _togglePlanStatus(p),
                ),
              if (_canDeleteSubs)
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
      ...(cycleOpts.isNotEmpty
          ? cycleOpts.where((e) => e.toLowerCase() != 'monthly')
          : const ['yearly', 'trial']),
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
        if (_canUpdateSubs) ...[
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
              if (_canUpdateSubs) ...[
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
              ],
              if (_canViewSubsTab(2))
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
              if (ref.read(platformAuthProvider).canReadModule('institutes'))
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
            if (_canUpdateSubs)
              PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _transitionSub(s), icon: Icons.sync_alt, label: 'Manage'),
            if (ref.read(platformAuthProvider).canReadModule('institutes'))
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
            ChoiceChip(selected: _billingSubView == 0, label: Text('GST Invoices & Dunning (${filteredInvoices.length})'), onSelected: (_) => setState(() => _billingSubView = 0)),
            ChoiceChip(selected: _billingSubView == 1, label: Text('Subscription Webhooks (${filteredPayments.length})'), onSelected: (_) => setState(() => _billingSubView = 1)),
            ChoiceChip(selected: _billingSubView == 2, label: Text('Partner Onboarding Ledger (${_partnerPayments.length})'), onSelected: (_) => setState(() => _billingSubView = 2)),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _billingSubView == 2
              ? _buildPartnerLedgerGrid(isDark, primary)
              : _billingSubView == 0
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
                    if (_canUpdateSubs) ...[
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
                    ],
                    if (_canDeleteSubs)
                      PlatformPageHeader.primaryButton(
                        onPressed: () => _bulkInvoicesAction(selected, 'delete'),
                        icon: Icons.delete_outline,
                        label: 'Delete (${selected.length})',
                        color: const Color(0xFFEF4444),
                      ),
                  ],
                  extraCommandActions: [
                    if (_canCreateSubs)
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
                            if (_canUpdateSubs) ...[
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
                            ],
                            if (_canDeleteSubs)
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
                    child: (i['status'] != 'paid' && _canUpdateSubs)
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

  Widget _buildPartnerLedgerGrid(bool isDark, Color primary) {
    final visible = _partnerPayments.where((p) {
      if (_partnerPaymentStatusFilter == 'all') return true;
      return '${p['status'] ?? ''}'.toLowerCase() == _partnerPaymentStatusFilter;
    }).toList();

    return CommonGrid<Map<String, dynamic>>(
      title: 'Partner Onboarding Payments & Settlement Ledger (${visible.length})',
      items: visible,
      loading: _loading,
      itemKey: (p) => '${p['id'] ?? p['transaction_ref']}',
      onRefresh: _load,
      searchHint: 'Search txn ref, app code, applicant, coupon, gateway ref...',
      searchMatcher: (p) =>
          '${p['transaction_ref']} ${p['application_code']} ${p['applicant_name']} ${p['coupon_code']} ${p['gateway_payment_id']} ${p['payment_method']} ${p['status']}',
      extraCommandActions: [
        if (_canCreateSubs)
          PlatformPageHeader.primaryButton(
            onPressed: () => _openPartnerPaymentUpsertDialog(),
            icon: Icons.add_rounded,
            label: 'Add Payment Entry',
          ),
      ],
      extraCommandFilters: [
        SizedBox(
          width: 210,
          child: AppSearchableDropdown<String>(
            value: _partnerPaymentStatusFilter,
            label: 'Payment Status',
            items: const ['all', 'pending', 'pending_verification', 'successful', 'failed', 'refunded', 'partially_refunded'],
            itemLabel: (v) => v == 'all' ? 'All Payments' : v.replaceAll('_', ' ').toUpperCase(),
            onChanged: (v) {
              setState(() => _partnerPaymentStatusFilter = v ?? 'all');
              _load();
            },
          ),
        ),
      ],
      columns: [
        CommonGridColumn(
          label: 'Txn Ref & Applicant',
          width: 230,
          cellBuilder: (p) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${p['transaction_ref'] ?? '-'}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700, fontSize: 12)),
              Text('${p['application_code'] ?? '-'} • ${p['applicant_name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Plan & Users Tier',
          width: 175,
          cellBuilder: (p) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${p['plan_code'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              Text('${p['student_tier_code'] ?? 'yearly'} • ${(p['region_market'] ?? 'india').toString().toUpperCase()}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        CommonGridColumn(
          label: 'Gateway & Coupon',
          width: 195,
          cellBuilder: (p) {
            final coupon = '${p['coupon_code'] ?? ''}'.trim();
            final cur = '${p['currency'] ?? 'INR'}';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${p['payment_method'] ?? '-'} (${p['gateway_name'] ?? '-'})'.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
                Text(
                  coupon.isNotEmpty
                      ? 'Coupon $coupon (-${_formatMoney(p['coupon_discount_amount'] as num?, currency: cur)})'
                      : 'Ref: ${p['gateway_payment_id'] ?? p['gateway_order_id'] ?? 'N/A'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: coupon.isNotEmpty ? const Color(0xFF10B981) : Colors.grey),
                ),
              ],
            );
          },
        ),
        CommonGridColumn(
          label: 'Total Amount',
          width: 145,
          compare: (a, b) => ((a['total_amount'] as num?) ?? 0).compareTo((b['total_amount'] as num?) ?? 0),
          cellBuilder: (p) {
            final cur = '${p['currency'] ?? 'INR'}';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(_formatMoney(p['total_amount'] as num?, currency: cur), style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('Base ${_formatMoney(p['base_amount'] as num?, currency: cur)}', style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
              ],
            );
          },
        ),
        CommonGridColumn(label: 'Status', sortKey: 'status', width: 135, cellBuilder: (p) => PlatformStatusBadge('${p['status'] ?? 'pending'}')),
        CommonGridColumn(
          label: 'Actions',
          width: 280,
          cellBuilder: (p) {
            final status = '${p['status'] ?? 'pending'}'.toLowerCase();
            return Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                if (_canUpdateSubs) ...[
                  if (status != 'successful' && status != 'refunded') ...[
                    FilledButton.tonalIcon(
                      onPressed: () => _openPartnerPaymentReconcileDialog(p, 'verify'),
                      icon: const Icon(Icons.verified_rounded, size: 14),
                      label: const Text('Verify', style: TextStyle(fontSize: 11)),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    ),
                    IconButton(tooltip: 'Mark Failed', icon: const Icon(Icons.close_rounded, size: 17, color: Color(0xFFEF4444)), onPressed: () => _openPartnerPaymentReconcileDialog(p, 'fail')),
                  ] else if (status == 'successful')
                    IconButton(tooltip: 'Record Refund', icon: const Icon(Icons.replay_rounded, size: 17, color: Color(0xFFF59E0B)), onPressed: () => _openPartnerPaymentReconcileDialog(p, 'refund')),
                  IconButton(tooltip: 'Edit Entry', icon: const Icon(Icons.edit_outlined, size: 17), onPressed: () => _openPartnerPaymentUpsertDialog(existing: p)),
                ],
                if (_canDeleteSubs)
                  IconButton(tooltip: 'Delete Entry', icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)), onPressed: () => _deletePartnerPayment(p)),
              ],
            );
          },
        ),
      ],
      mobileCardBuilder: (ctx, p) => PlatformSectionCard(
        title: '${p['transaction_ref']} • ${_formatMoney(p['total_amount'] as num?, currency: '${p['currency'] ?? 'INR'}')}',
        subtitle: '${p['application_code']} (${p['applicant_name'] ?? ''}) • ${p['payment_method']}',
        trailing: [PlatformStatusBadge('${p['status'] ?? 'pending'}')],
        child: Wrap(spacing: 8, children: [
          if ('${p['status']}'.toLowerCase() != 'successful' && _canUpdateSubs)
            PlatformPageHeader.primaryButton(onPressed: () => _openPartnerPaymentReconcileDialog(p, 'verify'), icon: Icons.verified_rounded, label: 'Verify'),
          if (_canUpdateSubs)
            PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _openPartnerPaymentUpsertDialog(existing: p), icon: Icons.edit_outlined, label: 'Edit'),
        ]),
      ),
    );
  }

  Widget _buildCouponsTab(bool isDark, Color primary) {
    final visible = _coupons.where((c) {
      if (_couponRegionFilter == 'all') return true;
      return '${c['applicable_region'] ?? 'all'}'.toLowerCase() == _couponRegionFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(selected: _couponRegionFilter == 'all', label: Text('All Coupons (${_coupons.length})'), onSelected: (_) => setState(() => _couponRegionFilter = 'all')),
            ChoiceChip(selected: _couponRegionFilter == 'india', label: const Text('India Only'), onSelected: (_) => setState(() => _couponRegionFilter = 'india')),
            ChoiceChip(selected: _couponRegionFilter == 'international', label: const Text('International Only'), onSelected: (_) => setState(() => _couponRegionFilter = 'international')),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: CommonGrid<Map<String, dynamic>>(
            title: 'Promotional Coupons & Discount Codes (${visible.length})',
            items: visible,
            itemKey: (c) => '${c['id'] ?? c['code']}',
            loading: _loading,
            onRefresh: _load,
            searchMatcher: (c) => '${c['code']} ${c['title']} ${c['description']} ${c['applicable_region']}',
            extraCommandActions: [
              if (_canCreateSubs)
                PlatformPageHeader.primaryButton(
                  onPressed: () => _openCouponDialog(),
                  icon: Icons.add_rounded,
                  label: 'Create Coupon',
                ),
            ],
            columns: [
              CommonGridColumn(
                label: 'Coupon Code',
                width: 175,
                cellBuilder: (c) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: primary.withValues(alpha: 0.3)),
                  ),
                  child: Text('${c['code']}', style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w800, color: primary, fontSize: 12.5)),
                ),
              ),
              CommonGridColumn(
                label: 'Campaign Title',
                width: 240,
                cellBuilder: (c) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${c['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${c['description'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              CommonGridColumn(
                label: 'Discount',
                width: 165,
                cellBuilder: (c) {
                  final isPct = '${c['discount_type']}' == 'percent';
                  final val = c['discount_value'];
                  final valUsd = c['discount_value_usd'];
                  return Text(
                    isPct ? '$val% Off' : '${formatInr(val as num?)} / ${_formatUsd(valUsd as num?)}',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF10B981)),
                  );
                },
              ),
              CommonGridColumn(
                label: 'Market & Plans',
                width: 170,
                cellBuilder: (c) {
                  final plans = (c['applicable_plan_codes'] as List? ?? []).join(', ');
                  return Text(
                    '${'${c['applicable_region'] ?? 'all'}'.toUpperCase()}${plans.isNotEmpty ? ' • $plans' : ' • All Plans'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  );
                },
              ),
              CommonGridColumn(
                label: 'Usage',
                width: 110,
                cellBuilder: (c) => Text('${c['redeemed_count'] ?? 0} / ${c['max_redemptions'] ?? '∞'}', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              CommonGridColumn(
                label: 'Status',
                width: 105,
                cellBuilder: (c) => PlatformStatusBadge(c['is_active'] != false ? 'active' : 'suspended'),
              ),
              CommonGridColumn(
                label: 'Actions',
                width: 145,
                cellBuilder: (c) {
                  final on = c['is_active'] != false;
                  return Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_canUpdateSubs) ...[
                      IconButton(tooltip: 'Edit Coupon', icon: const Icon(Icons.edit_outlined, size: 17), onPressed: () => _openCouponDialog(existing: c)),
                      IconButton(tooltip: on ? 'Pause Coupon' : 'Activate Coupon', icon: Icon(on ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 17), onPressed: () => _toggleCoupon(c)),
                    ],
                    if (_canDeleteSubs)
                      IconButton(tooltip: 'Delete Coupon', icon: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFEF4444)), onPressed: () => _deleteCoupon(c)),
                  ]);
                },
              ),
            ],
            mobileCardBuilder: (ctx, c) => PlatformSectionCard(
              title: '${c['code']} • ${c['title']}',
              subtitle: '${c['discount_type'] == 'percent' ? '${c['discount_value']}% Off' : formatInr(c['discount_value'] as num?)} • Used: ${c['redeemed_count'] ?? 0}',
              trailing: [PlatformStatusBadge(c['is_active'] != false ? 'active' : 'suspended')],
              child: Wrap(spacing: 8, children: [
                if (_canUpdateSubs)
                  PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _openCouponDialog(existing: c), icon: Icons.edit_outlined, label: 'Edit'),
                if (_canDeleteSubs)
                  PlatformPageHeader.secondaryButton(context: ctx, onPressed: () => _deleteCoupon(c), icon: Icons.delete_outline, label: 'Delete'),
              ]),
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
