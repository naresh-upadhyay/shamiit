import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/config/master_config.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/services/system_lookup_service.dart';

/// Normalizes legacy double-encoded UTF-8 mojibake sequences defensively.
String sanitizeMojibakeLabel(String raw) {
  return raw
      .replaceAll('â‚¹', '₹')
      .replaceAll('â‚¬', '€')
      .replaceAll('â€“', '–')
      .replaceAll('â€”', '—')
      .replaceAll('â†’', '→')
      .replaceAll('â€¢', '•')
      .replaceAll('â€™', "'")
      .replaceAll('â€œ', '"')
      .trim();
}

/// Shared persistent state & typed REST client for EduSHAMIIT Partner Onboarding.
class PartnerOnboardingSession extends ChangeNotifier {
  PartnerOnboardingSession._();
  static final PartnerOnboardingSession instance = PartnerOnboardingSession._();

  static const _kAppIdKey = 'edushamiit_onb_app_id';
  static const _kTokenKey = 'edushamiit_onb_resume_token';
  static const _kCodeKey = 'edushamiit_onb_app_code';
  static const _kLoanRefKey = 'edushamiit_onb_loan_ref';
  static const _kLocalPreDraftKey = 'edushamiit_onb_local_pre_draft_v1';
  static const _kPrePlanKey = 'edushamiit_onb_preselected_plan_v1';

  bool initialized = false;
  bool loading = false;
  bool autoSaving = false;
  DateTime? lastAutoSavedAt;
  bool staleDraftCleared = false;
  String? applicationId;
  String? resumeToken;
  String? applicationCode;
  String? loanReference;
  String? preselectedPlanCode;
  String? lastError;

  Map<String, dynamic> localPreDraft = {};

  Map<String, dynamic> programData = {};
  Map<String, dynamic> application = {};
  Map<String, dynamic> kyc = {};
  Map<String, dynamic>? loanApplication;
  Map<String, dynamic> progress = {};
  List<Map<String, dynamic>> documents = [];
  List<Map<String, dynamic>> plans = [];
  List<Map<String, dynamic>> onboardingPlans = [];
  List<Map<String, dynamic>> catalogZones = [];
  Map<String, dynamic> financialRanges = {};
  Map<String, List<SystemLookupOption>> lookups = {};

  List<SystemLookupOption> lookupOptions(String keyCode) {
    final k = keyCode.trim().toUpperCase();
    final direct = lookups[k];
    if (direct != null && direct.isNotEmpty) return direct;
    return SystemLookupService.instance.cachedOptions(k);
  }

  Future<List<SystemLookupOption>> ensureLookupOptions(String keyCode) async {
    final k = keyCode.trim().toUpperCase();
    final direct = lookups[k];
    if (direct != null && direct.isNotEmpty) return direct;
    final fetched = await SystemLookupService.instance.getOptions(k, isPublic: true);
    if (fetched.isNotEmpty) {
      lookups[k] = deduplicateLookupOptions(
        fetched.map(
          (opt) => SystemLookupOption(
            id: opt.id,
            code: sanitizeMojibakeLabel(opt.code),
            label: sanitizeMojibakeLabel(opt.label),
            description: sanitizeMojibakeLabel(opt.description),
            sortOrder: opt.sortOrder,
          ),
        ),
      );
      notifyListeners();
      return lookups[k]!;
    }
    return fetched;
  }

  static const Set<String> _submittedStatuses = {
    'KYC_UNDER_REVIEW',
    'PAYMENT_VERIFICATION_PENDING',
    'PAYMENT_SUCCESSFUL',
    'LOAN_SUBMITTED',
    'LOAN_UNDER_REVIEW',
    'LOAN_DOCUMENTS_REQUIRED',
    'LOAN_APPROVED',
    'LOAN_REJECTED',
    'ACTIVATION_PENDING',
    'ACTIVE',
  };

  bool get hasVerifiedDraft =>
      (applicationId ?? '').isNotEmpty &&
      (resumeToken ?? '').isNotEmpty &&
      isEmailVerified;

  bool get isEmailVerified =>
      progress['email_verified'] == true || application['email_verified'] == true;

  bool get isPhoneVerified =>
      progress['phone_verified'] == true || application['phone_verified'] == true;

  bool get hasKycSaved =>
      progress['has_kyc'] == true ||
      (application['pan_masked'] ?? '').toString().trim().isNotEmpty ||
      (kyc['pan_masked'] ?? '').toString().trim().isNotEmpty;

  bool get isStep1Complete =>
      progress['step1_done'] == true ||
      (isEmailVerified &&
          hasKycSaved &&
          application['declarations_accepted'] == true &&
          application['terms_accepted'] == true);

  bool get isStep2Complete =>
      progress['step2_done'] == true ||
      ((application['funding_type'] ?? '').toString().trim().isNotEmpty &&
          ((int.tryParse('${application['current_step'] ?? 1}') ?? 1) >= 3 ||
              (application['business_category'] ?? '').toString().trim().isNotEmpty ||
              (application['business_experience'] ?? '').toString().trim().isNotEmpty ||
              (application['annual_income_range'] ?? '').toString().trim().isNotEmpty ||
              (application['annual_turnover_range'] ?? '').toString().trim().isNotEmpty));

  bool get isStep3Complete =>
      progress['step3_done'] == true ||
      (application['plan_code'] ?? '').toString().trim().isNotEmpty;

  bool get isStep4Complete =>
      progress['step4_done'] == true ||
      _submittedStatuses.contains((application['status'] ?? '').toString().toUpperCase()) ||
      loanApplication != null;

  int get firstIncompleteStep {
    final pStep = int.tryParse('${progress['first_incomplete_step'] ?? ''}');
    if (pStep != null && pStep >= 1 && pStep <= 5) return pStep;
    if (!isStep1Complete) return 1;
    if (!isStep2Complete) return 2;
    if (!isStep3Complete) return 3;
    if (!isStep4Complete) return 4;
    return 5;
  }

  String get firstIncompleteRoute {
    final pRoute = (progress['resume_route'] ?? '').toString().trim();
    if (pRoute.isNotEmpty) return pRoute;
    switch (firstIncompleteStep) {
      case 1:
        return '/partner/onboarding/personal-details';
      case 2:
        return '/partner/onboarding/financial-details';
      case 3:
        return '/partner/onboarding/zone-selection';
      case 4:
        return '/partner/onboarding/payment';
      default:
        return (application['funding_type'] ?? '').toString() == 'loan'
            ? '/partner/onboarding/loan-submitted'
            : '/partner/onboarding/success';
    }
  }

  List<String> get missingRequirements {
    final fromServer = (progress['missing_items'] as List?)
        ?.map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .toList();
    if (fromServer != null && fromServer.isNotEmpty) return fromServer;
    final list = <String>[];
    if (!isEmailVerified) list.add('Verify Email address via OTP');
    if (!hasKycSaved) list.add('Complete PAN & Aadhaar KYC details');
    if (!isStep2Complete) list.add('Complete Financial & Funding profile (Step 2)');
    if (!isStep3Complete) list.add('Select Territory & Partner Plan (Step 3)');
    if (!isStep4Complete) list.add('Complete Payment or Loan Submission (Step 4)');
    return list;
  }

  Map<String, String> get _headers => {
        if (resumeToken != null && resumeToken!.isNotEmpty)
          'X-Onboarding-Token': resumeToken!,
      };

  static String formatInr(num? amount) {
    final val = (amount ?? 0).round();
    final s = val.toString();
    if (s.length <= 3) return '₹$s';
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '₹${parts.join(',')},$last3';
  }

  static String formatMoney(num? amount, {String currency = 'INR'}) {
    final c = currency.trim().toUpperCase();
    if (c == 'INR' || c.isEmpty) return formatInr(amount);
    final v = (amount ?? 0).toDouble();
    final sym = switch (c) {
      'USD' => '\$',
      'EUR' => '€',
      'GBP' => '£',
      'JPY' => '¥',
      'SGD' => 'S\$',
      'AUD' => 'A\$',
      'CAD' => 'C\$',
      'AED' => 'AED ',
      'SAR' => 'SAR ',
      _ => '$c ',
    };
    return v == v.roundToDouble()
        ? '$sym${v.toStringAsFixed(0)}'
        : '$sym${v.toStringAsFixed(2)}';
  }

  Future<void> ensureLoaded({bool refreshApp = false}) async {
    if (!initialized) {
      final prefs = await SharedPreferences.getInstance();
      applicationId = prefs.getString(_kAppIdKey);
      resumeToken = prefs.getString(_kTokenKey);
      applicationCode = prefs.getString(_kCodeKey);
      loanReference = prefs.getString(_kLoanRefKey);
      preselectedPlanCode = prefs.getString(_kPrePlanKey);
      final rawLocal = prefs.getString(_kLocalPreDraftKey);
      if (rawLocal != null && rawLocal.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawLocal);
          if (decoded is Map) {
            localPreDraft = decoded.cast<String, dynamic>();
          }
        } catch (_) {}
      }
      initialized = true;
    }

    if (programData.isEmpty) {
      await loadPublicProgram();
    }
    if ((refreshApp || application.isEmpty) &&
        applicationId != null &&
        applicationId!.isNotEmpty &&
        resumeToken != null &&
        resumeToken!.isNotEmpty) {
      await reloadDraft();
    }
    notifyListeners();
  }

  Future<void> setPreselectedPlanCode(String? planCode) async {
    final clean = (planCode ?? '').trim();
    preselectedPlanCode = clean.isNotEmpty ? clean : null;
    final prefs = await SharedPreferences.getInstance();
    if (preselectedPlanCode != null) {
      await prefs.setString(_kPrePlanKey, preselectedPlanCode!);
    } else {
      await prefs.remove(_kPrePlanKey);
    }
    notifyListeners();
  }

  Future<void> saveLocalPreDraft(Map<String, dynamic> data) async {
    // Store only non-sensitive form inputs locally in browser before Email OTP verification.
    final safe = <String, dynamic>{...data};
    for (final k in const [
      'pan_number',
      'aadhaar_number',
      'tax_id_number',
      'national_id_number',
    ]) {
      safe.remove(k);
    }
    localPreDraft = safe;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLocalPreDraftKey, jsonEncode(safe));
    } catch (_) {}
  }

  Future<void> _persistIds({
    required String appId,
    required String token,
    String? appCode,
    String? loanRef,
  }) async {
    applicationId = appId;
    resumeToken = token;
    if (appCode != null && appCode.isNotEmpty) applicationCode = appCode;
    if (loanRef != null && loanRef.isNotEmpty) loanReference = loanRef;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAppIdKey, appId);
    await prefs.setString(_kTokenKey, token);
    if (applicationCode != null) await prefs.setString(_kCodeKey, applicationCode!);
    if (loanReference != null) await prefs.setString(_kLoanRefKey, loanReference!);
    notifyListeners();
  }

  Future<void> clearDraft() async {
    applicationId = null;
    resumeToken = null;
    applicationCode = null;
    loanReference = null;
    preselectedPlanCode = null;
    localPreDraft = {};
    lastAutoSavedAt = null;
    autoSaving = false;
    application = {};
    kyc = {};
    loanApplication = null;
    progress = {};
    documents = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAppIdKey);
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kCodeKey);
    await prefs.remove(_kLoanRefKey);
    await prefs.remove(_kLocalPreDraftKey);
    await prefs.remove(_kPrePlanKey);
    notifyListeners();
  }

  static const _kProgramCacheKey = 'edushamiit_public_program_v1';

  Future<void> _hydrateProgramCache() async {
    try {
      if (programData.isNotEmpty && plans.isNotEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kProgramCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final m = decoded.cast<String, dynamic>();
        _applyProgramPayload(
          (m['program'] as Map?)?.cast<String, dynamic>() ?? const {},
          ((m['zones'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList(),
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  void _applyProgramPayload(
    Map<String, dynamic> data,
    List<Map<String, dynamic>> zones,
  ) {
    if (data.isNotEmpty) {
      programData = data;
      plans = ((data['plans'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      final configs = (data['configs'] as Map?)?.cast<String, dynamic>() ?? {};
      financialRanges =
          (data['financial_criteria'] as Map?)?.cast<String, dynamic>() ??
              (configs['financial_ranges'] as Map?)?.cast<String, dynamic>() ??
              {};
      final rawLookups = (data['lookups'] as Map?)?.cast<String, dynamic>() ?? {};
      if (rawLookups.isNotEmpty) {
        final parsed = <String, List<SystemLookupOption>>{};
        rawLookups.forEach((k, v) {
          final kc = k.toString().trim().toUpperCase();
          if (kc.isEmpty || v is! List) return;
          parsed[kc] = deduplicateLookupOptions(
            v.whereType<Map>().map((item) {
              final opt = SystemLookupOption.fromJson(Map<String, dynamic>.from(item));
              return SystemLookupOption(
                id: opt.id,
                code: sanitizeMojibakeLabel(opt.code),
                label: sanitizeMojibakeLabel(opt.label),
                description: sanitizeMojibakeLabel(opt.description),
                sortOrder: opt.sortOrder,
              );
            }),
          );
        });
        lookups = parsed;
      }
    }
    if (zones.isNotEmpty) {
      catalogZones = zones;
    }
  }

  Future<void> loadPublicProgram() async {
    await _hydrateProgramCache();
    try {
      final results = await Future.wait([
        MasterApiService().get('/api/v1/partners/public/program'),
        MasterApiService()
            .get('/api/v1/partners/zones/available')
            .catchError((_) => <String, dynamic>{}),
      ]);
      final data = (results[0]['data'] as Map?)?.cast<String, dynamic>() ?? {};
      final zones = ((results[1]['data'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      _applyProgramPayload(data, zones);
      unawaited(() async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            _kProgramCacheKey,
            jsonEncode({'program': data, 'zones': zones}),
          );
        } catch (_) {}
      }());
      notifyListeners();
    } catch (e) {
      lastError = e.toString();
    }
  }

  bool get isRazorpayEnabled =>
      (programData['support'] as Map?)?['razorpay_enabled'] == true ||
      programData['razorpay_enabled'] == true;

  void _requireDraftSession() {
    if (applicationId == null ||
        applicationId!.isEmpty ||
        resumeToken == null ||
        resumeToken!.isEmpty) {
      throw Exception(
        'Please verify your Email address via OTP before saving or continuing.',
      );
    }
  }

  Future<void> createVerifiedDraft({
    required String registrationType,
    required String email,
    required String emailVerificationToken,
    String phone = '',
  }) async {
    await ensureLoaded();
    if (applicationId != null &&
        applicationId!.isNotEmpty &&
        resumeToken != null &&
        resumeToken!.isNotEmpty) {
      return;
    }
    final res = await MasterApiService().post('/api/v1/partners/applications', {
      'registration_type': registrationType,
      'email': email.trim(),
      'email_verification_token': emailVerificationToken.trim(),
      if (phone.trim().isNotEmpty) 'phone': phone.trim(),
    });
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final id = (data['id'] ?? '').toString();
    final tok = (data['resume_token'] ?? '').toString();
    final code = (data['application_code'] ?? '').toString();
    if (id.isNotEmpty && tok.isNotEmpty) {
      await _persistIds(appId: id, token: tok, appCode: code);
      application = data;
      localPreDraft = {};
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_kLocalPreDraftKey);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> reloadDraft() async {
    if (applicationId == null || resumeToken == null) return;
    try {
      final res = await MasterApiService().get(
        '/api/v1/partners/applications/$applicationId',
        extraHeaders: _headers,
      );
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
      application =
          (data['application'] as Map?)?.cast<String, dynamic>() ?? data;
      kyc = (data['kyc'] as Map?)?.cast<String, dynamic>() ?? {};
      loanApplication =
          (data['loan'] as Map?)?.cast<String, dynamic>();
      progress =
          (data['progress'] as Map?)?.cast<String, dynamic>() ?? {};
      documents = ((data['documents'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if ((application['application_code'] ?? '').toString().isNotEmpty) {
        applicationCode = application['application_code'].toString();
      }
      if ((loanApplication?['loan_reference'] ?? '').toString().isNotEmpty) {
        loanReference = loanApplication!['loan_reference'].toString();
      }
      notifyListeners();
    } on MasterApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 403) {
        staleDraftCleared = true;
        await clearDraft();
      }
    }
  }

  Future<Map<String, dynamic>> savePersonalDetails(
    Map<String, dynamic> payload, {
    bool draftSave = false,
    bool silent = false,
  }) async {
    _requireDraftSession();
    if (silent) {
      autoSaving = true;
      notifyListeners();
    }
    try {
      final res = await MasterApiService().put(
        '/api/v1/partners/applications/$applicationId/personal-details',
        {
          ...payload,
          if (draftSave) 'draft_save': true,
        },
        extraHeaders: _headers,
      );
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
      lastAutoSavedAt = DateTime.now();
      if (!silent) {
        await reloadDraft();
      } else if (data.isNotEmpty) {
        application = {
          ...application,
          ...payload,
          if (data['status'] != null) 'status': data['status'],
          if (data['current_step'] != null) 'current_step': data['current_step'],
          if (data['email_verified'] != null)
            'email_verified': data['email_verified'],
        };
        if (data['progress'] is Map) {
          progress = (data['progress'] as Map).cast<String, dynamic>();
        }
      }
      return data;
    } finally {
      if (silent) {
        autoSaving = false;
        notifyListeners();
      }
    }
  }

  Future<Map<String, dynamic>> sendOtp({
    required String channel,
    required String targetValue,
  }) async {
    await ensureLoaded();
    final hasApp = (applicationId ?? '').isNotEmpty && (resumeToken ?? '').isNotEmpty;
    if (!hasApp && channel.trim().toLowerCase() != 'email') {
      throw Exception('Please verify your Email address via OTP first.');
    }
    final res = await MasterApiService()
        .post(
          '/api/v1/partners/verification/send-otp',
          {
            if (hasApp) 'application_id': applicationId,
            'channel': channel,
            'target_value': targetValue,
          },
          extraHeaders: hasApp ? _headers : null,
        )
        .timeout(const Duration(seconds: 15));
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String channel,
    required String otpCode,
    String? targetValue,
    String registrationType = 'individual',
    String phone = '',
    Map<String, dynamic>? initialStep1Payload,
  }) async {
    await ensureLoaded();
    final ch = channel.trim().toLowerCase();
    final hasApp = (applicationId ?? '').isNotEmpty && (resumeToken ?? '').isNotEmpty;
    if (!hasApp) {
      if (ch != 'email') {
        throw Exception('Please verify your Email address via OTP first.');
      }
      final emailTarget = (targetValue ?? '').trim();
      final res = await MasterApiService().post(
        '/api/v1/partners/verification/verify-otp',
        {
          'channel': 'email',
          'target_value': emailTarget,
          'otp_code': otpCode,
        },
      );
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
      final verTok = (data['email_verification_token'] ?? '').toString();
      if (verTok.isNotEmpty) {
        await createVerifiedDraft(
          registrationType: registrationType,
          email: emailTarget,
          emailVerificationToken: verTok,
          phone: phone,
        );
        if (initialStep1Payload != null && initialStep1Payload.isNotEmpty) {
          await savePersonalDetails(
            {
              ...initialStep1Payload,
              'registration_type': registrationType,
              'email': emailTarget,
            },
            draftSave: true,
          );
        } else {
          await reloadDraft();
        }
      }
      return data;
    }

    final res = await MasterApiService().post(
      '/api/v1/partners/verification/verify-otp',
      {
        'application_id': applicationId,
        'channel': ch,
        'otp_code': otpCode,
      },
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> uploadDocument({
    required List<int> bytes,
    required String filename,
    required String docType,
    String? docLabel,
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().uploadBytes(
      '/api/v1/partners/applications/$applicationId/documents',
      bytes: bytes,
      filename: filename,
      fields: {
        'doc_type': docType,
        if (docLabel != null && docLabel.isNotEmpty) 'doc_label': docLabel,
      },
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> saveFinancialDetails(
    Map<String, dynamic> payload, {
    bool draftSave = false,
    bool silent = false,
  }) async {
    _requireDraftSession();
    if (silent) {
      autoSaving = true;
      notifyListeners();
    }
    try {
      final res = await MasterApiService().put(
        '/api/v1/partners/financial/$applicationId',
        {
          ...payload,
          if (draftSave) 'draft_save': true,
        },
        extraHeaders: _headers,
      );
      lastAutoSavedAt = DateTime.now();
      if (!silent) {
        await reloadDraft();
      } else {
        application = {...application, ...payload};
      }
      return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    } finally {
      if (silent) {
        autoSaving = false;
        notifyListeners();
      }
    }
  }

  Future<Map<String, dynamic>> checkZoneAvailability(
    Map<String, dynamic> payload,
  ) async {
    final res = await MasterApiService().post('/api/v1/partners/zones/check', {
      'application_id': applicationId,
      ...payload,
    });
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> selectZone(
    Map<String, dynamic> payload, {
    bool draftSave = false,
    bool silent = false,
  }) async {
    _requireDraftSession();
    if (silent) {
      autoSaving = true;
      notifyListeners();
    }
    try {
      final res = await MasterApiService().put(
        '/api/v1/partners/zones/select',
        {
          'application_id': applicationId,
          ...payload,
          if (draftSave) 'draft_save': true,
        },
        extraHeaders: _headers,
      );
      lastAutoSavedAt = DateTime.now();
      if (!silent) {
        await reloadDraft();
      } else {
        final d = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
        application = {
          ...application,
          'wants_dedicated_zone': payload['wants_dedicated_zone'] ?? true,
          'zone_type': payload['zone_type'] ?? 'domestic',
          'zone_country': payload['country'] ?? 'India',
          'zone_state': payload['state'] ?? '',
          'zone_city': payload['city'] ?? '',
          'zone_pincode': payload['pincode'] ?? '',
          'coverage_radius_km': payload['coverage_radius_km'] ?? 50,
          if (d['zone_summary'] != null) 'zone_summary': d['zone_summary'],
          if (d['zone_id'] != null) 'zone_id': d['zone_id'],
        };
      }
      return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    } finally {
      if (silent) {
        autoSaving = false;
        notifyListeners();
      }
    }
  }

  Future<List<Map<String, dynamic>>> loadOnboardingPlans({
    String regionMarket = 'india',
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().get(
      '/api/v1/partners/applications/$applicationId/plans?region=${Uri.encodeComponent(regionMarket)}',
      extraHeaders: _headers,
    );
    onboardingPlans = ((res['data'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    notifyListeners();
    return onboardingPlans;
  }

  Future<Map<String, dynamic>> previewPlanPricing({
    required String planCode,
    String? studentTierCode,
    String regionMarket = 'india',
    String? couponCode,
    String? zoneId,
    bool? wantsDedicatedZone,
    String? zoneType,
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().post(
      '/api/v1/partners/plans/preview',
      {
        'application_id': applicationId,
        'plan_code': planCode,
        if (studentTierCode != null && studentTierCode.isNotEmpty)
          'student_tier_code': studentTierCode,
        'region_market': regionMarket,
        if (couponCode != null) 'coupon_code': couponCode,
        if (zoneId != null && zoneId.isNotEmpty) 'zone_id': zoneId,
        if (wantsDedicatedZone != null) 'wants_dedicated_zone': wantsDedicatedZone,
        if (zoneType != null && zoneType.isNotEmpty) 'zone_type': zoneType,
      },
      extraHeaders: _headers,
    );
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> selectPlan(
    String planCode, {
    String? studentTierCode,
    String? regionMarket,
    String? couponCode,
    bool draftSave = false,
    bool silent = false,
  }) async {
    _requireDraftSession();
    if (silent) {
      autoSaving = true;
      notifyListeners();
    }
    try {
      final res = await MasterApiService().put(
        '/api/v1/partners/plans/select',
        {
          'application_id': applicationId,
          'plan_code': planCode,
          if (studentTierCode != null && studentTierCode.isNotEmpty)
            'student_tier_code': studentTierCode,
          if (regionMarket != null && regionMarket.isNotEmpty)
            'region_market': regionMarket,
          if (couponCode != null) 'coupon_code': couponCode,
          if (draftSave) 'draft_save': true,
        },
        extraHeaders: _headers,
      );
      lastAutoSavedAt = DateTime.now();
      if (!silent) {
        await reloadDraft();
      } else {
        application = {
          ...application,
          'plan_code': planCode,
          if (studentTierCode != null) 'student_tier_code': studentTierCode,
          if (regionMarket != null) 'region_market': regionMarket,
          if (couponCode != null) 'coupon_code': couponCode,
        };
      }
      return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    } finally {
      if (silent) {
        autoSaving = false;
        notifyListeners();
      }
    }
  }

  Future<Map<String, dynamic>> loadPaymentGatewayOptions() async {
    try {
      final res = await MasterApiService().get('/api/public/website/payment-gateways');
      return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> initiatePayment(
    String paymentMethod, {
    String? bankCode,
    String? bankName,
    String? cardHolderName,
    String? cardNetworkHint,
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().post(
      '/api/v1/partners/payments/initiate',
      {
        'application_id': applicationId,
        'payment_method': paymentMethod,
        if (bankCode != null && bankCode.isNotEmpty) 'bank_code': bankCode,
        if (bankName != null && bankName.isNotEmpty) 'bank_name': bankName,
        if (cardHolderName != null && cardHolderName.isNotEmpty)
          'card_holder_name': cardHolderName,
        if (cardNetworkHint != null && cardNetworkHint.isNotEmpty)
          'card_network_hint': cardNetworkHint,
      },
      extraHeaders: _headers,
    );
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> checkPaymentStatus(String paymentId) async {
    _requireDraftSession();
    final pid = Uri.encodeComponent(paymentId.trim());
    final aid = Uri.encodeComponent(applicationId ?? '');
    final res = await MasterApiService().get(
      '/api/v1/partners/payments/$pid/status?application_id=$aid',
      extraHeaders: _headers,
    );
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    if (data['payment_status'] == 'successful') {
      await reloadDraft();
    }
    return data;
  }

  Future<Map<String, dynamic>> verifyPayment({
    required String paymentId,
    String? gatewayProvider,
    String? gatewayOrderId,
    String? paymentsSessionId,
    String? gatewayPaymentId,
    String? gatewaySignature,
    String? upiReference,
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().post(
      '/api/v1/partners/payments/verify',
      {
        'application_id': applicationId,
        'payment_id': paymentId,
        if (gatewayProvider != null) 'gateway_provider': gatewayProvider,
        if (gatewayOrderId != null) 'gateway_order_id': gatewayOrderId,
        if (paymentsSessionId != null) 'payments_session_id': paymentsSessionId,
        if (gatewayPaymentId != null) 'gateway_payment_id': gatewayPaymentId,
        if (gatewaySignature != null) 'gateway_signature': gatewaySignature,
        if (upiReference != null) 'upi_reference': upiReference,
      },
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> submitLoanApplication({
    double? requestedFinancingAmount,
    String? notes,
  }) async {
    _requireDraftSession();
    final res = await MasterApiService().post(
      '/api/v1/partners/loans/submit',
      {
        'application_id': applicationId,
        if (requestedFinancingAmount != null)
          'requested_financing_amount': requestedFinancingAmount,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
      extraHeaders: _headers,
    );
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final lref = (data['loan_reference'] ?? '').toString();
    if (lref.isNotEmpty) {
      await _persistIds(
        appId: applicationId!,
        token: resumeToken!,
        loanRef: lref,
      );
    }
    await reloadDraft();
    return data;
  }

  Future<Map<String, dynamic>> fetchTrackingStatus(String lookupRef) async {
    final clean = Uri.encodeComponent(lookupRef.trim());
    final res = await MasterApiService().get('/api/v1/partners/tracking/$clean');
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> sendResumeOtp(String lookupRef) async {
    final clean = Uri.encodeComponent(lookupRef.trim());
    final res = await MasterApiService().post(
      '/api/v1/partners/tracking/$clean/send-resume-otp',
      {},
    );
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> verifyResumeOtp({
    required String lookupRef,
    required String otpCode,
  }) async {
    final clean = Uri.encodeComponent(lookupRef.trim());
    final res = await MasterApiService().post(
      '/api/v1/partners/tracking/$clean/verify-resume-otp',
      {'otp_code': otpCode.trim()},
    );
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final app = (data['application'] as Map?)?.cast<String, dynamic>() ?? {};
    final tok = (data['resume_token'] ?? '').toString();
    final aid = (app['id'] ?? '').toString();
    final code = (app['application_code'] ?? '').toString();
    final loan = (data['loan'] as Map?)?.cast<String, dynamic>();
    final lref = (loan?['loan_reference'] ?? '').toString();
    if (aid.isNotEmpty && tok.isNotEmpty) {
      await _persistIds(
        appId: aid,
        token: tok,
        appCode: code.isNotEmpty ? code : null,
        loanRef: lref.isNotEmpty ? lref : null,
      );
      application = app;
      kyc = (data['kyc'] as Map?)?.cast<String, dynamic>() ?? {};
      loanApplication = loan;
      progress = (data['progress'] as Map?)?.cast<String, dynamic>() ?? {};
      documents = ((data['documents'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      notifyListeners();
    }
    return data;
  }

  String trackingSummaryDownloadUrl(String lookupRef) {
    final base = MasterConfig.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final url =
        '$base/api/v1/partners/tracking/${Uri.encodeComponent(lookupRef.trim())}/summary';
    final tok = (resumeToken ?? '').trim();
    if (tok.isNotEmpty) {
      return '$url?token=${Uri.encodeQueryComponent(tok)}';
    }
    return url;
  }
}
