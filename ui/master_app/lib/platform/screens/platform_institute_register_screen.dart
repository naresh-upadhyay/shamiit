import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';
import '../platform_providers.dart';

import 'platform_compliance_dialogs.dart';

class PlatformInstituteRegisterScreen extends ConsumerStatefulWidget {
  const PlatformInstituteRegisterScreen({super.key});

  @override
  ConsumerState<PlatformInstituteRegisterScreen> createState() =>
      _PlatformInstituteRegisterScreenState();
}

class _PlatformInstituteRegisterScreenState
    extends ConsumerState<PlatformInstituteRegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _udiseCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityStateCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _instituteEmailCtrl = TextEditingController();

  final _adminNameCtrl = TextEditingController();
  final _adminEmailCtrl = TextEditingController();
  final _adminPhoneCtrl = TextEditingController();
  final _ownerPasswordCtrl = TextEditingController();
  final _billingEmailCtrl = TextEditingController();

  final _domainCtrl = TextEditingController();
  final _primaryColorCtrl = TextEditingController(text: '#10B981');

  int _currentStep = 0;
  bool _obscurePassword = true;
  String _instituteType = 'Regional Network';
  String _board = 'IN-NORTH';
  String _academicYear = '2026-27';
  String _planCode = 'growth_partner';
  String _billingCycle = 'trial';
  bool _seedDemoData = true;
  bool _sendRenewalReminders = true;
  bool _showAdvancedModules = false;

  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _featuresCatalog = [];
  List<Map<String, dynamic>> _agreements = [];
  final Set<String> _acceptedAgreements = {};
  final Map<String, bool> _featureOverrides = {};

  Map<String, dynamic>? _availability;
  String _lastCheckedName = '';
  String _lastCheckedCode = '';
  String _lastCheckedDomain = '';
  bool _checkingAvail = false;
  bool _submitting = false;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _loadMetadata();
    _nameCtrl.addListener(_onIdentityInputChanged);
    _codeCtrl.addListener(_onIdentityInputChanged);
    _domainCtrl.addListener(_onIdentityInputChanged);
  }

  void _onIdentityInputChanged() {
    if (!mounted) return;
    if (_availability != null &&
        (_nameCtrl.text.trim().toLowerCase() != _lastCheckedName ||
            _codeCtrl.text.trim().toUpperCase() != _lastCheckedCode ||
            _domainCtrl.text.trim().toLowerCase() != _lastCheckedDomain)) {
      setState(() => _availability = null);
    } else {
      setState(() {});
    }
  }

  Future<void> _loadMetadata() async {
    try {
      final subRes = await ApiService().get('/platform/subscriptions', useCache: false);
      if (subRes['success'] == true && subRes['data'] is Map) {
        final d = subRes['data'] as Map;
        final p = (d['plans'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) => (e['plan_type'] ?? 'erp') == 'erp')
            .toList();
        final cat = (d['features_catalog'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() {
            _plans = p;
            _featuresCatalog = cat;
            if (p.isNotEmpty) {
              _planCode = p.first['code'].toString();
            }
          });
        }
      }
      final compRes = await ApiService().get('/platform/compliance', useCache: false);
      if (compRes['success'] == true && compRes['data'] is Map) {
        final ags = (compRes['data']['agreements'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted) {
          setState(() {
            _agreements = ags;
            for (final a in ags) {
              if (a['is_mandatory'] == true && a['id'] != null) {
                _acceptedAgreements.add(a['id'].toString());
              }
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<bool> _checkAvailability({bool showToast = true}) async {
    final name = _nameCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    final dom = _domainCtrl.text.trim();
    setState(() => _checkingAvail = true);
    try {
      final res = await ApiService().get(
        '/platform/institutes/availability',
        query: {
          if (name.isNotEmpty) 'name': name,
          if (code.isNotEmpty) 'institute_code': code,
          if (dom.isNotEmpty) 'custom_domain': dom,
          if (_adminEmailCtrl.text.trim().isNotEmpty) 'owner_email': _adminEmailCtrl.text.trim(),
        },
        useCache: false,
      );
      if (res['success'] == true && res['data'] is Map && mounted) {
        final d = Map<String, dynamic>.from(res['data'] as Map);
        var effectiveCode = code;
        var effectiveDom = dom;
        if (effectiveCode.isEmpty && d['suggested_code'] != null) {
          effectiveCode = '${d['suggested_code']}';
          _codeCtrl.text = effectiveCode;
        }
        if (effectiveDom.isEmpty && d['suggested_domain'] != null) {
          effectiveDom = '${d['suggested_domain']}';
          _domainCtrl.text = effectiveDom;
        }
        setState(() {
          _availability = d;
          _lastCheckedName = name.toLowerCase();
          _lastCheckedCode = effectiveCode.toUpperCase();
          _lastCheckedDomain = effectiveDom.toLowerCase();
        });
        final allOk = d['name_available'] == true &&
            d['code_available'] == true &&
            d['domain_available'] == true &&
            effectiveDom.isNotEmpty;
        if (!allOk && showToast) {
          final conflictErr = _availabilityErrorSummary(d);
          if (conflictErr.isNotEmpty) {
            showPlatformToast(context, conflictErr, isError: true);
          }
        }
        return allOk;
      }
      return false;
    } catch (e) {
      if (showToast && mounted) {
        showPlatformToast(context, 'Availability check failed: $e', isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _checkingAvail = false);
    }
  }

  String _availabilityErrorSummary(Map<String, dynamic> d) {
    final parts = <String>[];
    if (d['domain_available'] == false) {
      final msg = '${d['domain_conflict_message'] ?? ''}'.trim();
      final owner = '${d['domain_conflict_name'] ?? ''}'.trim();
      parts.add(
        msg.isNotEmpty
            ? msg
            : (owner.isNotEmpty
                ? 'Domain "${_domainCtrl.text.trim()}" is already assigned to "$owner".'
                : 'Domain "${_domainCtrl.text.trim()}" is already assigned to another organization.'),
      );
    }
    if (d['name_available'] == false) {
      final owner = '${d['name_conflict_name'] ?? ''}'.trim();
      parts.add(
        owner.isNotEmpty
            ? 'Organization name "${_nameCtrl.text.trim()}" is already taken ($owner).'
            : 'Partner Organization Name is already taken.',
      );
    }
    if (d['code_available'] == false) {
      final owner = '${d['code_conflict_name'] ?? ''}'.trim();
      parts.add(
        owner.isNotEmpty
            ? 'Partner Code "${_codeCtrl.text.trim()}" is already assigned to "$owner".'
            : 'Partner Code is already in use.',
      );
    }
    return parts.join(' ');
  }

  Future<void> _goToStep(int targetStep) async {
    if (targetStep == _currentStep || targetStep < 0 || targetStep > 3) return;
    if (targetStep < _currentStep) {
      setState(() => _currentStep = targetStep);
      return;
    }
    // Moving forward from Step 1 requires valid required fields AND verified available domain
    if (_currentStep == 0 && targetStep > 0) {
      if (_nameCtrl.text.trim().isEmpty || !_instituteEmailCtrl.text.trim().contains('@')) {
        _formKey.currentState?.validate();
        showPlatformToast(
          context,
          'Enter Partner Organization Name and a valid Official Company Email first.',
          isError: true,
        );
        return;
      }
      final stale = _availability == null ||
          _domainCtrl.text.trim().isEmpty ||
          _nameCtrl.text.trim().toLowerCase() != _lastCheckedName ||
          _codeCtrl.text.trim().toUpperCase() != _lastCheckedCode ||
          _domainCtrl.text.trim().toLowerCase() != _lastCheckedDomain;
      final ok = stale ? await _checkAvailability(showToast: true) : (_availability!['name_available'] == true && _availability!['code_available'] == true && _availability!['domain_available'] == true && _domainCtrl.text.trim().isNotEmpty);
      if (!mounted) return;
      if (!ok) {
        if (!stale && _availability != null) {
          final msg = _availabilityErrorSummary(_availability!);
          if (msg.isNotEmpty) {
            showPlatformToast(context, msg, isError: true);
          }
        }
        return;
      }
    }
    if (_currentStep <= 1 && targetStep > 1) {
      if (_adminNameCtrl.text.trim().isEmpty || !_adminEmailCtrl.text.trim().contains('@')) {
        setState(() => _currentStep = 1);
        _formKey.currentState?.validate();
        showPlatformToast(
          context,
          'Complete Partner Owner Full Name and Official Email in Step 2 first.',
          isError: true,
        );
        return;
      }
      final initialPw = _ownerPasswordCtrl.text.trim();
      if (initialPw.isNotEmpty && initialPw.length < 8) {
        setState(() => _currentStep = 1);
        showPlatformToast(
          context,
          'Initial Owner Password must be at least 8 characters long (or leave blank).',
          isError: true,
        );
        return;
      }
    }
    if (mounted) setState(() => _currentStep = targetStep);
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onIdentityInputChanged);
    _codeCtrl.removeListener(_onIdentityInputChanged);
    _domainCtrl.removeListener(_onIdentityInputChanged);
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _udiseCtrl.dispose();
    _addressCtrl.dispose();
    _cityStateCtrl.dispose();
    _phoneCtrl.dispose();
    _instituteEmailCtrl.dispose();
    _adminNameCtrl.dispose();
    _adminEmailCtrl.dispose();
    _adminPhoneCtrl.dispose();
    _ownerPasswordCtrl.dispose();
    _billingEmailCtrl.dispose();
    _domainCtrl.dispose();
    _primaryColorCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _selectedPlan {
    for (final p in _plans) {
      if ('${p['code']}'.toLowerCase() == _planCode.toLowerCase()) return p;
    }
    return _plans.isNotEmpty ? _plans.first : null;
  }

  Color get _brandColor {
    final hex = _primaryColorCtrl.text.trim().replaceFirst('#', '');
    if (hex.length == 6) {
      final v = int.tryParse('FF$hex', radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFF10B981);
  }

  String get _defaultRootDomain {
    final host = Uri.base.host.trim().toLowerCase();
    if (host.isEmpty || host == 'localhost' || host == '127.0.0.1') {
      return 'shamiit.com';
    }
    return host.replaceFirst(
      RegExp(r'^(www|master|platform|partners?|saas|edu|academic)\.'),
      '',
    );
  }

  String get _computedSlug {
    if (_domainCtrl.text.trim().isNotEmpty) return _domainCtrl.text.trim();
    final raw = _nameCtrl.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final slug = raw.isEmpty ? 'new-domain' : raw;
    return '$slug.$_defaultRootDomain';
  }

  String _generateStrongPassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghijkmnopqrstuvwxyz';
    const digits = '23456789';
    const syms = '@#!%*';
    const all = '$upper$lower$digits$syms';
    final rng = Random.secure();
    final chars = <String>[
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      syms[rng.nextInt(syms.length)],
      for (int i = 0; i < 8; i++) all[rng.nextInt(all.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty || !_instituteEmailCtrl.text.contains('@')) {
      setState(() => _currentStep = 0);
      showPlatformToast(context, 'Complete Partner Organization Name and Official Company Email in Step 1.', isError: true);
      return;
    }
    if (_adminNameCtrl.text.trim().isEmpty || !_adminEmailCtrl.text.contains('@')) {
      setState(() => _currentStep = 1);
      showPlatformToast(context, 'Complete Partner Owner Full Name and Official Email in Step 2.', isError: true);
      return;
    }
    final initialPw = _ownerPasswordCtrl.text.trim();
    if (initialPw.isNotEmpty && initialPw.length < 8) {
      setState(() => _currentStep = 1);
      showPlatformToast(context, 'Initial Owner Password must be at least 8 characters long (or leave blank).', isError: true);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? true)) {
      showPlatformToast(context, 'Please complete the highlighted required fields.', isError: true);
      return;
    }
    final missingMandatory = _agreements.any(
      (a) => a['is_mandatory'] == true && !_acceptedAgreements.contains('${a['id']}'),
    );
    if (missingMandatory) {
      setState(() => _currentStep = 3);
      showPlatformToast(context, 'Mandatory Partner & DPDP disclosures must be acknowledged before provisioning.', isError: true);
      return;
    }

    setState(() => _submitting = true);
    try {
      final overrides = _featureOverrides.entries
          .map((e) => {'feature_key': e.key, 'is_enabled': e.value, 'reason': 'Initial partner onboarding configuration'})
          .toList();
      final plan = _selectedPlan;
      final res = await ApiService().post('/platform/institutes/register', {
        'name': _nameCtrl.text.trim(),
        'institute_code': _codeCtrl.text.trim().isEmpty ? null : _codeCtrl.text.trim().toUpperCase(),
        'address': [_addressCtrl.text.trim(), _cityStateCtrl.text.trim()].where((x) => x.isNotEmpty).join(', '),
        'phone': _phoneCtrl.text.trim(),
        'institute_email': _instituteEmailCtrl.text.trim(),
        'board': _board,
        'admin_name': _adminNameCtrl.text.trim(),
        'admin_email': _adminEmailCtrl.text.trim(),
        'admin_phone': _adminPhoneCtrl.text.trim(),
        if (initialPw.isNotEmpty) 'owner_password': initialPw,
        'plan_code': _planCode,
        'billing_cycle': _billingCycle,
        'custom_domain': _domainCtrl.text.trim().isEmpty ? null : _domainCtrl.text.trim(),
        'branding': {
          'primary_color': _primaryColorCtrl.text.trim().isEmpty ? '#10B981' : _primaryColorCtrl.text.trim(),
          'partner_type': _instituteType,
        },
        'academic_config': {
          'fiscal_year': _academicYear,
          'region': _board,
          'gst_number': _udiseCtrl.text.trim(),
          'legal_name': _nameCtrl.text.trim(),
          'max_institutes_quota': plan?['max_institutes'] ?? 25,
          'max_students_quota': plan?['max_students'] ?? 15000,
          'revenue_share_pct': plan?['default_revenue_share_pct'] ?? 15.0,
          'billing_email': _billingEmailCtrl.text.trim(),
          'seed_demo_data': _seedDemoData,
          'send_renewal_reminders': _sendRenewalReminders,
        },
        'feature_overrides': overrides,
        'agreement_ids_accepted': _acceptedAgreements.toList(),
      });
      if (res['success'] == true && res['data'] is Map) {
        setState(() => _result = Map<String, dynamic>.from(res['data'] as Map));
        if (mounted) showPlatformToast(context, 'Partner organization onboarded & activation invite dispatched!');
      } else {
        if (mounted) showPlatformToast(context, (res['detail'] ?? 'Registration failed').toString(), isError: true);
      }
    } catch (e) {
      if (mounted) showPlatformToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lookups = ref.watch(platformLookupsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    final boardOpts = resolveLookupOptions(lookups, 'PARTNER_REGION', const [
      {'code': 'IN-NORTH', 'label': 'India North'},
      {'code': 'IN-SOUTH', 'label': 'India South'},
      {'code': 'IN-WEST', 'label': 'India West'},
      {'code': 'IN-EAST', 'label': 'India East'},
      {'code': 'GLOBAL', 'label': 'International / Global'},
    ]);
    final yearOpts = resolveLookupOptions(lookups, 'ACADEMIC_YEAR', const [
      {'code': '2026-27', 'label': 'FY 2026-27'},
      {'code': '2025-26', 'label': 'FY 2025-26'},
      {'code': '2027-28', 'label': 'FY 2027-28'},
    ]);
    final cycleOpts = resolveLookupOptions(lookups, 'BILLING_CYCLE', const [
      {'code': 'trial', 'label': 'Free Trial'},
      {'code': 'monthly', 'label': 'Monthly'},
      {'code': 'yearly', 'label': 'Yearly'},
    ]);
    final colorPresets = resolveLookupOptions(lookups, 'THEME_COLOR_PRESET', const [
      {'code': '#10B981', 'label': 'Emerald Green'},
      {'code': '#059669', 'label': 'Forest Green'},
      {'code': '#0EA5E9', 'label': 'Sky Blue'},
      {'code': '#3B82F6', 'label': 'Royal Blue'},
      {'code': '#6366F1', 'label': 'Indigo'},
      {'code': '#F59E0B', 'label': 'Amber Gold'},
    ]);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformPageHeader(
            eyebrow: 'B2B PARTNER ONBOARDING ENGINE',
            title: 'Onboard & Invite Platform Partner',
            subtitle: 'Allocates Partner Organization quotas (max institutes & students), provisions white-label Partner Portal domain, binds reseller billing, and sends a 72h activation invite.',
            icon: Icons.add_business_rounded,
            actions: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/institutes'),
                icon: Icons.arrow_back_rounded,
                label: 'Back to Partners',
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_result != null)
            _buildSuccessLaunchpad(context, primary, isDark)
          else
            LayoutBuilder(
              builder: (ctx, c) {
                final wizard = Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildStepperBar(isDark, primary),
                      const SizedBox(height: 14),
                      if (_currentStep == 0) _buildStep1Identity(boardOpts, isDark, primary),
                      if (_currentStep == 1) _buildStep2Admins(isDark, primary),
                      if (_currentStep == 2) _buildStep3PlanAndBranding(cycleOpts, yearOpts, colorPresets, isDark, primary),
                      if (_currentStep == 3) _buildStep4ReviewAndLegal(isDark, primary),
                      const SizedBox(height: 14),
                      _buildWizardNavButtons(primary),
                    ],
                  ),
                );
                final preview = _buildLiveTenantPreviewCard(isDark, primary);
                if (c.maxWidth < 1040) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      wizard,
                      const SizedBox(height: 16),
                      preview,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: wizard),
                    const SizedBox(width: 16),
                    Expanded(flex: 4, child: preview),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildStepperBar(bool isDark, Color primary) {
    const steps = [
      (0, 'Identity & Domain', Icons.apartment_rounded),
      (1, 'Admin Delegation', Icons.admin_panel_settings_outlined),
      (2, 'Plan & Branding', Icons.workspace_premium_outlined),
      (3, 'DPDP & Launch', Icons.verified_user_outlined),
    ];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: steps.map((s) {
          final active = _currentStep == s.$1;
          final done = _currentStep > s.$1;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _goToStep(s.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: active
                    ? primary.withValues(alpha: 0.14)
                    : done
                        ? const Color(0xFF10B981).withValues(alpha: 0.1)
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active
                      ? primary
                      : done
                          ? const Color(0xFF10B981).withValues(alpha: 0.4)
                          : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(done ? Icons.check_circle : s.$3, size: 16, color: active ? primary : (done ? const Color(0xFF10B981) : Colors.grey)),
                  const SizedBox(width: 6),
                  Text(
                    '${s.$1 + 1}. ${s.$2}',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      color: active ? primary : null,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildStep1Identity(List<Map<String, String>> boardOpts, bool isDark, Color primary) {
    return PlatformSectionCard(
      title: 'Step 1 • Partner Organization, Operating Region & Custom Portal Domain',
      subtitle: 'Establishes unique partner code, corporate email, GSTIN metadata, and white-label Partner Portal domain.',
      trailing: [
        PlatformPageHeader.secondaryButton(
          context: context,
          onPressed: _checkingAvail ? null : _checkAvailability,
          icon: Icons.verified_outlined,
          label: _checkingAvail ? 'Checking...' : 'Check Availability & Auto-Slug',
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_availability != null) ...[
            Builder(builder: (_) {
              final allAvail = _availability!['name_available'] == true &&
                  _availability!['code_available'] == true &&
                  _availability!['domain_available'] == true;
              final errText = _availabilityErrorSummary(_availability!);
              final accent = allAvail ? const Color(0xFF10B981) : const Color(0xFFEF4444);
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Name: ${_availability!['name_available'] == true ? 'Available' : 'Already Taken'}',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _availability!['name_available'] == true
                                ? const Color(0xFF047857)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                        Text(
                          'Code: ${_availability!['code_available'] == true ? 'Available' : 'Conflict'}',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _availability!['code_available'] == true
                                ? const Color(0xFF047857)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                        Text(
                          'Domain: ${_availability!['domain_available'] == true ? 'Available' : 'Already Assigned'}',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _availability!['domain_available'] == true
                                ? const Color(0xFF047857)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                        if (_adminEmailCtrl.text.trim().isNotEmpty)
                          Text(
                            (_availability!['shared_owner_partners'] is List &&
                                    (_availability!['shared_owner_partners'] as List).isNotEmpty)
                                ? 'Owner Email: Ready (Also owns ${(_availability!['shared_owner_partners'] as List).join(', ')})'
                                : 'Owner Email: Ready',
                            style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    if (!allAvail && errText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              errText,
                              style: GoogleFonts.dmSans(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
          ],
          _twoCol(
            context,
            TextFormField(
              controller: _nameCtrl,
              decoration: complianceInputDecoration(context, 'Partner Organization Name *', hint: 'e.g. Zenith Campus Network LLP'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Partner company name is required' : null,
            ),
            TextFormField(
              controller: _codeCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: complianceInputDecoration(context, 'Partner Code (Auto-generated if empty)', hint: 'e.g. PRT-ZEN01'),
            ),
          ),
          const SizedBox(height: 12),
          _threeCol(
            context,
            AppSearchableDropdown<String>(
              label: 'Operating Region *',
              value: boardOpts.any((b) => b['code'] == _board) ? _board : boardOpts.first['code'],
              items: boardOpts.map((b) => b['code']!).toList(),
              itemLabel: (c) => labelForCode(boardOpts, c),
              compact: false,
              pinAllOption: false,
              onChanged: (v) => setState(() => _board = v ?? _board),
            ),
            Builder(
              builder: (_) {
                final tierOpts = ref.watch(platformLookupsProvider).optionsFor('PARTNER_TIER_MODEL');
                final tierItems = tierOpts.isNotEmpty
                    ? tierOpts.map((e) => e.label).toSet().toList()
                    : const ['Regional Network', 'EdTech Reseller', 'Trust / Group Operator', 'Enterprise Alliance'];
                final curTier = tierItems.contains(_instituteType) ? _instituteType : tierItems.first;
                return AppSearchableDropdown<String>(
                  label: 'Partner Tier Model',
                  value: curTier,
                  items: tierItems,
                  compact: false,
                  pinAllOption: false,
                  onChanged: (v) => setState(() => _instituteType = v ?? curTier),
                );
              },
            ),
            TextFormField(
              controller: _udiseCtrl,
              decoration: complianceInputDecoration(context, 'GSTIN / Corporate Registration', hint: 'e.g. 09AABCS1234F1Z5'),
            ),
          ),
          const SizedBox(height: 12),
          _threeCol(
            context,
            TextFormField(
              controller: _instituteEmailCtrl,
              decoration: complianceInputDecoration(context, 'Official Company Email *', hint: 'ops@zenithcampus.org'),
              validator: (v) => (v == null || !v.contains('@')) ? 'Valid company email required' : null,
            ),
            TextFormField(
              controller: _phoneCtrl,
              decoration: complianceInputDecoration(context, 'Corporate Phone Number', hint: '+91 98110 22334'),
            ),
            TextFormField(
              controller: _domainCtrl,
              decoration: complianceInputDecoration(
                context,
                'Custom Partner Portal Domain',
                hint: 'your-org.$_defaultRootDomain',
              ).copyWith(
                errorText: (_availability != null && _availability!['domain_available'] == false)
                    ? ('${_availability!['domain_conflict_message'] ?? 'Domain is already assigned'}')
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _twoCol(
            context,
            TextFormField(
              controller: _cityStateCtrl,
              decoration: complianceInputDecoration(context, 'City, State & Pincode', hint: 'Bengaluru, Karnataka - 560103'),
            ),
            TextFormField(
              controller: _addressCtrl,
              decoration: complianceInputDecoration(context, 'Registered Office Address', hint: 'Plot 14, Knowledge Park Road'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Admins(bool isDark, Color primary) {
    return PlatformSectionCard(
      title: 'Step 2 • Primary Partner Owner & Console Delegation',
      subtitle: 'Provision immediate login credentials or delegate via a 72-hour activation invite; owners can always reset their password via Forgot Password.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: primary.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Credential Provisioning: Set an optional Initial Owner Password (min 8 chars) for instant login on the Partner Portal, or leave blank to send a 72-hour activation link. The user can reset their password anytime via Forgot Password (OTP).',
                    style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          _threeCol(
            context,
            TextFormField(
              controller: _adminNameCtrl,
              decoration: complianceInputDecoration(context, 'Partner Owner Full Name *', hint: 'Raghav Mehta'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Partner owner name required' : null,
            ),
            TextFormField(
              controller: _adminEmailCtrl,
              decoration: complianceInputDecoration(context, 'Partner Owner Official Email *', hint: 'founder@zenithcampus.org'),
              validator: (v) => (v == null || !v.contains('@')) ? 'Valid owner email required' : null,
            ),
            TextFormField(
              controller: _adminPhoneCtrl,
              decoration: complianceInputDecoration(context, 'Owner Mobile (WhatsApp / SMS OTP)', hint: '+91 98450 11223'),
            ),
          ),
          const SizedBox(height: 12),
          _twoCol(
            context,
            TextFormField(
              controller: _ownerPasswordCtrl,
              obscureText: _obscurePassword,
              decoration: complianceInputDecoration(
                context,
                'Initial Owner Password (Optional — min 8 chars)',
                hint: 'Leave blank to use activation link only',
              ).copyWith(
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Generate strong password',
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                      onPressed: () {
                        setState(() {
                          _ownerPasswordCtrl.text = _generateStrongPassword();
                          _obscurePassword = false;
                        });
                      },
                    ),
                    IconButton(
                      tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                      icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ],
                ),
              ),
              validator: (v) {
                final val = (v ?? '').trim();
                if (val.isNotEmpty && val.length < 8) {
                  return 'Minimum 8 characters required if setting a password';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _billingEmailCtrl,
              decoration: complianceInputDecoration(context, 'Finance / Invoice Contact Email (Optional — defaults to Partner Owner)', hint: 'billing@zenithcampus.org'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3PlanAndBranding(
    List<Map<String, String>> cycleOpts,
    List<Map<String, String>> yearOpts,
    List<Map<String, String>> colorPresets,
    bool isDark,
    Color primary,
  ) {
    return PlatformSectionCard(
      title: 'Step 3 • Partner Licensing Plan, Institute Quota, Revenue Share & Branding',
      subtitle: 'Select commercial partner tier, max managed institutes/students quotas, white-label theme color, and module entitlements.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_plans.isNotEmpty) ...[
            Text('Compare & Select Partner Licensing Plan', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _plans.map((p) {
                final code = '${p['code']}';
                final selected = code.toLowerCase() == _planCode.toLowerCase();
                final price = _billingCycle == 'yearly' ? p['price_per_year'] : p['price_per_month'];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _planCode = code),
                  child: Container(
                    width: 220,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: selected ? primary.withValues(alpha: 0.1) : (isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? primary : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                        width: selected ? 1.8 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text('${p['name']}', style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w700, color: selected ? primary : null))),
                            if (selected) Icon(Icons.check_circle_rounded, size: 18, color: primary),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatInr(price as num?)} / ${_billingCycle == 'yearly' ? 'yr' : 'mo'}',
                          style: GoogleFonts.dmSans(fontSize: 13.5, fontWeight: FontWeight.w800, color: primary),
                        ),
                        if (_billingCycle == 'trial') ...[
                          const SizedBox(height: 3),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'Includes ${p['trial_days'] ?? 14}-Day Free Trial',
                              style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.w700, color: primary),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text('Up to ${p['max_institutes'] ?? 25} institutes • ${p['max_students'] ?? 15000} students\nRev Share: ${p['default_revenue_share_pct'] ?? 15}% • ${p['max_storage_mb'] ?? 25600} MB', style: GoogleFonts.dmSans(fontSize: 11.5, color: Colors.grey)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
          ],
          _threeCol(
            context,
            AppSearchableDropdown<String>(
              label: 'Billing Cycle',
              value: cycleOpts.any((c) => c['code'] == _billingCycle) ? _billingCycle : 'trial',
              items: cycleOpts.map((c) => c['code']!).toList(),
              itemLabel: (c) => labelForCode(cycleOpts, c),
              compact: false,
              pinAllOption: false,
              onChanged: (v) => setState(() => _billingCycle = v ?? _billingCycle),
            ),
            AppSearchableDropdown<String>(
              label: 'Default Fiscal Cycle',
              value: yearOpts.any((y) => y['value_name'] == _academicYear || y['code'] == _academicYear) ? _academicYear : yearOpts.first['code'],
              items: yearOpts.map((y) => y['code']!).toList(),
              itemLabel: (c) => labelForCode(yearOpts, c),
              compact: false,
              pinAllOption: false,
              onChanged: (v) => setState(() => _academicYear = v ?? _academicYear),
            ),
            TextFormField(
              controller: _primaryColorCtrl,
              onChanged: (_) => setState(() {}),
              decoration: complianceInputDecoration(context, 'Partner Portal Theme Hex', hint: '#10B981'),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: colorPresets.map((cp) {
              final hex = cp['code']!;
              final active = _primaryColorCtrl.text.trim().toUpperCase() == hex.toUpperCase();
              final colVal = int.tryParse('FF${hex.replaceFirst('#', '')}', radix: 16);
              return ChoiceChip(
                selected: active,
                avatar: colVal != null ? CircleAvatar(backgroundColor: Color(colVal), radius: 8) : null,
                label: Text('${cp['label']}', style: GoogleFonts.dmSans(fontSize: 11.5)),
                onSelected: (_) => setState(() => _primaryColorCtrl.text = hex),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          AppGradientSwitchListTile(
            value: _seedDemoData,
            onChanged: (v) => setState(() => _seedDemoData = v),
            contentPadding: EdgeInsets.zero,
            title: const Text('Pre-seed Starter Partner Sandbox & Sample Institute Templates'),
            subtitle: const Text('Helps new partners provision demo institutes immediately upon portal activation'),
          ),
          AppGradientSwitchListTile(
            value: _sendRenewalReminders,
            onChanged: (v) => setState(() => _sendRenewalReminders = v),
            contentPadding: EdgeInsets.zero,
            title: const Text('Automated Billing & Trial Renewal Reminders'),
          ),
          if (_featuresCatalog.isNotEmpty) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => setState(() => _showAdvancedModules = !_showAdvancedModules),
              icon: Icon(_showAdvancedModules ? Icons.expand_less : Icons.tune_rounded, size: 17),
              label: Text(_showAdvancedModules ? 'Hide Initial Feature Overrides' : 'Customize Initial Feature Overrides (${_featureOverrides.length} customized)'),
            ),
            if (_showAdvancedModules)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _featuresCatalog.map((f) {
                  final k = '${f['feature_key']}';
                  final cur = _featureOverrides[k];
                  return FilterChip(
                    selected: cur == true,
                    label: Text('${f['feature_name']}', style: GoogleFonts.dmSans(fontSize: 11.5)),
                    onSelected: (v) => setState(() => _featureOverrides[k] = v),
                  );
                }).toList(),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep4ReviewAndLegal(bool isDark, Color primary) {
    return PlatformSectionCard(
      title: 'Step 4 • India DPDP Act 2023 Disclosures & Provisioning Review',
      subtitle: 'Acknowledge mandatory SaaS agreements recorded cleanly in agreement_acceptances.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_agreements.isNotEmpty)
            ..._agreements.map((a) {
              final id = '${a['id']}';
              final mandatory = a['is_mandatory'] == true;
              return CheckboxListTile(
                value: _acceptedAgreements.contains(id),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _acceptedAgreements.add(id);
                  } else {
                    _acceptedAgreements.remove(id);
                  }
                }),
                title: Row(
                  children: [
                    Expanded(child: Text('${a['title']}', style: GoogleFonts.dmSans(fontWeight: FontWeight.w700, fontSize: 13.5))),
                    if (mandatory) const PlatformStatusBadge('mandatory'),
                  ],
                ),
                subtitle: Text('${a['summary'] ?? ''}', style: GoogleFonts.dmSans(fontSize: 12)),
              );
            })
          else
            const Text('All platform compliance baselines active.'),
        ],
      ),
    );
  }

  Widget _buildWizardNavButtons(Color primary) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          if (_currentStep > 0)
            PlatformPageHeader.secondaryButton(
              context: context,
              onPressed: () => setState(() => _currentStep -= 1),
              icon: Icons.arrow_back_rounded,
              label: 'Previous Step',
            )
          else
            const SizedBox.shrink(),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (_currentStep < 3)
                PlatformPageHeader.primaryButton(
                  onPressed: _checkingAvail ? null : () => _goToStep(_currentStep + 1),
                  icon: Icons.arrow_forward_rounded,
                  label: _checkingAvail ? 'Verifying...' : 'Next Step',
                ),
              if (_currentStep == 3)
                PlatformPageHeader.primaryButton(
                  onPressed: _submitting ? null : _submit,
                  icon: Icons.rocket_launch_rounded,
                  label: _submitting ? 'Onboarding Partner...' : 'Onboard Partner & Send Invite',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveTenantPreviewCard(bool isDark, Color primary) {
    final plan = _selectedPlan;
    final checks = [
      ('Partner Identity', _nameCtrl.text.trim().isNotEmpty && _instituteEmailCtrl.text.contains('@')),
      ('Owner Invite', _adminNameCtrl.text.trim().isNotEmpty && _adminEmailCtrl.text.contains('@')),
      ('Partner Plan Selected', _planCode.isNotEmpty),
      ('Reseller & DPDP Ack', _agreements.where((a) => a['is_mandatory'] == true).every((a) => _acceptedAgreements.contains('${a['id']}'))),
    ];
    final readyCount = checks.where((c) => c.$2).length;

    return PlatformSectionCard(
      title: 'Live Partner Portal Preview',
      subtitle: 'Readiness: $readyCount / ${checks.length} essentials verified',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [_brandColor, Color.lerp(_brandColor, const Color(0xFF0F172A), 0.25) ?? _brandColor]),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nameCtrl.text.trim().isEmpty ? 'New SHAMIIT Partner' : _nameCtrl.text.trim(),
                  style: GoogleFonts.outfit(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_codeCtrl.text.trim().isEmpty ? 'AUTO-PRT' : _codeCtrl.text.trim().toUpperCase()} • $_board • $_instituteType',
                  style: GoogleFonts.dmSans(color: Colors.white.withValues(alpha: 0.9), fontSize: 12),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                  child: Text(_computedSlug, style: GoogleFonts.jetBrainsMono(color: Colors.white, fontSize: 11)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('Licensed Quotas & Commercials', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          _kv('Partner Plan', '${plan?['name'] ?? _planCode.toUpperCase()} ($_billingCycle)'),
          _kv('Max Institutes Quota', '${plan?['max_institutes'] ?? 25} institutes'),
          _kv('Student Capacity', '${plan?['max_students'] ?? 15000} seats'),
          _kv('Revenue Share', '${plan?['default_revenue_share_pct'] ?? 15}%'),
          _kv('Partner Owner', _adminEmailCtrl.text.trim().isEmpty ? 'Pending' : _adminEmailCtrl.text.trim()),
          const Divider(height: 20),
          ...checks.map((c) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(c.$2 ? Icons.check_circle_rounded : Icons.radio_button_unchecked, size: 16, color: c.$2 ? const Color(0xFF10B981) : Colors.grey),
                    const SizedBox(width: 8),
                    Text(c.$1, style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: c.$2 ? FontWeight.w600 : FontWeight.w400)),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildSuccessLaunchpad(BuildContext context, Color primary, bool isDark) {
    final token = '${_result!['activation_token'] ?? ''}';
    final hasInitPw = _result!['initial_password_configured'] == true;
    final loginUrl = '${_result!['portal_login_url'] ?? 'https://$_computedSlug/login'}';
    return PlatformSectionCard(
      title: 'Partner Onboarded Successfully • ${_result!['partner_code'] ?? _result!['institute_code']}',
      subtitle: hasInitPw
          ? 'Partner quotas, white-label portal domain, and initial owner login credentials are live. The owner can also reset their password anytime via Forgot Password.'
          : 'Partner quotas, white-label portal domain, reseller billing, and 72-hour owner activation link are live.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              PlatformStatusBadge('${_result!['status'] ?? 'trial'}'),
              Chip(avatar: const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 16), label: Text('Admin: ${_adminEmailCtrl.text.trim()}')),
              Chip(avatar: const Icon(Icons.language, size: 16), label: Text(loginUrl)),
              if (hasInitPw)
                const Chip(
                  avatar: Icon(Icons.vpn_key_rounded, color: Color(0xFF10B981), size: 16),
                  label: Text('Initial Password Ready (Resettable via Forgot Password)'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: primary.withValues(alpha: 0.4)),
            ),
            child: SelectableText(
              '72-Hour Activation Token: $token',
              style: GoogleFonts.jetBrainsMono(fontSize: 13, fontWeight: FontWeight.w700, color: primary),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: token));
                  showPlatformToast(context, 'Activation token copied to clipboard.');
                },
                icon: Icons.copy_rounded,
                label: 'Copy Token',
              ),
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => setState(() {
                  _result = null;
                  _currentStep = 0;
                }),
                icon: Icons.add_rounded,
                label: 'Onboard Another Partner',
              ),
              PlatformPageHeader.secondaryButton(
                context: context,
                onPressed: () => context.go('/platform/domains?institute_id=${_result!['institute_id']}'),
                icon: Icons.language_rounded,
                label: 'Configure DNS & SSL',
              ),
              PlatformPageHeader.primaryButton(
                onPressed: () => context.go('/platform/institutes/${_result!['institute_id']}'),
                icon: Icons.open_in_new_rounded,
                label: 'Open Partner 360 Console',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: GoogleFonts.dmSans(fontSize: 12, color: Colors.grey)),
            Flexible(child: Text(v, textAlign: TextAlign.end, style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w700))),
          ],
        ),
      );

  Widget _twoCol(BuildContext context, Widget a, Widget b) {
    return LayoutBuilder(
      builder: (ctx, c) => c.maxWidth < 680
          ? Column(children: [a, const SizedBox(height: 12), b])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]),
    );
  }

  Widget _threeCol(BuildContext context, Widget a, Widget b, Widget d) {
    return LayoutBuilder(
      builder: (ctx, c) => c.maxWidth < 780
          ? Column(children: [a, const SizedBox(height: 12), b, const SizedBox(height: 12), d])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b), const SizedBox(width: 12), Expanded(child: d)]),
    );
  }
}
