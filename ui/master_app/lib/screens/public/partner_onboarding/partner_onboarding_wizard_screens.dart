import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shamiit_core/shamiit_core.dart' show openRazorpayCheckout;
import 'package:shamiit_core/widgets/master_ui_kit.dart';

import '../widgets/shamiit_design_tokens.dart';
import 'partner_onboarding_shell.dart';
import 'partner_onboarding_state.dart';

// ---------------------------------------------------------------------------
// Shared Light-Card Form Helpers (reused across Steps 1-4)
// ---------------------------------------------------------------------------
Widget _responsiveRow(List<Widget> children, {double gap = 12, double breakpoint = 560}) {
  return LayoutBuilder(
    builder: (_, constraints) {
      if (constraints.maxWidth < breakpoint) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              children[i],
            ],
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(child: children[i]),
          ],
        ],
      );
    },
  );
}

Widget _whiteCard({required Widget child, EdgeInsets? padding}) {
  return Material(
    color: Colors.white,
    elevation: 6,
    shadowColor: Colors.black.withValues(alpha: 0.14),
    borderRadius: BorderRadius.circular(20),
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: padding ?? const EdgeInsets.all(24),
        child: child,
      ),
    ),
  );
}

InputDecoration _fieldDeco(String label, {String? hint, Widget? suffix}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    suffixIcon: suffix,
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    labelStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13.5),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ShamiitPalette.violet, width: 1.5),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
  );
}

Widget _segmentedPill<T>({
  required T value,
  required List<(T, String, IconData)> options,
  required ValueChanged<T> onChanged,
}) {
  return Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: const Color(0xFFF1F5F9),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Wrap(
      spacing: 4,
      runSpacing: 4,
      children: options.map((opt) {
        final active = opt.$1 == value;
        return InkWell(
          onTap: () => onChanged(opt.$1),
          borderRadius: BorderRadius.circular(9),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: active ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  opt.$3,
                  size: 16,
                  color: active ? ShamiitPalette.violet : Colors.black54,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    opt.$2,
                    style: ShamiitPalette.sans(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      color: active ? ShamiitPalette.ink : Colors.black54,
                    ),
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

Widget _primaryCtaButton({
  required String label,
  required VoidCallback? onPressed,
  bool loading = false,
}) {
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: ShamiitPalette.ctaGradient,
      borderRadius: BorderRadius.circular(12),
    ),
    child: ElevatedButton(
      onPressed: loading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.transparent,
        shadowColor: Colors.transparent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
      ),
      child: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : Text(label,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
    ),
  );
}

// ===========================================================================
// SCREEN 4 — ONBOARDING STEP 1: PERSONAL / BUSINESS DETAILS + OTP + KYC
// ===========================================================================
class PartnerPersonalDetailsScreen extends StatefulWidget {
  final String? preselectedPlanCode;
  const PartnerPersonalDetailsScreen({super.key, this.preselectedPlanCode});

  @override
  State<PartnerPersonalDetailsScreen> createState() =>
      _PartnerPersonalDetailsScreenState();
}

class _PartnerPersonalDetailsScreenState
    extends State<PartnerPersonalDetailsScreen> {
  final _sess = PartnerOnboardingSession.instance;
  final _formKey = GlobalKey<FormState>();

  String _regType = 'individual';
  bool _saving = false;
  bool _uploadingDoc = false;
  bool _declarations = false;
  bool _terms = false;

  // OTP state
  bool _emailVerified = false;
  bool _mobileVerified = false;
  bool _sendingEmailOtp = false;
  bool _sendingMobileOtp = false;
  bool _verifyingEmailOtp = false;
  bool _verifyingMobileOtp = false;
  bool _emailOtpSent = false;
  bool _mobileOtpSent = false;
  int _emailCooldown = 0;
  int _mobileCooldown = 0;
  Timer? _cooldownTimer;

  // Controllers
  final _fullName = TextEditingController();
  final _dob = TextEditingController();
  final _bizName = TextEditingController();
  String _bizType = 'Private Limited';
  final _authRep = TextEditingController();
  final _bizReg = TextEditingController();
  final _gstin = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _emailOtpCtrl = TextEditingController();
  final _mobileOtpCtrl = TextEditingController();
  final _address = TextEditingController();
  final _state = TextEditingController();
  final _district = TextEditingController();
  final _pincode = TextEditingController();
  final _pan = TextEditingController();
  final _aadhaar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _sess.ensureLoaded(refreshApp: true);
    if (widget.preselectedPlanCode != null &&
        widget.preselectedPlanCode!.isNotEmpty) {
      await _sess.ensureDraftCreated();
    }
    _hydrateFromSession();
  }

  void _hydrateFromSession() {
    final a = _sess.application;
    if (a.isEmpty) return;
    _regType = '${a['registration_type'] ?? 'individual'}';
    _fullName.text = '${a['full_name'] ?? ''}';
    _dob.text = '${a['date_of_birth'] ?? ''}';
    _bizName.text = '${a['legal_business_name'] ?? ''}';
    if ('${a['business_type'] ?? ''}'.isNotEmpty) {
      _bizType = '${a['business_type']}';
    }
    _authRep.text = '${a['authorized_representative'] ?? ''}';
    _bizReg.text = '${a['business_registration_number'] ?? ''}';
    _gstin.text = '${a['gstin'] ?? ''}';
    _email.text = '${a['email'] ?? ''}';
    _phone.text = '${a['phone'] ?? ''}';
    _address.text = '${a['address'] ?? ''}';
    _state.text = '${a['state'] ?? ''}';
    _district.text = '${a['district'] ?? ''}';
    _pincode.text = '${a['pincode'] ?? ''}';
    _emailVerified = a['email_verified'] == true;
    _mobileVerified = a['phone_verified'] == true;
    _declarations = a['declarations_accepted'] == true;
    _terms = a['terms_accepted'] == true;
    if (mounted) setState(() {});
  }

  void _startCooldownTick() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        if (_emailCooldown > 0) _emailCooldown--;
        if (_mobileCooldown > 0) _mobileCooldown--;
        if (_emailCooldown == 0 && _mobileCooldown == 0) t.cancel();
      });
    });
  }

  Future<void> _sendOtp(String channel) async {
    final target =
        channel == 'email' ? _email.text.trim() : _phone.text.trim();
    if (target.isEmpty) {
      showMasterToast(
        context,
        channel == 'email'
            ? 'Enter email address first'
            : 'Enter 10-digit mobile number first',
        isError: true,
      );
      return;
    }
    setState(() {
      if (channel == 'email') {
        _sendingEmailOtp = true;
      } else {
        _sendingMobileOtp = true;
      }
    });
    try {
      await _sess.ensureDraftCreated(registrationType: _regType);
      await _sess.sendOtp(channel: channel, targetValue: target);
      if (!mounted) return;
      setState(() {
        if (channel == 'email') {
          _emailOtpSent = true;
          _emailCooldown = 30;
        } else {
          _mobileOtpSent = true;
          _mobileCooldown = 30;
        }
      });
      _startCooldownTick();
      showMasterToast(
        context,
        'OTP sent to ${channel == 'email' ? target : 'mobile $target'}.',
      );
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          if (channel == 'email') {
            _sendingEmailOtp = false;
          } else {
            _sendingMobileOtp = false;
          }
        });
      }
    }
  }

  Future<void> _verifyOtp(String channel) async {
    final code = channel == 'email'
        ? _emailOtpCtrl.text.trim()
        : _mobileOtpCtrl.text.trim();
    if (code.length < 4) {
      showMasterToast(context, 'Enter the 6-digit OTP code.', isError: true);
      return;
    }
    setState(() {
      if (channel == 'email') {
        _verifyingEmailOtp = true;
      } else {
        _verifyingMobileOtp = true;
      }
    });
    try {
      final res = await _sess.verifyOtp(channel: channel, otpCode: code);
      if (!mounted) return;
      setState(() {
        _emailVerified = res['email_verified'] == true;
        _mobileVerified = res['phone_verified'] == true;
      });
      showMasterToast(context, '${channel == 'email' ? 'Email' : 'Mobile'} verified.');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() {
          if (channel == 'email') {
            _verifyingEmailOtp = false;
          } else {
            _verifyingMobileOtp = false;
          }
        });
      }
    }
  }

  Future<void> _uploadKycDoc(String docType) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (res == null || res.files.isEmpty || res.files.first.bytes == null) {
      return;
    }
    setState(() => _uploadingDoc = true);
    try {
      await _sess.ensureDraftCreated(registrationType: _regType);
      final f = res.files.first;
      await _sess.uploadDocument(
        bytes: f.bytes!,
        filename: f.name,
        docType: docType,
        docLabel: f.name,
      );
      if (mounted) showMasterToast(context, '${f.name} attached.');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingDoc = false);
    }
  }

  Future<void> _submit({required bool advance}) async {
    if (!_formKey.currentState!.validate()) return;
    if (!_declarations || !_terms) {
      showMasterToast(
        context,
        'Please accept both partner declarations and Terms & Conditions.',
        isError: true,
      );
      return;
    }
    if (advance && (!_emailVerified || !_mobileVerified)) {
      showMasterToast(
        context,
        'Please complete both Email OTP and Mobile OTP verification before proceeding.',
        isError: true,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final hasPrevKyc = '${_sess.kyc['pan_masked'] ?? ''}'.isNotEmpty;
      final panClean = _pan.text.trim().toUpperCase();
      if (!hasPrevKyc && panClean.isEmpty) {
        throw Exception('Valid 10-character PAN number is required.');
      }
      if (_regType == 'individual' &&
          !hasPrevKyc &&
          _aadhaar.text.trim().length != 12) {
        throw Exception('Valid 12-digit Aadhaar number is required for KYC.');
      }

      await _sess.savePersonalDetails({
        'registration_type': _regType,
        'full_name': _fullName.text.trim(),
        'date_of_birth': _dob.text.trim(),
        'legal_business_name': _bizName.text.trim(),
        'business_type': _bizType,
        'authorized_representative': _authRep.text.trim(),
        'business_registration_number': _bizReg.text.trim(),
        'gstin': _gstin.text.trim().toUpperCase(),
        'email': _email.text.trim(),
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'country': 'India',
        'state': _state.text.trim(),
        'district': _district.text.trim(),
        'pincode': _pincode.text.trim(),
        if (panClean.isNotEmpty) 'pan_number': panClean,
        if (_aadhaar.text.trim().isNotEmpty)
          'aadhaar_number': _aadhaar.text.trim(),
        'declarations_accepted': _declarations,
        'terms_accepted': _terms,
      });
      if (!mounted) return;
      if (advance) {
        context.go('/partner/onboarding/financial-details');
      } else {
        showMasterToast(
          context,
          'Draft saved (${_sess.applicationCode ?? ''}). You can resume anytime.',
        );
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    for (final c in [
      _fullName,
      _dob,
      _bizName,
      _authRep,
      _bizReg,
      _gstin,
      _email,
      _phone,
      _emailOtpCtrl,
      _mobileOtpCtrl,
      _address,
      _state,
      _district,
      _pincode,
      _pan,
      _aadhaar,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maskedPan = '${_sess.kyc['pan_masked'] ?? ''}';
    final last4Aadhaar = '${_sess.kyc['aadhaar_last4'] ?? ''}';

    return PartnerOnboardingShell(
      currentStep: 1,
      onStartFresh: () async {
        await _sess.clearDraft();
        _hydrateFromSession();
      },
      child: _whiteCard(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Step 1 — ${_regType == 'individual' ? 'Personal' : 'Business'} & KYC Verification',
                style: ShamiitPalette.sans(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: ShamiitPalette.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose your registration mode and verify your email, mobile, and KYC credentials.',
                style: ShamiitPalette.sans(
                    fontSize: 13.5, color: ShamiitPalette.inkMuted),
              ),
              const SizedBox(height: 16),
              _segmentedPill<String>(
                value: _regType,
                options: const [
                  ('individual', 'Individual Partner', Icons.person_outline_rounded),
                  ('business', 'Business Entity', Icons.apartment_rounded),
                ],
                onChanged: (v) => setState(() => _regType = v),
              ),
              const SizedBox(height: 20),

              if (_regType == 'individual') ...[
                TextFormField(
                  controller: _fullName,
                  decoration: _fieldDeco('Full Legal Name *', hint: 'As on PAN Card'),
                  validator: (v) =>
                      (v == null || v.trim().length < 2) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dob,
                  decoration: _fieldDeco('Date of Birth (YYYY-MM-DD)',
                      hint: 'e.g. 1992-05-15'),
                ),
              ] else ...[
                TextFormField(
                  controller: _bizName,
                  decoration: _fieldDeco('Legal Business Name *',
                      hint: 'Registered entity name'),
                  validator: (v) =>
                      (v == null || v.trim().length < 2) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                _responsiveRow([
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _bizType,
                    decoration: _fieldDeco('Business Type *'),
                    items: const [
                      'Private Limited',
                      'LLP',
                      'Partnership',
                      'Proprietorship',
                      'Trust / Society',
                    ]
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _bizType = v ?? _bizType),
                  ),
                  TextFormField(
                    controller: _authRep,
                    decoration: _fieldDeco('Authorized Representative *',
                        hint: 'Director / Signatory'),
                    validator: (v) => (v == null || v.trim().length < 2)
                        ? 'Required'
                        : null,
                  ),
                ]),
                const SizedBox(height: 12),
                _responsiveRow([
                  TextFormField(
                    controller: _bizReg,
                    decoration: _fieldDeco(
                        'Registration / CIN / Udyam No.',
                        hint: 'Optional'),
                  ),
                  TextFormField(
                    controller: _gstin,
                    decoration: _fieldDeco('GSTIN (where applicable)',
                        hint: '15-char GSTIN'),
                  ),
                ]),
              ],

              const SizedBox(height: 18),
              // Email + Independent OTP
              _OtpFieldBlock(
                label: _regType == 'business'
                    ? 'Business Email Address *'
                    : 'Email Address *',
                controller: _email,
                otpController: _emailOtpCtrl,
                verified: _emailVerified,
                otpSent: _emailOtpSent,
                sending: _sendingEmailOtp,
                verifying: _verifyingEmailOtp,
                cooldown: _emailCooldown,
                onSendOtp: () => _sendOtp('email'),
                onVerifyOtp: () => _verifyOtp('email'),
              ),
              const SizedBox(height: 12),
              // Mobile + Independent OTP
              _OtpFieldBlock(
                label: _regType == 'business'
                    ? 'Business Mobile Number *'
                    : 'Mobile Number *',
                controller: _phone,
                otpController: _mobileOtpCtrl,
                verified: _mobileVerified,
                otpSent: _mobileOtpSent,
                sending: _sendingMobileOtp,
                verifying: _verifyingMobileOtp,
                cooldown: _mobileCooldown,
                onSendOtp: () => _sendOtp('mobile'),
                onVerifyOtp: () => _verifyOtp('mobile'),
              ),

              const SizedBox(height: 16),
              TextFormField(
                controller: _address,
                decoration: _fieldDeco(
                  _regType == 'business'
                      ? 'Registered Business Address *'
                      : 'Residential Address *',
                ),
                validator: (v) =>
                    (v == null || v.trim().length < 5) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              _responsiveRow([
                TextFormField(
                  controller: _state,
                  decoration: _fieldDeco('State *', hint: 'Uttar Pradesh'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                TextFormField(
                  controller: _district,
                  decoration: _fieldDeco('District / City', hint: 'Noida'),
                ),
                TextFormField(
                  controller: _pincode,
                  decoration: _fieldDeco('PIN Code *', hint: '201301'),
                  validator: (v) =>
                      (v == null || v.trim().length < 4) ? 'Required' : null,
                ),
              ], gap: 10),
              const SizedBox(height: 14),
              _responsiveRow([
                TextFormField(
                  controller: _pan,
                  decoration: _fieldDeco(
                    maskedPan.isNotEmpty
                        ? 'PAN Verified ($maskedPan)'
                        : 'PAN Number *',
                    hint: 'ABCDE1234F',
                  ),
                ),
                if (_regType == 'individual')
                  TextFormField(
                    controller: _aadhaar,
                    obscureText: true,
                    maxLength: 12,
                    decoration: _fieldDeco(
                      last4Aadhaar.isNotEmpty
                          ? 'Aadhaar Tokenized (XXXX-$last4Aadhaar)'
                          : 'Aadhaar Number (12 digits) *',
                      hint: 'Tokenized securely (last 4 only stored)',
                    ).copyWith(counterText: ''),
                  ),
              ]),

              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        _uploadingDoc ? null : () => _uploadKycDoc('pan_card'),
                    icon: const Icon(Icons.upload_file_rounded, size: 17),
                    label: Text(_uploadingDoc
                        ? 'Uploading...'
                        : 'Upload KYC / Business Doc (${_sess.documents.length})'),
                  ),
                  if (_sess.documents.isNotEmpty)
                    Text(
                      'Attached: ${_sess.documents.map((d) => d['file_name']).join(', ')}',
                      style: ShamiitPalette.sans(
                          fontSize: 12, color: const Color(0xFF059669)),
                    ),
                ],
              ),

              const SizedBox(height: 14),
              CheckboxListTile(
                value: _declarations,
                onChanged: (v) => setState(() => _declarations = v == true),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'I confirm all KYC/business details are accurate and consent to masked Aadhaar & PAN compliance verification.',
                  style: ShamiitPalette.sans(fontSize: 12.5),
                ),
              ),
              CheckboxListTile(
                value: _terms,
                onChanged: (v) => setState(() => _terms = v == true),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'I agree to the EduSHAMIIT Authorized Partner Program Terms & Conditions and Territory Code of Conduct.',
                  style: ShamiitPalette.sans(fontSize: 12.5),
                ),
              ),

              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => _submit(advance: false),
                    child: const Text('Save Draft'),
                  ),
                  _primaryCtaButton(
                    label: 'Continue to Financial Details →',
                    loading: _saving,
                    onPressed: () => _submit(advance: true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OtpFieldBlock extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final TextEditingController otpController;
  final bool verified;
  final bool otpSent;
  final bool sending;
  final bool verifying;
  final int cooldown;
  final VoidCallback onSendOtp;
  final VoidCallback onVerifyOtp;

  const _OtpFieldBlock({
    required this.label,
    required this.controller,
    required this.otpController,
    required this.verified,
    required this.otpSent,
    required this.sending,
    required this.verifying,
    required this.cooldown,
    required this.onSendOtp,
    required this.onVerifyOtp,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: controller,
                enabled: !verified,
                decoration: _fieldDeco(label).copyWith(
                  suffixIcon: verified
                      ? const Icon(Icons.verified_rounded,
                          color: Color(0xFF10B981))
                      : null,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
            ),
            const SizedBox(width: 10),
            if (!verified)
              ElevatedButton(
                onPressed: (sending || cooldown > 0) ? null : onSendOtp,
                style: ElevatedButton.styleFrom(
                  backgroundColor: ShamiitPalette.navyCard,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                ),
                child: Text(
                  sending
                      ? 'Sending...'
                      : (cooldown > 0
                          ? 'Resend (${cooldown}s)'
                          : (otpSent ? 'Resend OTP' : 'Send OTP')),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ],
        ),
        if (!verified && otpSent) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: otpController,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: _fieldDeco('Enter 6-Digit OTP')
                      .copyWith(counterText: ''),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: verifying ? null : onVerifyOtp,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                ),
                child: Text(verifying ? 'Verifying...' : 'Verify OTP'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ===========================================================================
// SCREEN 5 — ONBOARDING STEP 2: FINANCIAL DETAILS & FUNDING CHOICE
// ===========================================================================
class PartnerFinancialDetailsScreen extends StatefulWidget {
  const PartnerFinancialDetailsScreen({super.key});

  @override
  State<PartnerFinancialDetailsScreen> createState() =>
      _PartnerFinancialDetailsScreenState();
}

class _PartnerFinancialDetailsScreenState
    extends State<PartnerFinancialDetailsScreen> {
  final _sess = PartnerOnboardingSession.instance;
  bool _saving = false;
  String _earningType = 'Business Owner';
  String _incomeRange = '10-25L';
  String _bizCategory = 'EdTech / IT Services';
  String _turnoverRange = '25L-1Cr';
  String _experience = '3-5 years';
  String _budget = '2-5L';
  String _funding = 'self_funded';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _sess.ensureLoaded(refreshApp: true);
    final a = _sess.application;
    if (a.isNotEmpty) {
      if ('${a['earning_type'] ?? ''}'.isNotEmpty) {
        _earningType = '${a['earning_type']}';
      }
      if ('${a['annual_income_range'] ?? ''}'.isNotEmpty) {
        _incomeRange = '${a['annual_income_range']}';
      }
      if ('${a['annual_turnover_range'] ?? ''}'.isNotEmpty) {
        _turnoverRange = '${a['annual_turnover_range']}';
      }
      if ('${a['business_category'] ?? ''}'.isNotEmpty) {
        _bizCategory = '${a['business_category']}';
      }
      if ('${a['business_experience'] ?? ''}'.isNotEmpty) {
        _experience = '${a['business_experience']}';
      }
      if ('${a['investment_budget'] ?? ''}'.isNotEmpty) {
        _budget = '${a['investment_budget']}';
      }
      if ('${a['funding_type'] ?? ''}'.isNotEmpty) {
        _funding = '${a['funding_type']}';
      }
      if (mounted) setState(() {});
    }
  }

  List<String> _cfgList(String key, List<String> fallback) {
    final v = _sess.financialRanges[key];
    if (v is List && v.isNotEmpty) return v.map((e) => '$e').toList();
    return fallback;
  }

  Future<void> _saveAndContinue() async {
    setState(() => _saving = true);
    try {
      await _sess.saveFinancialDetails({
        'earning_type': _earningType,
        'annual_income_range': _incomeRange,
        'annual_turnover_range': _turnoverRange,
        'business_category': _bizCategory,
        'business_experience': _experience,
        'investment_budget': _budget,
        'funding_type': _funding,
      });
      if (!mounted) return;
      context.go('/partner/onboarding/zone-selection');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBiz = _sess.application['registration_type'] == 'business';
    final budgets = _cfgList('budgets', ['< 1L', '1-2L', '2-5L', '5-10L', '10L+']);
    final incomes =
        _cfgList('individual_income', ['< 5L', '5-10L', '10-25L', '25-50L', '50L+']);
    final turnovers = _cfgList(
        'business_turnover', ['< 25L', '25L-1Cr', '1Cr-5Cr', '5Cr+']);

    if (!budgets.contains(_budget)) _budget = budgets.first;
    if (!incomes.contains(_incomeRange)) _incomeRange = incomes.first;
    if (!turnovers.contains(_turnoverRange)) _turnoverRange = turnovers.first;

    return PartnerOnboardingShell(
      currentStep: 2,
      heroTitle: 'Financial Readiness & Funding Mode',
      heroSubtitle:
          'Configure your partnership budget and choose Self-Funded instant activation or EduSHAMIIT Partner Financing.',
      child: _whiteCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Step 2 — Financial Details (${isBiz ? 'Business' : 'Individual'})',
              style: ShamiitPalette.sans(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 16),
            if (!isBiz) ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _earningType,
                decoration: _fieldDeco('Earning / Employment Type *'),
                items: const [
                  'Business Owner',
                  'Education Consultant',
                  'Salaried Professional',
                  'Independent Distributor',
                ]
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) =>
                    setState(() => _earningType = v ?? _earningType),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _incomeRange,
                decoration: _fieldDeco('Annual Salary / Income Range *'),
                items: incomes
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) =>
                    setState(() => _incomeRange = v ?? _incomeRange),
              ),
            ] else ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _bizCategory,
                decoration: _fieldDeco('Business Category *'),
                items: const [
                  'EdTech / IT Services',
                  'System Integrator / Hardware',
                  'Education Consultancy',
                  'Regional Distribution Network',
                ]
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) =>
                    setState(() => _bizCategory = v ?? _bizCategory),
              ),
              const SizedBox(height: 12),
              _responsiveRow([
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _turnoverRange,
                  decoration: _fieldDeco('Annual Turnover *'),
                  items: turnovers
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _turnoverRange = v ?? _turnoverRange),
                ),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _experience,
                  decoration: _fieldDeco('Business Experience *'),
                  items: const [
                    '< 1 year',
                    '1-3 years',
                    '3-5 years',
                    '5+ years',
                  ]
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _experience = v ?? _experience),
                ),
              ]),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _budget,
              decoration: _fieldDeco('Planned Investment Budget *'),
              items: budgets
                  .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                  .toList(),
              onChanged: (v) => setState(() => _budget = v ?? _budget),
            ),

            const SizedBox(height: 22),
            Text(
              'Select Your Funding Option *',
              style: ShamiitPalette.sans(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 10),
            _responsiveRow([
              _FundingOptionCard(
                title: 'Self Funded',
                sub: 'Instant UPI / Card / NetBanking checkout & immediate activation.',
                icon: Icons.bolt_rounded,
                selected: _funding == 'self_funded',
                onTap: () => setState(() => _funding = 'self_funded'),
              ),
              _FundingOptionCard(
                title: 'Partner Loan',
                sub: 'Submit to Finance Desk for credit approval & deferred activation.',
                icon: Icons.account_balance_rounded,
                selected: _funding == 'loan',
                onTap: () => setState(() => _funding = 'loan'),
              ),
            ]),
            const SizedBox(height: 22),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      context.go('/partner/onboarding/personal-details'),
                  child: const Text('← Personal / Business'),
                ),
                _primaryCtaButton(
                  label: 'Continue to Zone & Plan →',
                  loading: _saving,
                  onPressed: _saveAndContinue,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FundingOptionCard extends StatelessWidget {
  final String title;
  final String sub;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _FundingOptionCard({
    required this.title,
    required this.sub,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF5F3FF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? ShamiitPalette.violet : const Color(0xFFE2E8F0),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon,
                color: selected ? ShamiitPalette.violet : Colors.black54),
            const SizedBox(height: 8),
            Text(
              title,
              style: ShamiitPalette.sans(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              sub,
              style: ShamiitPalette.sans(
                  fontSize: 12, color: ShamiitPalette.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// SCREEN 6 — ONBOARDING STEP 3: ZONE SELECTION & PLAN RECOMMENDATION
// ===========================================================================
class PartnerZoneSelectionScreen extends StatefulWidget {
  const PartnerZoneSelectionScreen({super.key});

  @override
  State<PartnerZoneSelectionScreen> createState() =>
      _PartnerZoneSelectionScreenState();
}

class _PartnerZoneSelectionScreenState
    extends State<PartnerZoneSelectionScreen> {
  final _sess = PartnerOnboardingSession.instance;
  bool _wantsDedicated = true;
  String _zoneType = 'domestic';
  String? _selectedZoneId;
  String? _selectedPlanCode;
  double _radiusKm = 50;
  bool _checking = false;
  bool _saving = false;
  Map<String, dynamic>? _availability;

  final _country = TextEditingController(text: 'India');
  final _state = TextEditingController();
  final _district = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _sess.ensureLoaded(refreshApp: true);
    final a = _sess.application;
    if (a.isNotEmpty) {
      _wantsDedicated = a['wants_dedicated_zone'] ?? true;
      if ('${a['zone_type'] ?? ''}' == 'international') {
        _zoneType = 'international';
      }
      _selectedZoneId = a['zone_id']?.toString();
      _selectedPlanCode = a['plan_code']?.toString();
      if ('${a['zone_country'] ?? ''}'.isNotEmpty) {
        _country.text = '${a['zone_country']}';
      }
      _state.text = '${a['zone_state'] ?? a['state'] ?? ''}';
      _district.text = '${a['zone_district'] ?? a['district'] ?? ''}';
      _city.text = '${a['zone_city'] ?? ''}';
      _pincode.text = '${a['zone_pincode'] ?? a['pincode'] ?? ''}';
    }
    if ((_selectedPlanCode == null || _selectedPlanCode!.isEmpty) &&
        _sess.plans.isNotEmpty) {
      final rec = _sess.plans.firstWhere(
        (p) => p['is_recommended'] == true,
        orElse: () => _sess.plans.first,
      );
      _selectedPlanCode = '${rec['code'] ?? ''}';
    }
    if (mounted) setState(() {});
  }

  Future<void> _checkAvailability() async {
    setState(() => _checking = true);
    try {
      final res = await _sess.checkZoneAvailability({
        'wants_dedicated_zone': _wantsDedicated,
        'zone_type': _zoneType,
        'country': _zoneType == 'domestic' ? 'India' : _country.text.trim(),
        'state': _state.text.trim(),
        'district': _district.text.trim(),
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'coverage_radius_km': _radiusKm.round(),
      });
      if (!mounted) return;
      setState(() {
        _availability = res;
        if (res['zone_id'] != null) _selectedZoneId = '${res['zone_id']}';
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _saveAndContinue() async {
    if (_selectedPlanCode == null || _selectedPlanCode!.isEmpty) {
      showMasterToast(context, 'Select a partner plan to continue.',
          isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await _sess.selectZone({
        'wants_dedicated_zone': _wantsDedicated,
        'zone_type': _zoneType,
        'country': _zoneType == 'domestic' ? 'India' : _country.text.trim(),
        'state': _state.text.trim(),
        'district': _district.text.trim(),
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'coverage_radius_km': _radiusKm.round(),
        if (_selectedZoneId != null) 'zone_id': _selectedZoneId,
      });
      await _sess.selectPlan(_selectedPlanCode!);
      if (!mounted) return;
      context.go('/partner/onboarding/payment');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _country.dispose();
    _state.dispose();
    _district.dispose();
    _city.dispose();
    _pincode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plans = _sess.plans;
    final zones = _sess.catalogZones;
    final availOk = _availability?['available'] == true;
    final hasCheck = _availability != null;

    return PartnerOnboardingShell(
      currentStep: 3,
      heroTitle: 'Territory Lock & Partner Plan',
      heroSubtitle:
          'Reserve an exclusive India or International territory, or proceed with flexible multi-region partner distribution.',
      child: _whiteCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Step 3 — Territory Zone & Plan Selection',
              style: ShamiitPalette.sans(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Do you want a dedicated sales territory?',
              style: ShamiitPalette.sans(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 8),
            _segmentedPill<bool>(
              value: _wantsDedicated,
              options: const [
                (true, 'Yes — Dedicated Exclusive Territory', Icons.location_on_outlined),
                (false, 'No — Show All Open Plans', Icons.public_rounded),
              ],
              onChanged: (v) => setState(() {
                _wantsDedicated = v;
                _availability = null;
              }),
            ),

            if (_wantsDedicated) ...[
              const SizedBox(height: 16),
              _segmentedPill<String>(
                value: _zoneType,
                options: const [
                  ('domestic', 'India (Domestic)', Icons.flag_outlined),
                  ('international', 'International', Icons.flight_takeoff_rounded),
                ],
                onChanged: (v) => setState(() {
                  _zoneType = v;
                  _availability = null;
                }),
              ),
              const SizedBox(height: 12),
              if (zones.isNotEmpty)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: zones.any((z) => '${z['id']}' == _selectedZoneId)
                      ? _selectedZoneId
                      : null,
                  decoration: _fieldDeco(
                      'Quick Select Available Territory Zone (Optional)'),
                  items: zones
                      .where((z) => '${z['zone_type']}' == _zoneType)
                      .map((z) => DropdownMenuItem(
                            value: '${z['id']}',
                            child: Text(
                              '${z['zone_name']} (${z['state'] ?? z['country']}) — ${z['availability_status']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (zid) {
                    final z = zones.firstWhere(
                      (e) => '${e['id']}' == zid,
                      orElse: () => {},
                    );
                    if (z.isNotEmpty) {
                      setState(() {
                        _selectedZoneId = zid;
                        _country.text = '${z['country'] ?? 'India'}';
                        _state.text = '${z['state'] ?? ''}';
                        _district.text = '${z['district'] ?? ''}';
                        _city.text = '${z['city'] ?? ''}';
                        _pincode.text = '${z['pincode'] ?? ''}';
                        _availability = null;
                      });
                    }
                  },
                ),
              const SizedBox(height: 12),
              if (_zoneType == 'domestic')
                _responsiveRow([
                  TextField(
                    controller: _state,
                    decoration: _fieldDeco('State *', hint: 'Uttar Pradesh'),
                  ),
                  TextField(
                    controller: _district,
                    decoration:
                        _fieldDeco('District', hint: 'Gautam Buddha Nagar'),
                  ),
                  TextField(
                    controller: _pincode,
                    decoration: _fieldDeco('PIN Code *', hint: '201301'),
                  ),
                ], gap: 10)
              else
                _responsiveRow([
                  TextField(
                    controller: _country,
                    decoration:
                        _fieldDeco('Country *', hint: 'United Arab Emirates'),
                  ),
                  TextField(
                    controller: _state,
                    decoration: _fieldDeco('State / Region', hint: 'Dubai'),
                  ),
                  TextField(
                    controller: _city,
                    decoration:
                        _fieldDeco('City / Territory *', hint: 'Dubai Metro'),
                  ),
                ], gap: 10),
              const SizedBox(height: 10),
              _responsiveRow([
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Coverage Radius: ${_radiusKm.round()} KM',
                      style: ShamiitPalette.sans(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    Slider(
                      value: _radiusKm,
                      min: 10,
                      max: 150,
                      divisions: 14,
                      onChanged: (v) => setState(() => _radiusKm = v),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ElevatedButton.icon(
                    onPressed: _checking ? null : _checkAvailability,
                    icon: const Icon(Icons.radar_rounded, size: 17),
                    label: Text(_checking ? 'Checking...' : 'Check Availability'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ShamiitPalette.navyCard,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
              ]),
              if (hasCheck)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: availOk
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: availOk
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444),
                    ),
                  ),
                  child: Text(
                    availOk
                        ? 'Territory is AVAILABLE! Zone surcharge: ${PartnerOnboardingSession.formatInr((_availability?['zone_surcharge'] as num?) ?? 0)}'
                        : '${_availability?['conflict_reason'] ?? 'Selected exclusive zone is unavailable.'}',
                    style: ShamiitPalette.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: availOk
                          ? const Color(0xFF047857)
                          : const Color(0xFFB91C1C),
                    ),
                  ),
                ),
            ],

            const SizedBox(height: 22),
            Text(
              'Select EduSHAMIIT Partner Plan *',
              style: ShamiitPalette.sans(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 10),
            for (final p in plans) ...[
              Builder(builder: (_) {
                final code = '${p['code'] ?? ''}';
                final selected = _selectedPlanCode == code;
                final fee = (p['one_time_fee'] as num?) ?? 0;
                final rec = p['is_recommended'] == true;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    onTap: () => setState(() => _selectedPlanCode = code),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFFF5F3FF)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected
                              ? ShamiitPalette.violet
                              : const Color(0xFFE2E8F0),
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: selected
                                ? ShamiitPalette.violet
                                : Colors.black45,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '${p['name'] ?? code}',
                                      style: ShamiitPalette.sans(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: ShamiitPalette.ink,
                                      ),
                                    ),
                                    if (rec) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: ShamiitPalette.violet,
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: const Text(
                                          'RECOMMENDED',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  'Up to ${p['max_institutes']} Institutes • ${p['revenue_share_pct']}% Rev Share • ${p['support_level']}',
                                  style: ShamiitPalette.sans(
                                      fontSize: 12,
                                      color: ShamiitPalette.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            PartnerOnboardingSession.formatInr(fee),
                            style: ShamiitPalette.sans(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: ShamiitPalette.violet,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                OutlinedButton(
                  onPressed: () =>
                      context.go('/partner/onboarding/financial-details'),
                  child: const Text('← Financial Details'),
                ),
                _primaryCtaButton(
                  label: 'Continue to Payment / Loan →',
                  loading: _saving,
                  onPressed: _saveAndContinue,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// SCREEN 7 — ONBOARDING STEP 4: PAYMENT (SELF-FUNDED) OR LOAN SUBMISSION
// ===========================================================================
class PartnerPaymentActivationScreen extends StatefulWidget {
  const PartnerPaymentActivationScreen({super.key});

  @override
  State<PartnerPaymentActivationScreen> createState() =>
      _PartnerPaymentActivationScreenState();
}

class _PartnerPaymentActivationScreenState
    extends State<PartnerPaymentActivationScreen> {
  final _sess = PartnerOnboardingSession.instance;
  String _method = 'upi';
  bool _initiating = false;
  bool _verifying = false;
  bool _submittingLoan = false;
  Map<String, dynamic>? _paymentOrder;
  Map<String, dynamic>? _virtualAccount;
  String? _upiVpa;
  String? _razorpayKeyId;
  int _amountPaise = 0;
  Map<String, dynamic> _prefill = {};
  final _utrCtrl = TextEditingController();
  final _loanNotesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _sess.ensureLoaded(refreshApp: true);
  }

  Future<void> _initiatePayment({bool launchRazorpay = true}) async {
    setState(() => _initiating = true);
    try {
      final res = await _sess.initiatePayment(_method);
      if (!mounted) return;
      final pay = (res['payment'] as Map?)?.cast<String, dynamic>();
      final keyId = res['razorpay_key_id']?.toString();
      final paise = (res['amount_paise'] as num?)?.toInt() ?? 0;
      final prefill = (res['prefill'] as Map?)?.cast<String, dynamic>() ?? {};
      setState(() {
        _paymentOrder = pay;
        _virtualAccount = (res['virtual_account'] as Map?)?.cast<String, dynamic>();
        _upiVpa = res['upi_vpa']?.toString();
        _razorpayKeyId = keyId;
        _amountPaise = paise;
        _prefill = prefill;
      });
      if (res['gateway_error'] != null) {
        showMasterToast(context, '${res['gateway_error']}', isError: true);
      }
      final gwName = '${pay?['gateway_name'] ?? ''}';
      final gwOrderId = '${pay?['gateway_order_id'] ?? ''}';
      if (launchRazorpay &&
          gwName == 'razorpay' &&
          keyId != null &&
          keyId.isNotEmpty &&
          gwOrderId.startsWith('order_')) {
        await _openRazorpayModal(
          paymentId: '${pay?['id'] ?? ''}',
          keyId: keyId,
          orderId: gwOrderId,
          amountPaise: paise > 0
              ? paise
              : (((pay?['total_amount'] as num?) ?? 0) * 100).round(),
          prefill: prefill,
        );
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _initiating = false);
    }
  }

  Future<void> _openRazorpayModal({
    required String paymentId,
    required String keyId,
    required String orderId,
    required int amountPaise,
    required Map<String, dynamic> prefill,
  }) async {
    setState(() => _verifying = true);
    try {
      final result = await openRazorpayCheckout(
        keyId: keyId,
        orderId: orderId,
        amountPaise: amountPaise,
        currency: 'INR',
        companyName: 'SHAMIIT — Shami Innovation & Technologies LLP',
        description:
            'EduSHAMIIT Partner Activation (${_sess.applicationCode ?? 'Partner'})',
        prefillName: prefill['name']?.toString(),
        prefillEmail: prefill['email']?.toString(),
        prefillContact: prefill['contact']?.toString(),
      );
      if (!mounted) return;
      if (result['status'] == 'success') {
        final verified = await _sess.verifyPayment(
          paymentId: paymentId,
          gatewayOrderId: result['razorpay_order_id']?.toString(),
          gatewayPaymentId: result['razorpay_payment_id']?.toString(),
          gatewaySignature: result['razorpay_signature']?.toString(),
        );
        if (!mounted) return;
        if (verified['payment_status'] == 'successful') {
          showMasterToast(
              context, 'Razorpay payment verified! Partner account active.');
          context.go('/partner/onboarding/success');
          return;
        }
      } else {
        final err = result['error']?.toString() ?? 'Checkout cancelled';
        if (err.isNotEmpty) {
          showMasterToast(
            context,
            err,
            isError: result['status'] == 'failed',
          );
        }
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _verifyUpiReference() async {
    final utr = _utrCtrl.text.trim();
    if (utr.length < 6) {
      showMasterToast(context, 'Enter valid UPI / Bank UTR reference (min 6 chars).',
          isError: true);
      return;
    }
    setState(() => _verifying = true);
    try {
      final res = await _sess.verifyPayment(
        paymentId: '${_paymentOrder?['id']}',
        upiReference: utr,
      );
      if (!mounted) return;
      if (res['payment_status'] == 'successful') {
        context.go('/partner/onboarding/success');
      } else {
        showMasterToast(
          context,
          '${res['message'] ?? 'Payment reference submitted for verification.'}',
        );
        context.go(
          '/partner/application/track?ref=${Uri.encodeComponent(_sess.applicationCode ?? '')}',
        );
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _submitLoan() async {
    setState(() => _submittingLoan = true);
    try {
      final res = await _sess.submitLoanApplication(
        notes: _loanNotesCtrl.text.trim(),
      );
      if (!mounted) return;
      final lref = '${res['loan_reference'] ?? _sess.loanReference ?? ''}';
      context.go('/partner/onboarding/loan-submitted?ref=${Uri.encodeComponent(lref)}');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _submittingLoan = false);
    }
  }

  @override
  void dispose() {
    _utrCtrl.dispose();
    _loanNotesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application;
    final isLoan = '${a['funding_type'] ?? 'self_funded'}' == 'loan';
    final base = (a['base_amount'] as num?) ?? 0;
    final surcharge = (a['zone_surcharge'] as num?) ?? 0;
    final tax = (a['tax_amount'] as num?) ?? 0;
    final total = (a['total_payable'] as num?) ?? 0;

    return PartnerOnboardingShell(
      currentStep: 4,
      heroTitle:
          isLoan ? 'Partner Loan Application' : 'Payment & Partner Activation',
      heroSubtitle: isLoan
          ? 'Review your partner financing application summary and submit cleanly for Finance Desk credit approval.'
          : 'Complete verified GST-invoiced settlement via UPI or Gateway to activate your Partner ID & Portal immediately.',
      child: _whiteCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isLoan
                  ? 'Step 4 — Submit Loan Financing Application'
                  : 'Step 4 — Order Summary & Payment Collection',
              style: ShamiitPalette.sans(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: ShamiitPalette.ink,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  _PriceRow('Selected Plan', '${a['plan_code'] ?? 'Not Selected'}'),
                  _PriceRow('Territory / Zone', '${a['zone_summary'] ?? 'Pan-Territory'}'),
                  _PriceRow('Base Plan Fee', PartnerOnboardingSession.formatInr(base)),
                  if (surcharge > 0)
                    _PriceRow('Zone Allocation Surcharge',
                        PartnerOnboardingSession.formatInr(surcharge)),
                  _PriceRow('GST (18%)', PartnerOnboardingSession.formatInr(tax)),
                  const Divider(height: 18),
                  _PriceRow(
                    isLoan ? 'Estimated Financing Amount' : 'Total Payable',
                    PartnerOnboardingSession.formatInr(total),
                    bold: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            if (isLoan) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF93C5FD)),
                ),
                child: const Text(
                  'Loan Mode Selected: No immediate payment is collected. Your financial profile, selected plan, and territory preference enter Finance Review directly.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF1E3A8A)),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _loanNotesCtrl,
                maxLines: 3,
                decoration: _fieldDeco(
                  'Additional Financing Notes (Optional)',
                  hint: 'Preferred tenure, GST invoice preference, etc.',
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  OutlinedButton(
                    onPressed: () =>
                        context.go('/partner/onboarding/zone-selection'),
                    child: const Text('← Zone & Plan'),
                  ),
                  _primaryCtaButton(
                    label: 'Submit Loan Application →',
                    loading: _submittingLoan,
                    onPressed: _submitLoan,
                  ),
                ],
              ),
            ] else ...[
              Text(
                'Select Payment Method',
                style: ShamiitPalette.sans(
                    fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              _segmentedPill<String>(
                value: _method,
                options: const [
                  ('upi', 'UPI QR / VPA', Icons.qr_code_2_rounded),
                  ('smart_collect', 'RTGS / NEFT / IMPS (Lowest Fee)', Icons.account_balance_rounded),
                  ('card', 'Credit / Debit Card', Icons.credit_card_rounded),
                  ('netbanking', 'Net Banking', Icons.language_rounded),
                ],
                onChanged: (v) => setState(() {
                  _method = v;
                  _paymentOrder = null;
                  _virtualAccount = null;
                }),
              ),
              const SizedBox(height: 16),
              if (_paymentOrder == null)
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    OutlinedButton(
                      onPressed: () =>
                          context.go('/partner/onboarding/zone-selection'),
                      child: const Text('← Zone & Plan'),
                    ),
                    _primaryCtaButton(
                      label: _sess.isRazorpayEnabled
                          ? 'Pay & Activate via Razorpay (${_method.toUpperCase()}) →'
                          : 'Generate ${_method.toUpperCase()} Payment Order →',
                      loading: _initiating || _verifying,
                      onPressed: () => _initiatePayment(),
                    ),
                  ],
                )
              else ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: ShamiitPalette.violet.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Order Ref: ${_paymentOrder?['transaction_ref']}',
                        style: ShamiitPalette.sans(
                            fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      if ('${_paymentOrder?['gateway_name'] ?? ''}' ==
                              'razorpay' &&
                          (_razorpayKeyId ?? '').isNotEmpty &&
                          '${_paymentOrder?['gateway_order_id'] ?? ''}'
                              .startsWith('order_')) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: _primaryCtaButton(
                            label:
                                'Open Razorpay Checkout Now (UPI / Cards / NetBanking) →',
                            loading: _verifying,
                            onPressed: () => _openRazorpayModal(
                              paymentId: '${_paymentOrder?['id'] ?? ''}',
                              keyId: _razorpayKeyId!,
                              orderId:
                                  '${_paymentOrder?['gateway_order_id'] ?? ''}',
                              amountPaise: _amountPaise > 0
                                  ? _amountPaise
                                  : (((_paymentOrder?['total_amount'] as num?) ??
                                              0) *
                                          100)
                                      .round(),
                              prefill: _prefill,
                            ),
                          ),
                        ),
                      ],
                      if (_virtualAccount != null &&
                          '${_virtualAccount?['account_number'] ?? ''}'
                              .isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF10B981)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.verified_rounded,
                                      size: 16, color: Color(0xFF10B981)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Smart Collect Dedicated Virtual Bank Account (RTGS / NEFT / IMPS)',
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF065F46)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _PriceRow('Account Number',
                                  '${_virtualAccount?['account_number'] ?? ''}'),
                              _PriceRow('IFSC Code',
                                  '${_virtualAccount?['ifsc'] ?? ''}'),
                              _PriceRow('Bank Name',
                                  '${_virtualAccount?['bank_name'] ?? ''}'),
                              _PriceRow('Beneficiary',
                                  '${_virtualAccount?['beneficiary_name'] ?? ''}'),
                              const SizedBox(height: 6),
                              Text(
                                'Transfer exact total via RTGS/NEFT/IMPS for automatic lowest-fee webhook reconciliation, or submit your UTR below.',
                                style: ShamiitPalette.sans(
                                    fontSize: 11.5,
                                    color: ShamiitPalette.inkMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if ('${_paymentOrder?['upi_qr_data'] ?? ''}'.isNotEmpty)
                        Center(
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: QrImageView(
                                  data: '${_paymentOrder!['upi_qr_data']}',
                                  size: 168,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SelectableText(
                                'UPI ID: ${_upiVpa ?? 'edushamiit.partner@upi'}',
                                style: ShamiitPalette.sans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: ShamiitPalette.violet,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _utrCtrl,
                        decoration: _fieldDeco(
                          'Enter UPI / Bank UTR Reference Number *',
                          hint: '12-digit UTR / Bank transaction ID',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _primaryCtaButton(
                            label: 'Submit Payment Reference →',
                            loading: _verifying,
                            onPressed: _verifyUpiReference,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  const _PriceRow(this.label, this.value, {this.bold = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: ShamiitPalette.sans(
                fontSize: bold ? 15 : 13.5,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                color: bold ? ShamiitPalette.ink : ShamiitPalette.inkMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: ShamiitPalette.sans(
                fontSize: bold ? 18 : 13.5,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
                color: bold ? ShamiitPalette.violet : ShamiitPalette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// SCREEN 8 — PAYMENT SUCCESS & ACTIVE PARTNER DASHBOARD
// ===========================================================================
class PartnerPaymentSuccessScreen extends StatefulWidget {
  const PartnerPaymentSuccessScreen({super.key});

  @override
  State<PartnerPaymentSuccessScreen> createState() =>
      _PartnerPaymentSuccessScreenState();
}

class _PartnerPaymentSuccessScreenState
    extends State<PartnerPaymentSuccessScreen> {
  final _sess = PartnerOnboardingSession.instance;

  @override
  void initState() {
    super.initState();
    _sess.ensureLoaded(refreshApp: true);
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application;
    final active = '${a['status']}' == 'ACTIVE';
    final partnerCode = '${a['partner_code'] ?? _sess.applicationCode ?? 'Verified'}';

    return PartnerOnboardingShell(
      currentStep: 5,
      showStepBar: false,
      showLeftShowcase: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: _whiteCard(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor:
                      (active ? const Color(0xFF10B981) : Colors.amber)
                          .withValues(alpha: 0.14),
                  child: Icon(
                    active ? Icons.verified_rounded : Icons.hourglass_top_rounded,
                    size: 40,
                    color: active ? const Color(0xFF10B981) : Colors.amber[800],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  active
                      ? 'Payment Verified & Partner Account Active!'
                      : 'Awaiting Backend Verification',
                  textAlign: TextAlign.center,
                  style: ShamiitPalette.serif(
                      fontSize: 28, color: ShamiitPalette.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  active
                      ? 'Your territory, partner license, and portal provisioning are active.'
                      : 'Only server-verified payment settlement activates partner access. Track real-time confirmation below.',
                  textAlign: TextAlign.center,
                  style: ShamiitPalette.sans(
                      fontSize: 14, color: ShamiitPalette.inkMuted),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Partner ID',
                              style: ShamiitPalette.sans(
                                  fontSize: 13,
                                  color: ShamiitPalette.inkMuted)),
                          Row(
                            children: [
                              Text(
                                partnerCode,
                                style: ShamiitPalette.sans(
                                    fontSize: 14, fontWeight: FontWeight.w800),
                              ),
                              IconButton(
                                icon: const Icon(Icons.copy, size: 15),
                                onPressed: () {
                                  Clipboard.setData(
                                      ClipboardData(text: partnerCode));
                                  showMasterToast(
                                      context, 'Partner ID copied.');
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                      _PriceRow('Selected Plan', '${a['plan_code'] ?? ''}'),
                      _PriceRow('Territory', '${a['zone_summary'] ?? ''}'),
                      _PriceRow('Activation Status',
                          active ? 'ACTIVE' : '${a['status'] ?? 'PENDING'}'),
                      if (a['activated_at'] != null)
                        _PriceRow('Activation Date', '${a['activated_at']}'),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    if (active)
                      _primaryCtaButton(
                        label: 'Go to Partner Login / Portal →',
                        onPressed: () => context.go('/partner/login'),
                      )
                    else
                      _primaryCtaButton(
                        label: 'Track Application Status →',
                        onPressed: () => context.go(
                            '/partner/application/track?ref=${Uri.encodeComponent(_sess.applicationCode ?? '')}'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/partner/activate'),
                      icon: const Icon(Icons.vpn_key_outlined, size: 16),
                      label: const Text('Activate Invite Token'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/contact'),
                      icon: const Icon(Icons.support_agent_rounded, size: 16),
                      label: const Text('Training & Support'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// SCREEN 9 — LOAN APPLICATION SUBMITTED UNDER REVIEW
// ===========================================================================
class PartnerLoanSubmittedScreen extends StatefulWidget {
  final String? loanRef;
  const PartnerLoanSubmittedScreen({super.key, this.loanRef});

  @override
  State<PartnerLoanSubmittedScreen> createState() =>
      _PartnerLoanSubmittedScreenState();
}

class _PartnerLoanSubmittedScreenState
    extends State<PartnerLoanSubmittedScreen> {
  final _sess = PartnerOnboardingSession.instance;

  @override
  void initState() {
    super.initState();
    _sess.ensureLoaded(refreshApp: true);
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application;
    final ref = widget.loanRef?.isNotEmpty == true
        ? widget.loanRef!
        : (_sess.loanReference ?? _sess.applicationCode ?? 'LOAN-ESH');

    return PartnerOnboardingShell(
      currentStep: 5,
      showStepBar: false,
      showLeftShowcase: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: _whiteCard(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: Colors.amber.withValues(alpha: 0.16),
                  child: Icon(Icons.hourglass_bottom_rounded,
                      size: 38, color: Colors.amber[800]),
                ),
                const SizedBox(height: 16),
                Text(
                  'Loan Application Submitted — Under Review',
                  textAlign: TextAlign.center,
                  style: ShamiitPalette.serif(
                      fontSize: 27, color: ShamiitPalette.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your account remains pending Finance approval. Save your reference ID to track verification milestones and upload any requested documents.',
                  textAlign: TextAlign.center,
                  style: ShamiitPalette.sans(
                      fontSize: 13.5, color: ShamiitPalette.inkMuted),
                ),
                const SizedBox(height: 18),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F3FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Reference ID: $ref',
                          style: ShamiitPalette.sans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ShamiitPalette.violet,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: ref));
                          showMasterToast(context, 'Loan reference copied.');
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      const _PriceRow('Status', 'UNDER REVIEW (LOAN SUBMITTED)'),
                      _PriceRow('Registration Type',
                          '${a['registration_type'] ?? 'individual'}'.toUpperCase()),
                      _PriceRow('Selected Plan', '${a['plan_code'] ?? ''}'),
                      _PriceRow('Selected Territory',
                          '${a['zone_summary'] ?? 'Pan-Territory'}'),
                      _PriceRow('Submitted Date',
                          '${a['submitted_at'] ?? a['updated_at'] ?? ''}'),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    _primaryCtaButton(
                      label: 'Track Application Status →',
                      onPressed: () => context.go(
                          '/partner/application/track?ref=${Uri.encodeComponent(ref)}'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/partner-program'),
                      child: const Text('Back to Partner Program'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
