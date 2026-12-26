import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

/// Shared persistent state & typed REST client for EduSHAMIIT Partner Onboarding.
class PartnerOnboardingSession extends ChangeNotifier {
  PartnerOnboardingSession._();
  static final PartnerOnboardingSession instance = PartnerOnboardingSession._();

  static const _kAppIdKey = 'edushamiit_onb_app_id';
  static const _kTokenKey = 'edushamiit_onb_resume_token';
  static const _kCodeKey = 'edushamiit_onb_app_code';
  static const _kLoanRefKey = 'edushamiit_onb_loan_ref';

  bool initialized = false;
  bool loading = false;
  String? applicationId;
  String? resumeToken;
  String? applicationCode;
  String? loanReference;
  String? lastError;

  Map<String, dynamic> programData = {};
  Map<String, dynamic> application = {};
  Map<String, dynamic> kyc = {};
  Map<String, dynamic>? loanApplication;
  List<Map<String, dynamic>> documents = [];
  List<Map<String, dynamic>> plans = [];
  List<Map<String, dynamic>> catalogZones = [];
  Map<String, dynamic> financialRanges = {};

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

  Future<void> ensureLoaded({bool refreshApp = false}) async {
    if (!initialized) {
      final prefs = await SharedPreferences.getInstance();
      applicationId = prefs.getString(_kAppIdKey);
      resumeToken = prefs.getString(_kTokenKey);
      applicationCode = prefs.getString(_kCodeKey);
      loanReference = prefs.getString(_kLoanRefKey);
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
    application = {};
    kyc = {};
    loanApplication = null;
    documents = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAppIdKey);
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kCodeKey);
    await prefs.remove(_kLoanRefKey);
    notifyListeners();
  }

  Future<void> loadPublicProgram() async {
    try {
      final res = await MasterApiService().get('/api/v1/partners/public/program');
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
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

      final zRes = await MasterApiService().get('/api/v1/partners/zones/available');
      catalogZones = ((zRes['data'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      notifyListeners();
    } catch (e) {
      lastError = e.toString();
    }
  }

  bool get isRazorpayEnabled =>
      (programData['support'] as Map?)?['razorpay_enabled'] == true ||
      programData['razorpay_enabled'] == true;

  Future<void> ensureDraftCreated({String registrationType = 'individual'}) async {
    await ensureLoaded();
    if (applicationId != null &&
        applicationId!.isNotEmpty &&
        resumeToken != null &&
        resumeToken!.isNotEmpty) {
      return;
    }
    final res = await MasterApiService().post('/api/v1/partners/applications', {
      'registration_type': registrationType,
    });
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final id = (data['id'] ?? '').toString();
    final tok = (data['resume_token'] ?? '').toString();
    final code = (data['application_code'] ?? '').toString();
    if (id.isNotEmpty && tok.isNotEmpty) {
      await _persistIds(appId: id, token: tok, appCode: code);
      application = data;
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
        await clearDraft();
      }
    }
  }

  Future<Map<String, dynamic>> savePersonalDetails(
    Map<String, dynamic> payload,
  ) async {
    await ensureDraftCreated(
      registrationType: (payload['registration_type'] ?? 'individual').toString(),
    );
    final res = await MasterApiService().put(
      '/api/v1/partners/applications/$applicationId/personal-details',
      payload,
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> sendOtp({
    required String channel,
    required String targetValue,
  }) async {
    await ensureDraftCreated();
    final res = await MasterApiService().post(
      '/api/v1/partners/verification/send-otp',
      {
        'application_id': applicationId,
        'channel': channel,
        'target_value': targetValue,
      },
      extraHeaders: _headers,
    );
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String channel,
    required String otpCode,
  }) async {
    await ensureDraftCreated();
    final res = await MasterApiService().post(
      '/api/v1/partners/verification/verify-otp',
      {
        'application_id': applicationId,
        'channel': channel,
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
    await ensureDraftCreated();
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
    Map<String, dynamic> payload,
  ) async {
    await ensureDraftCreated();
    final res = await MasterApiService().put(
      '/api/v1/partners/financial/$applicationId',
      payload,
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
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
    Map<String, dynamic> payload,
  ) async {
    await ensureDraftCreated();
    final res = await MasterApiService().put(
      '/api/v1/partners/zones/select',
      {
        'application_id': applicationId,
        ...payload,
      },
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> selectPlan(String planCode) async {
    await ensureDraftCreated();
    final res = await MasterApiService().put(
      '/api/v1/partners/plans/select',
      {
        'application_id': applicationId,
        'plan_code': planCode,
      },
      extraHeaders: _headers,
    );
    await reloadDraft();
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> initiatePayment(String paymentMethod) async {
    await ensureDraftCreated();
    final res = await MasterApiService().post(
      '/api/v1/partners/payments/initiate',
      {
        'application_id': applicationId,
        'payment_method': paymentMethod,
      },
      extraHeaders: _headers,
    );
    return (res['data'] as Map?)?.cast<String, dynamic>() ?? {};
  }

  Future<Map<String, dynamic>> verifyPayment({
    required String paymentId,
    String? gatewayOrderId,
    String? gatewayPaymentId,
    String? gatewaySignature,
    String? upiReference,
  }) async {
    await ensureDraftCreated();
    final res = await MasterApiService().post(
      '/api/v1/partners/payments/verify',
      {
        'application_id': applicationId,
        'payment_id': paymentId,
        if (gatewayOrderId != null) 'gateway_order_id': gatewayOrderId,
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
    await ensureDraftCreated();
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

  String trackingSummaryDownloadUrl(String lookupRef) {
    final base = MasterConfig.baseUrl.replaceAll(RegExp(r'/+$'), '');
    return '$base/api/v1/partners/tracking/${Uri.encodeComponent(lookupRef.trim())}/summary';
  }
}
