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
// Shared Reference-Exact Card, Typography, Field & CTA Primitives
// ---------------------------------------------------------------------------
const _kRefViolet = Color(0xFF7C3AED);
const _kRefVioletDeep = Color(0xFF5B21B6);
const _kRefBlue = Color(0xFF3B82F6);
const _kRefSectionBg = Color(0xFFF6F5FF);
const _kRefSectionBorder = Color(0xFFE3DEFA);
const _kRefFieldBg = Color(0xFFFAFAFF);
const _kRefFieldBorder = Color(0xFFDCD8F0);
const _kRefInk = Color(0xFF111827);
const _kRefMuted = Color(0xFF52586B);

Widget _responsiveRow(
  List<Widget> children, {
  double gap = 12,
  double breakpoint = 620,
}) {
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

Widget _whiteWizardCard({required Widget child, EdgeInsets? padding}) {
  return Material(
    color: Colors.white,
    elevation: 10,
    shadowColor: Colors.black.withValues(alpha: 0.25),
    borderRadius: BorderRadius.circular(20),
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(24, 22, 24, 22),
        child: child,
      ),
    ),
  );
}

Widget _stepHeaderRow({
  required int step,
  required String title,
  required String subtitle,
}) {
  return Wrap(
    spacing: 14,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [_kRefViolet, Color(0xFF6366F1)],
          ),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: _kRefViolet.withValues(alpha: 0.3),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Text(
          'Step $step of 4',
          style: ShamiitPalette.sans(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: ShamiitPalette.sans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: _kRefInk,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: ShamiitPalette.sans(fontSize: 12.2, color: _kRefMuted),
          ),
        ],
      ),
    ],
  );
}

Widget _lavenderSection({
  required IconData icon,
  required String title,
  String? subtitle,
  required Widget child,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _kRefSectionBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _kRefSectionBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: _kRefViolet),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: ShamiitPalette.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: _kRefVioletDeep,
                ),
              ),
            ),
          ],
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: ShamiitPalette.sans(fontSize: 12, color: _kRefMuted),
          ),
        ],
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

Widget _labeledField({
  required String label,
  bool requiredMark = true,
  required Widget field,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: RichText(
          text: TextSpan(
            style: ShamiitPalette.sans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _kRefInk,
            ),
            children: [
              TextSpan(text: label),
              if (requiredMark)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(color: Color(0xFFDC2626)),
                ),
            ],
          ),
        ),
      ),
      field,
    ],
  );
}

InputDecoration _refInputDeco(String hint, {IconData? prefixIcon, Widget? suffix}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
    prefixIcon: prefixIcon != null
        ? Icon(prefixIcon, size: 16, color: const Color(0xFF64748B))
        : null,
    prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    suffixIcon: suffix,
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: _kRefFieldBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: _kRefFieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: _kRefViolet, width: 1.5),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
  );
}

Widget _radioTileCard({
  required IconData icon,
  required String title,
  required String subtitle,
  required bool selected,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFF3EEFF) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? _kRefViolet : _kRefFieldBorder,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: selected ? Colors.white : _kRefFieldBg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              icon,
              size: 19,
              color: selected ? _kRefViolet : const Color(0xFF475569),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ShamiitPalette.sans(
                    fontSize: 13.2,
                    fontWeight: FontWeight.w800,
                    color: _kRefInk,
                  ),
                ),
                Text(
                  subtitle,
                  style: ShamiitPalette.sans(
                    fontSize: 11.2,
                    color: _kRefMuted,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? _kRefViolet : const Color(0xFF94A3B8),
                width: 1.7,
              ),
            ),
            child: selected
                ? Center(
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        color: _kRefViolet,
                        shape: BoxShape.circle,
                      ),
                    ),
                  )
                : null,
          ),
        ],
      ),
    ),
  );
}

Widget _refPrimaryCta({
  required String label,
  required VoidCallback? onPressed,
  bool loading = false,
  IconData? leadingIcon,
}) {
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [_kRefViolet, _kRefBlue]),
      borderRadius: BorderRadius.circular(10),
      boxShadow: [
        BoxShadow(
          color: _kRefViolet.withValues(alpha: 0.34),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: ElevatedButton(
      onPressed: loading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.transparent,
        shadowColor: Colors.transparent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: loading
          ? const SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: 15),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
    ),
  );
}

Widget _refOutlineButton({
  required String label,
  required VoidCallback? onPressed,
  IconData? icon,
}) {
  return OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: _kRefInk,
      backgroundColor: _kRefFieldBg,
      side: const BorderSide(color: _kRefFieldBorder),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: _kRefViolet),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

Widget _stepSummaryStrip(Map<String, dynamic> a) {
  final isBiz = '${a['registration_type'] ?? 'individual'}' == 'business';
  final earnDisplay = '${a['earning_type'] ?? ''}'.isNotEmpty
      ? '${a['earning_type']} (${'${a['annual_turnover_range'] ?? a['annual_income_range'] ?? ''}'.isNotEmpty ? (a['annual_turnover_range'] ?? a['annual_income_range']) : 'Configured'})'
      : (isBiz ? 'Company / Business Income' : 'Personal Income');
  final zoneDisplay = '${a['zone_summary'] ?? 'Pan-Territory'}';
  final planName = '${a['plan_code'] ?? 'Not Selected'}'
      .replaceAll('edushamiit_', '')
      .toUpperCase();

  Widget cell(IconData icon, String lbl, String val, {bool accent = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: _kRefViolet),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(lbl,
                  style: ShamiitPalette.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _kRefInk)),
              Text(
                val,
                style: ShamiitPalette.sans(
                  fontSize: 11.5,
                  fontWeight: accent ? FontWeight.w800 : FontWeight.w500,
                  color: accent ? _kRefViolet : _kRefMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: _kRefSectionBg,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _kRefSectionBorder),
    ),
    child: _responsiveRow([
      cell(
        Icons.person_outline_rounded,
        'Registration Type',
        isBiz ? 'Business (Company)' : 'Personal (Individual Partner)',
      ),
      cell(Icons.payments_outlined, 'Earning Type', earnDisplay),
      cell(Icons.gps_fixed_rounded, 'Selected Zone', zoneDisplay),
      cell(Icons.layers_outlined, 'Selected Plan', '$planName PLAN',
          accent: true),
    ], gap: 10),
  );
}

const _kIndiaStates = [
  'Andhra Pradesh',
  'Assam',
  'Bihar',
  'Chandigarh',
  'Chhattisgarh',
  'Delhi NCR',
  'Goa',
  'Gujarat',
  'Haryana',
  'Himachal Pradesh',
  'Jharkhand',
  'Karnataka',
  'Kerala',
  'Madhya Pradesh',
  'Maharashtra',
  'Odisha',
  'Punjab',
  'Rajasthan',
  'Tamil Nadu',
  'Telangana',
  'Uttar Pradesh',
  'Uttarakhand',
  'West Bengal',
];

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
  String? _gender;
  String? _selectedState;
  bool _saving = false;
  bool _uploadingDoc = false;
  bool _termsAccepted = false;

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
  final _fatherOrSpouse = TextEditingController();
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
  final _city = TextEditingController();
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
    final g = '${a['gender'] ?? ''}'.trim();
    _gender = g.isNotEmpty ? g : null;
    _fatherOrSpouse.text = '${a['father_or_spouse_name'] ?? ''}';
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
    final st = '${a['state'] ?? ''}'.trim();
    _selectedState = st.isNotEmpty ? st : null;
    _city.text = '${a['city'] ?? a['district'] ?? ''}';
    _pincode.text = '${a['pincode'] ?? ''}';
    _emailVerified = a['email_verified'] == true;
    _mobileVerified = a['phone_verified'] == true;
    _termsAccepted =
        a['terms_accepted'] == true && a['declarations_accepted'] == true;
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

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 28, now.month, now.day),
      firstDate: DateTime(1945),
      lastDate: DateTime(now.year - 18, now.month, now.day),
    );
    if (picked != null && mounted) {
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      _dob.text = '${picked.year}-$m-$d';
    }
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
      showMasterToast(
          context, '${channel == 'email' ? 'Email' : 'Mobile'} verified.');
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
      if (mounted) showMasterToast(context, '${f.name} attached safely.');
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingDoc = false);
    }
  }

  Future<void> _submit({required bool advance}) async {
    if (!_formKey.currentState!.validate()) return;
    if (!_termsAccepted) {
      showMasterToast(
        context,
        'Please accept the EduSHAMIIT ERP Partner Terms & Conditions and Privacy Policy.',
        isError: true,
      );
      return;
    }
    if (advance && (!_emailVerified || !_mobileVerified)) {
      showMasterToast(
        context,
        'Complete both Email OTP and Phone OTP verification before proceeding.',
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
        'gender': _gender ?? '',
        'father_or_spouse_name': _fatherOrSpouse.text.trim(),
        'legal_business_name': _bizName.text.trim(),
        'business_type': _bizType,
        'authorized_representative': _authRep.text.trim(),
        'business_registration_number': _bizReg.text.trim(),
        'gstin': _gstin.text.trim().toUpperCase(),
        'email': _email.text.trim(),
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'country': 'India',
        'state': _selectedState ?? '',
        'district': _city.text.trim(),
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        if (panClean.isNotEmpty) 'pan_number': panClean,
        if (_aadhaar.text.trim().isNotEmpty)
          'aadhaar_number': _aadhaar.text.trim(),
        'declarations_accepted': _termsAccepted,
        'terms_accepted': _termsAccepted,
      });
      if (!mounted) return;
      if (advance) {
        context.go('/partner/onboarding/financial-details');
      } else {
        showMasterToast(
          context,
          'Draft saved (${_sess.applicationCode ?? ''}). Resume anytime.',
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
      _fatherOrSpouse,
      _bizName,
      _authRep,
      _bizReg,
      _gstin,
      _email,
      _phone,
      _emailOtpCtrl,
      _mobileOtpCtrl,
      _address,
      _city,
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
    final stateOptions = {
      ..._kIndiaStates,
      if (_selectedState != null && _selectedState!.isNotEmpty) _selectedState!,
    }.toList();

    return PartnerOnboardingShell(
      currentStep: 1,
      onStartFresh: () async {
        await _sess.clearDraft();
        _hydrateFromSession();
      },
      child: _whiteWizardCard(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _stepHeaderRow(
                step: 1,
                title: 'Personal / Business Details',
                subtitle:
                    'Tell us about yourself or your business to get started as an EduSHAMIIT ERP partner.',
              ),
              const SizedBox(height: 16),

              // 2-Card Registration Type Switch matching screenshot
              _responsiveRow([
                _radioTileCard(
                  icon: Icons.person_outline_rounded,
                  title: 'Personal (Individual Partner)',
                  subtitle: 'Register as an individual / self-employed partner',
                  selected: _regType == 'individual',
                  onTap: () => setState(() => _regType = 'individual'),
                ),
                _radioTileCard(
                  icon: Icons.apartment_rounded,
                  title: 'Business (Company / Organization)',
                  subtitle: 'Register as a company, firm or organization',
                  selected: _regType == 'business',
                  onTap: () => setState(() => _regType = 'business'),
                ),
              ]),
              const SizedBox(height: 16),

              // Section 1: Personal / Business Information
              _lavenderSection(
                icon: _regType == 'individual'
                    ? Icons.person_outline_rounded
                    : Icons.business_outlined,
                title: _regType == 'individual'
                    ? 'Personal Information'
                    : 'Business & Representative Information',
                child: Column(
                  children: [
                    if (_regType == 'individual') ...[
                      _responsiveRow([
                        _labeledField(
                          label: 'Full Name',
                          field: TextFormField(
                            controller: _fullName,
                            decoration: _refInputDeco(
                              'Enter your full name',
                              prefixIcon: Icons.person_outline_rounded,
                            ),
                            validator: (v) =>
                                (v == null || v.trim().length < 2)
                                    ? 'Required'
                                    : null,
                          ),
                        ),
                        _labeledField(
                          label: 'Date of Birth',
                          field: TextFormField(
                            controller: _dob,
                            readOnly: true,
                            onTap: _pickDob,
                            decoration: _refInputDeco(
                              'Select date of birth',
                              prefixIcon: Icons.calendar_today_outlined,
                            ),
                          ),
                        ),
                        _labeledField(
                          label: 'Gender',
                          field: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _gender,
                            decoration: _refInputDeco(
                              'Select gender',
                              prefixIcon: Icons.wc_outlined,
                            ),
                            items: const ['Male', 'Female', 'Non-Binary', 'Prefer not to say']
                                .map((g) => DropdownMenuItem(
                                    value: g, child: Text(g)))
                                .toList(),
                            onChanged: (v) => setState(() => _gender = v),
                          ),
                        ),
                      ]),
                    ] else ...[
                      _responsiveRow([
                        _labeledField(
                          label: 'Legal Business Name',
                          field: TextFormField(
                            controller: _bizName,
                            decoration: _refInputDeco(
                              'Enter registered company name',
                              prefixIcon: Icons.apartment_rounded,
                            ),
                            validator: (v) =>
                                (v == null || v.trim().length < 2)
                                    ? 'Required'
                                    : null,
                          ),
                        ),
                        _labeledField(
                          label: 'Business Type',
                          field: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _bizType,
                            decoration: _refInputDeco(
                              'Select entity type',
                              prefixIcon: Icons.category_outlined,
                            ),
                            items: const [
                              'Private Limited',
                              'LLP',
                              'Partnership',
                              'Proprietorship',
                              'Trust / Society',
                            ]
                                .map((t) => DropdownMenuItem(
                                    value: t, child: Text(t)))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _bizType = v ?? _bizType),
                          ),
                        ),
                        _labeledField(
                          label: 'Authorized Representative',
                          field: TextFormField(
                            controller: _authRep,
                            decoration: _refInputDeco(
                              'Director / Signatory name',
                              prefixIcon: Icons.badge_outlined,
                            ),
                            validator: (v) =>
                                (v == null || v.trim().length < 2)
                                    ? 'Required'
                                    : null,
                          ),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 12),

                    // Row 2: Email + Verify OTP | Phone + Verify OTP
                    _responsiveRow([
                      _RefOtpInput(
                        label: 'Email Address',
                        hint: 'Enter your email address',
                        prefixIcon: Icons.mail_outline_rounded,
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
                      _RefOtpInput(
                        label: 'Phone Number',
                        hint: 'Enter 10-digit mobile number',
                        prefixIcon: Icons.call_outlined,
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
                    ]),
                    const SizedBox(height: 12),

                    // Row 3
                    _responsiveRow([
                      if (_regType == 'individual')
                        _labeledField(
                          label: "Father's / Spouse's Name",
                          field: TextFormField(
                            controller: _fatherOrSpouse,
                            decoration: _refInputDeco(
                              "Enter father's or spouse's name",
                              prefixIcon: Icons.person_outline_rounded,
                            ),
                          ),
                        )
                      else
                        _labeledField(
                          label: 'GSTIN / CIN Number',
                          requiredMark: false,
                          field: TextFormField(
                            controller: _gstin,
                            decoration: _refInputDeco(
                              '15-char GSTIN or CIN (where applicable)',
                              prefixIcon: Icons.receipt_long_outlined,
                            ),
                          ),
                        ),
                      _labeledField(
                        label: 'Address',
                        field: TextFormField(
                          controller: _address,
                          decoration: _refInputDeco(
                            'Enter your complete address',
                            prefixIcon: Icons.location_on_outlined,
                          ),
                          validator: (v) =>
                              (v == null || v.trim().length < 5)
                                  ? 'Required'
                                  : null,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),

                    // Row 4: State | City | Pincode
                    _responsiveRow([
                      _labeledField(
                        label: 'State',
                        field: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _selectedState,
                          decoration: _refInputDeco(
                            'Select state',
                            prefixIcon: Icons.location_on_outlined,
                          ),
                          items: stateOptions
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) => setState(() => _selectedState = v),
                          validator: (v) =>
                              (v == null || v.isEmpty) ? 'Required' : null,
                        ),
                      ),
                      _labeledField(
                        label: 'City',
                        field: TextFormField(
                          controller: _city,
                          decoration: _refInputDeco(
                            'Enter city',
                            prefixIcon: Icons.location_city_outlined,
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty)
                                  ? 'Required'
                                  : null,
                        ),
                      ),
                      _labeledField(
                        label: 'Pincode',
                        field: TextFormField(
                          controller: _pincode,
                          decoration: _refInputDeco(
                            'Enter pincode',
                            prefixIcon: Icons.markunread_mailbox_outlined,
                          ),
                          validator: (v) =>
                              (v == null || v.trim().length < 4)
                                  ? 'Required'
                                  : null,
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Section 2: Identity & Address Proof Details + Lock Note Box
              _lavenderSection(
                icon: Icons.badge_outlined,
                title: 'Identity & Address Proof Details',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _responsiveRow([
                      _labeledField(
                        label: _regType == 'individual'
                            ? 'Aadhaar Card Number'
                            : 'Authorized Rep Aadhaar (Optional)',
                        requiredMark: _regType == 'individual',
                        field: TextFormField(
                          controller: _aadhaar,
                          obscureText: true,
                          maxLength: 12,
                          decoration: _refInputDeco(
                            last4Aadhaar.isNotEmpty
                                ? 'Verified (XXXX-$last4Aadhaar)'
                                : 'Enter 12-digit Aadhaar number',
                            prefixIcon: Icons.fingerprint_rounded,
                          ).copyWith(counterText: ''),
                        ),
                      ),
                      _labeledField(
                        label: 'PAN Card Number',
                        field: TextFormField(
                          controller: _pan,
                          decoration: _refInputDeco(
                            maskedPan.isNotEmpty
                                ? 'Verified ($maskedPan)'
                                : 'Enter 10-character PAN (e.g. ABCDE1234F)',
                            prefixIcon: Icons.credit_card_outlined,
                          ),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE9FE),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _kRefViolet.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.lock_outline_rounded,
                                size: 17, color: _kRefViolet),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Your documents are safe with us. We use industry-standard security and encryption to protect your data.',
                                style: ShamiitPalette.sans(
                                  fontSize: 11,
                                  color: _kRefVioletDeep,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ], gap: 12, breakpoint: 720),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _refOutlineButton(
                          icon: Icons.upload_file_rounded,
                          label: _uploadingDoc
                              ? 'Uploading...'
                              : 'Attach Supporting KYC Doc (${_sess.documents.length})',
                          onPressed: _uploadingDoc
                              ? null
                              : () => _uploadKycDoc('pan_card'),
                        ),
                        if (_sess.documents.isNotEmpty)
                          Text(
                            _sess.documents
                                .map((d) => d['file_name'])
                                .join(', '),
                            style: ShamiitPalette.sans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF059669),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Checkbox Declaration Row
              InkWell(
                onTap: () => setState(() => _termsAccepted = !_termsAccepted),
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Checkbox(
                      value: _termsAccepted,
                      onChanged: (v) =>
                          setState(() => _termsAccepted = v == true),
                      activeColor: _kRefViolet,
                    ),
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'I have read and agree to the EduSHAMIIT ERP Partner ',
                            style: ShamiitPalette.sans(
                                fontSize: 12.2, color: _kRefInk),
                          ),
                          InkWell(
                            onTap: () => context.go('/terms-of-service'),
                            child: Text(
                              'Terms & Conditions',
                              style: ShamiitPalette.sans(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w700,
                                color: _kRefViolet,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          Text(
                            ' and ',
                            style: ShamiitPalette.sans(
                                fontSize: 12.2, color: _kRefInk),
                          ),
                          InkWell(
                            onTap: () => context.go('/privacy-policy'),
                            child: Text(
                              'Privacy Policy.',
                              style: ShamiitPalette.sans(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w700,
                                color: _kRefViolet,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          const Text(' *',
                              style: TextStyle(color: Color(0xFFDC2626))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Bottom CTA Row
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  _refOutlineButton(
                    icon: Icons.save_outlined,
                    label: 'Save & Continue Later',
                    onPressed:
                        _saving ? null : () => _submit(advance: false),
                  ),
                  _refPrimaryCta(
                    label: 'Next: Financial Details →',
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

class _RefOtpInput extends StatelessWidget {
  final String label;
  final String hint;
  final IconData prefixIcon;
  final TextEditingController controller;
  final TextEditingController otpController;
  final bool verified;
  final bool otpSent;
  final bool sending;
  final bool verifying;
  final int cooldown;
  final VoidCallback onSendOtp;
  final VoidCallback onVerifyOtp;

  const _RefOtpInput({
    required this.label,
    required this.hint,
    required this.prefixIcon,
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
    return _labeledField(
      label: label,
      field: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: controller,
                  enabled: !verified,
                  decoration: _refInputDeco(hint, prefixIcon: prefixIcon)
                      .copyWith(
                    suffixIcon: verified
                        ? const Icon(Icons.verified_rounded,
                            size: 18, color: Color(0xFF10B981))
                        : null,
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: (verified || sending || cooldown > 0)
                    ? null
                    : onSendOtp,
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      verified ? const Color(0xFF10B981) : _kRefViolet,
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: verified
                        ? const Color(0xFF10B981)
                        : _kRefViolet.withValues(alpha: 0.45),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
                child: Text(
                  verified
                      ? 'Verified ✓'
                      : (sending
                          ? 'Sending...'
                          : (cooldown > 0
                              ? '${cooldown}s'
                              : (otpSent ? 'Resend OTP' : 'Verify OTP'))),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (!verified && otpSent) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: otpController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: _refInputDeco('Enter 6-digit OTP',
                            prefixIcon: Icons.pin_outlined)
                        .copyWith(counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: verifying ? null : onVerifyOtp,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                  ),
                  child: Text(verifying ? '...' : 'Confirm'),
                ),
              ],
            ),
          ],
        ],
      ),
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
  String _earningType = 'Personal Income';
  String _incomeRange = '';
  String _turnoverRange = '';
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
      if ('${a['registration_type']}' == 'business' ||
          '${a['earning_type']}'.toLowerCase().contains('business') ||
          '${a['earning_type']}'.toLowerCase().contains('company')) {
        _earningType = 'Company / Business Income';
      }
      _incomeRange = '${a['annual_income_range'] ?? ''}';
      _turnoverRange = '${a['annual_turnover_range'] ?? ''}';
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

  Future<void> _save({required bool advance}) async {
    setState(() => _saving = true);
    try {
      await _sess.saveFinancialDetails({
        'earning_type': _earningType,
        'annual_income_range': _incomeRange,
        'annual_turnover_range': _turnoverRange,
        'business_category': 'EdTech / IT Services',
        'business_experience': '3-5 years',
        'investment_budget': _budget,
        'funding_type': _funding,
      });
      if (!mounted) return;
      if (advance) {
        context.go('/partner/onboarding/zone-selection');
      } else {
        showMasterToast(context, 'Financial details saved.');
      }
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final incomes = _cfgList(
        'individual_income', ['< ₹5L', '₹5L - ₹10L', '₹10L - ₹25L', '₹25L+']);
    final turnovers = _cfgList(
        'business_turnover', ['< ₹25L', '₹25L - ₹1Cr', '₹1Cr - ₹5Cr', '₹5Cr+']);

    return PartnerOnboardingShell(
      currentStep: 2,
      completedSteps: 1,
      child: _whiteWizardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeaderRow(
              step: 2,
              title: 'Financial Details',
              subtitle:
                  'Help us understand your financial profile and investment preference for the partner program.',
            ),
            const SizedBox(height: 16),

            // Section 1: Earning Profile
            _lavenderSection(
              icon: Icons.storage_rounded,
              title: 'Earning Profile',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: TextSpan(
                      style: ShamiitPalette.sans(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: _kRefInk),
                      children: const [
                        TextSpan(text: 'Earning Type '),
                        TextSpan(
                            text: '*',
                            style: TextStyle(color: Color(0xFFDC2626))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _responsiveRow([
                    _radioTileCard(
                      icon: Icons.person_outline_rounded,
                      title: 'Personal Income',
                      subtitle: 'You are joining as an individual',
                      selected: _earningType == 'Personal Income',
                      onTap: () =>
                          setState(() => _earningType = 'Personal Income'),
                    ),
                    _radioTileCard(
                      icon: Icons.apartment_rounded,
                      title: 'Company / Business Income',
                      subtitle: 'You are joining on behalf of a company',
                      selected: _earningType == 'Company / Business Income',
                      onTap: () => setState(
                          () => _earningType = 'Company / Business Income'),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (_, cons) {
                      final sal = _labeledField(
                        label: 'Annual Salary (Approx.)',
                        field: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: incomes.contains(_incomeRange)
                              ? _incomeRange
                              : null,
                          decoration: _refInputDeco(
                            'Select salary range',
                            prefixIcon: Icons.currency_rupee_rounded,
                          ),
                          items: incomes
                              .map((e) =>
                                  DropdownMenuItem(value: e, child: Text(e)))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _incomeRange = v ?? ''),
                        ),
                      );
                      final turn = _labeledField(
                        label: 'Annual Turnover (Last Financial Year)',
                        field: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: turnovers.contains(_turnoverRange)
                              ? _turnoverRange
                              : null,
                          decoration: _refInputDeco(
                            'Select turnover range',
                            prefixIcon: Icons.bar_chart_rounded,
                          ),
                          items: turnovers
                              .map((e) =>
                                  DropdownMenuItem(value: e, child: Text(e)))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _turnoverRange = v ?? ''),
                        ),
                      );
                      final orBadge = Container(
                        width: 28,
                        height: 28,
                        margin: const EdgeInsets.only(top: 22),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: _kRefSectionBorder),
                        ),
                        child: Center(
                          child: Text(
                            'Or',
                            style: ShamiitPalette.sans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: _kRefMuted,
                            ),
                          ),
                        ),
                      );
                      if (cons.maxWidth < 600) {
                        return Column(
                          children: [
                            sal,
                            const SizedBox(height: 10),
                            turn,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: sal),
                          const SizedBox(width: 10),
                          orBadge,
                          const SizedBox(width: 10),
                          Expanded(child: turn),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 2: Investment & Funding
            _lavenderSection(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Investment & Funding',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: TextSpan(
                      style: ShamiitPalette.sans(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: _kRefInk),
                      children: const [
                        TextSpan(
                            text: 'How do you plan to fund your investment? '),
                        TextSpan(
                            text: '*',
                            style: TextStyle(color: Color(0xFFDC2626))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _responsiveRow([
                    _radioTileCard(
                      icon: Icons.toll_rounded,
                      title: 'Self Funded',
                      subtitle: 'I will invest using my own funds',
                      selected: _funding == 'self_funded',
                      onTap: () => setState(() => _funding = 'self_funded'),
                    ),
                    _radioTileCard(
                      icon: Icons.account_balance_rounded,
                      title: 'Loan',
                      subtitle: 'I want to apply for a loan to invest',
                      selected: _funding == 'loan',
                      onTap: () => setState(() => _funding = 'loan'),
                    ),
                  ]),
                  const SizedBox(height: 12),

                  // What happens next? comparison card matching screenshot
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECE9FE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: _kRefViolet.withValues(alpha: 0.2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                size: 16, color: _kRefViolet),
                            const SizedBox(width: 7),
                            Text(
                              'What happens next?',
                              style: ShamiitPalette.sans(
                                fontSize: 12.8,
                                fontWeight: FontWeight.w800,
                                color: _kRefViolet,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _responsiveRow([
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.toll_rounded,
                                  size: 20, color: _kRefViolet),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Self Funded',
                                      style: ShamiitPalette.sans(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: _kRefInk),
                                    ),
                                    Text(
                                      'You can select your zone and choose a payment plan in the next steps.',
                                      style: ShamiitPalette.sans(
                                          fontSize: 11.2, color: _kRefMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.account_balance_rounded,
                                  size: 20, color: _kRefViolet),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Loan',
                                      style: ShamiitPalette.sans(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: _kRefInk),
                                    ),
                                    Text(
                                      'Your details will be reviewed and your loan application will be processed after zone and plan selection.',
                                      style: ShamiitPalette.sans(
                                          fontSize: 11.2, color: _kRefMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                _refOutlineButton(
                  label: '← Back: Personal / Business Details',
                  onPressed: () =>
                      context.go('/partner/onboarding/personal-details'),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _refOutlineButton(
                      icon: Icons.save_outlined,
                      label: 'Save & Continue Later',
                      onPressed:
                          _saving ? null : () => _save(advance: false),
                    ),
                    _refPrimaryCta(
                      label: 'Next: Zone Selection →',
                      loading: _saving,
                      onPressed: () => _save(advance: true),
                    ),
                  ],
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
  String _selectedState = 'Uttar Pradesh';
  int _radiusKm = 50;
  bool _checking = false;
  bool _saving = false;
  Map<String, dynamic>? _availability;

  final _country = TextEditingController(text: 'India');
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
      final st = '${a['zone_state'] ?? a['state'] ?? ''}'.trim();
      if (st.isNotEmpty) _selectedState = st;
      if ('${a['zone_country'] ?? ''}'.isNotEmpty) {
        _country.text = '${a['zone_country']}';
      }
      _city.text = '${a['zone_city'] ?? ''}';
      _pincode.text = '${a['zone_pincode'] ?? a['pincode'] ?? ''}';
      final r = (a['coverage_radius_km'] as num?)?.toInt();
      if (r != null && const [10, 25, 50, 100, 150].contains(r)) {
        _radiusKm = r;
      }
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
        'state': _selectedState,
        'district': '',
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'coverage_radius_km': _radiusKm,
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
        'state': _selectedState,
        'district': '',
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'coverage_radius_km': _radiusKm,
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
    _city.dispose();
    _pincode.dispose();
    super.dispose();
  }

  IconData _planIcon(int idx, String code) {
    if (code.contains('premium') || idx == 1) {
      return Icons.workspace_premium_rounded;
    }
    if (code.contains('advance') || idx == 2) return Icons.bolt_rounded;
    return Icons.spa_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final plans = _sess.plans;
    final stateOpts = {..._kIndiaStates, _selectedState}.toList();
    final zonePreview = _wantsDedicated
        ? (_zoneType == 'domestic'
            ? '$_selectedState (${_pincode.text.isEmpty ? '226010' : _pincode.text}) – $_radiusKm km Radius'
            : '${_city.text.isEmpty ? 'Global' : _city.text}, ${_country.text} – $_radiusKm km Radius')
        : 'Pan-Territory (All Plans)';

    return PartnerOnboardingShell(
      currentStep: 3,
      completedSteps: 2,
      child: _whiteWizardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeaderRow(
              step: 3,
              title: 'Zone Selection',
              subtitle:
                  'Choose your sales region and preferred zone to get the right partnership plan.',
            ),
            const SizedBox(height: 14),

            // Top Question Bar: Do you want a Dedicated Zone?
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _kRefSectionBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _kRefSectionBorder),
              ),
              child: LayoutBuilder(
                builder: (_, cons) {
                  final qTitle = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_searching_rounded,
                          size: 20, color: _kRefViolet),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Do you want a Dedicated Zone?',
                              style: ShamiitPalette.sans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefInk),
                            ),
                            Text(
                              'Get an exclusive territory to sell and onboard institutions.',
                              style: ShamiitPalette.sans(
                                  fontSize: 11.2, color: _kRefMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  final qButtons = Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _InlineRadioPill(
                        label: 'Yes, I want a dedicated zone',
                        selected: _wantsDedicated,
                        onTap: () => setState(() {
                          _wantsDedicated = true;
                          _availability = null;
                        }),
                      ),
                      _InlineRadioPill(
                        label: 'No, show all plans',
                        selected: !_wantsDedicated,
                        onTap: () => setState(() {
                          _wantsDedicated = false;
                          _availability = null;
                        }),
                      ),
                    ],
                  );
                  if (cons.maxWidth < 740) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        qTitle,
                        const SizedBox(height: 10),
                        qButtons,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: qTitle),
                      const SizedBox(width: 12),
                      qButtons,
                    ],
                  );
                },
              ),
            ),

            if (_wantsDedicated) ...[
              const SizedBox(height: 14),
              _lavenderSection(
                icon: Icons.pin_drop_outlined,
                title: 'Zone Details',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _kRefInk),
                        children: const [
                          TextSpan(text: 'Zone Type '),
                          TextSpan(
                              text: '*',
                              style: TextStyle(color: Color(0xFFDC2626))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _InlineRadioPill(
                          label: '🇮🇳  India (Domestic)',
                          selected: _zoneType == 'domestic',
                          onTap: () => setState(() {
                            _zoneType = 'domestic';
                            _availability = null;
                          }),
                        ),
                        _InlineRadioPill(
                          label: '🌐  International',
                          selected: _zoneType == 'international',
                          onTap: () => setState(() {
                            _zoneType = 'international';
                            _availability = null;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _responsiveRow([
                      if (_zoneType == 'domestic')
                        _labeledField(
                          label: 'State',
                          field: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _selectedState,
                            decoration: _refInputDeco('Select state',
                                prefixIcon: Icons.apartment_rounded),
                            items: stateOpts
                                .map((s) =>
                                    DropdownMenuItem(value: s, child: Text(s)))
                                .toList(),
                            onChanged: (v) {
                              setState(() {
                                _selectedState = v ?? _selectedState;
                                _availability = null;
                              });
                            },
                          ),
                        )
                      else
                        _labeledField(
                          label: 'Country',
                          field: TextField(
                            controller: _country,
                            decoration: _refInputDeco('Country',
                                prefixIcon: Icons.public_rounded),
                          ),
                        ),
                      _labeledField(
                        label: _zoneType == 'domestic'
                            ? 'Pincode'
                            : 'City / Territory',
                        field: _zoneType == 'domestic'
                            ? TextField(
                                controller: _pincode,
                                onChanged: (_) =>
                                    setState(() => _availability = null),
                                decoration: _refInputDeco('e.g. 226010',
                                    prefixIcon:
                                        Icons.markunread_mailbox_outlined),
                              )
                            : TextField(
                                controller: _city,
                                decoration: _refInputDeco('City / Territory',
                                    prefixIcon: Icons.location_city_outlined),
                              ),
                      ),
                      _labeledField(
                        label: 'Coverage Radius',
                        field: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _radiusKm,
                          decoration: _refInputDeco('Radius',
                              prefixIcon: Icons.gps_fixed_rounded),
                          items: const [10, 25, 50, 100, 150]
                              .map((r) => DropdownMenuItem(
                                  value: r, child: Text('$r km')))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _radiusKm = v ?? 50),
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 18),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.info_outline_rounded,
                                  size: 16, color: _kRefViolet),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'You will get a dedicated zone within a $_radiusKm km radius from the selected pincode.',
                                  style: ShamiitPalette.sans(
                                      fontSize: 11, color: _kRefMuted),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: _checking ? null : _checkAvailability,
                            child: Text(
                              _checking
                                  ? 'Checking availability...'
                                  : (_availability == null
                                      ? 'Check zone availability →'
                                      : (_availability!['available'] == true
                                          ? '✓ Zone Available'
                                          : '✗ ${_availability!['conflict_reason'] ?? 'Unavailable'}')),
                              style: ShamiitPalette.sans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: _availability == null
                                    ? _kRefViolet
                                    : (_availability!['available'] == true
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFDC2626)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ], gap: 10, breakpoint: 760),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Section 2: Available Plans for Your Selected Zone (3-Column Grid)
            _lavenderSection(
              icon: Icons.layers_outlined,
              title: 'Available Plans for Your Selected Zone',
              subtitle:
                  'Recommended partnership plans based on your zone: $zonePreview.',
              child: plans.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _responsiveRow(
                      [
                        for (var i = 0; i < plans.length && i < 3; i++)
                          _PlanTierCard(
                            plan: plans[i],
                            icon: _planIcon(i, '${plans[i]['code']}'),
                            selected:
                                _selectedPlanCode == '${plans[i]['code']}',
                            onSelect: () => setState(() =>
                                _selectedPlanCode = '${plans[i]['code']}'),
                          ),
                      ],
                      gap: 14,
                      breakpoint: 760,
                    ),
            ),
            const SizedBox(height: 16),

            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                _refOutlineButton(
                  label: '← Previous: Financial Details',
                  onPressed: () =>
                      context.go('/partner/onboarding/financial-details'),
                ),
                _refPrimaryCta(
                  label: 'Next: Payment & Activation →',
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

class _InlineRadioPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _InlineRadioPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFECE6FF) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _kRefViolet : _kRefFieldBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? _kRefViolet : const Color(0xFF94A3B8),
                  width: 1.6,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 7.5,
                        height: 7.5,
                        decoration: const BoxDecoration(
                          color: _kRefViolet,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: ShamiitPalette.sans(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? _kRefInk : _kRefMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanTierCard extends StatelessWidget {
  final Map<String, dynamic> plan;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelect;

  const _PlanTierCard({
    required this.plan,
    required this.icon,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final rec = plan['is_recommended'] == true;
    final fee = (plan['one_time_fee'] as num?) ?? 0;
    final benefits =
        ((plan['benefits'] as List?) ?? []).map((e) => e.toString()).toList();
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFF3EEFF) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? _kRefViolet : _kRefFieldBorder,
                width: selected ? 1.8 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: _kRefViolet.withValues(alpha: 0.18),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 22, color: _kRefViolet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${plan['name'] ?? plan['code']}',
                            style: ShamiitPalette.sans(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: selected ? _kRefVioletDeep : _kRefInk,
                            ),
                          ),
                          Text(
                            '${plan['description'] ?? ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ShamiitPalette.sans(
                                fontSize: 10.8, color: _kRefMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final b in benefits.take(4))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.check_rounded,
                            size: 14, color: _kRefViolet),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            b,
                            style: ShamiitPalette.sans(
                                fontSize: 11.4, color: _kRefInk),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PartnerOnboardingSession.formatInr(fee),
                          style: ShamiitPalette.sans(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: _kRefInk,
                          ),
                        ),
                        Text(
                          'one-time',
                          style: ShamiitPalette.sans(
                              fontSize: 10.5, color: _kRefMuted),
                        ),
                      ],
                    ),
                    selected
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                  colors: [_kRefViolet, _kRefBlue]),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '✓ Selected',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )
                        : Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _kRefViolet.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              'Select Plan',
                              style: ShamiitPalette.sans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _kRefVioletDeep,
                              ),
                            ),
                          ),
                  ],
                ),
              ],
            ),
          ),
          if (rec)
            Positioned(
              top: -10,
              right: 14,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [_kRefViolet, _kRefBlue]),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Recommended',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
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
    _initPaymentOrder();
  }

  Future<void> _initPaymentOrder() async {
    await _sess.ensureLoaded(refreshApp: true);
    if (!mounted) return;
    setState(() {});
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
        _virtualAccount =
            (res['virtual_account'] as Map?)?.cast<String, dynamic>();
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
          _method != 'smart_collect' &&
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
          showMasterToast(context, err, isError: result['status'] == 'failed');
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
      showMasterToast(
          context, 'Enter valid UPI / Bank UTR reference (min 6 chars).',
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
      context.go(
          '/partner/onboarding/loan-submitted?ref=${Uri.encodeComponent(lref)}');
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
    final planCode = '${a['plan_code'] ?? ''}';
    final selectedPlan = _sess.plans.firstWhere(
      (p) => '${p['code']}' == planCode,
      orElse: () => {},
    );
    final planBenefits = ((selectedPlan['benefits'] as List?) ?? [])
        .map((e) => e.toString())
        .toList();
    final vpaDisplay = _upiVpa ??
        (_sess.programData['support'] as Map?)?['upi_vpa']?.toString() ??
        'edushamiit.partner@upi';

    return PartnerOnboardingShell(
      currentStep: 4,
      completedSteps: 3,
      child: _whiteWizardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeaderRow(
              step: 4,
              title: 'Payment & Activation',
              subtitle:
                  'Complete your partner onboarding by choosing the next step based on your funding option.',
            ),
            const SizedBox(height: 14),
            _stepSummaryStrip(a),
            const SizedBox(height: 12),

            // 2-Column Funding Switch Strip matching screenshot
            _responsiveRow([
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  gradient: !isLoan
                      ? const LinearGradient(colors: [_kRefViolet, _kRefBlue])
                      : null,
                  color: !isLoan ? null : _kRefSectionBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                      color: !isLoan ? _kRefViolet : _kRefSectionBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        size: 20, color: !isLoan ? Colors.white : _kRefViolet),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Self Funded',
                            style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: !isLoan ? Colors.white : _kRefInk,
                            ),
                          ),
                          Text(
                            'Proceed with plan purchase and activate your partnership.',
                            style: ShamiitPalette.sans(
                              fontSize: 11,
                              color: !isLoan ? Colors.white70 : _kRefMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  gradient: isLoan
                      ? const LinearGradient(colors: [_kRefViolet, _kRefBlue])
                      : null,
                  color: isLoan ? null : _kRefSectionBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                      color: isLoan ? _kRefViolet : _kRefSectionBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_rounded,
                        size: 20, color: isLoan ? Colors.white : _kRefViolet),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Loan',
                            style: ShamiitPalette.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: isLoan ? Colors.white : _kRefInk,
                            ),
                          ),
                          Text(
                            'Your application will be reviewed for loan approval.',
                            style: ShamiitPalette.sans(
                              fontSize: 11,
                              color: isLoan ? Colors.white70 : _kRefMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 14),

            // Lower 2-Column Body: Left Checkout/Loan | Right Plan Summary
            LayoutBuilder(
              builder: (_, cons) {
                final leftPanel = isLoan
                    ? _lavenderSection(
                        icon: Icons.account_balance_rounded,
                        title: 'Submit Loan Application',
                        subtitle:
                            'No immediate payment is required. Submit your financing request to our Credit Desk.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _loanNotesCtrl,
                              maxLines: 3,
                              decoration: _refInputDeco(
                                'Additional notes, preferred tenure or GST requirements (optional)',
                                prefixIcon: Icons.note_alt_outlined,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _lavenderSection(
                        icon: Icons.credit_card_rounded,
                        title: 'Complete Payment',
                        subtitle:
                            'You have selected the ${selectedPlan['name'] ?? 'Partner Plan'}. Make the payment to activate your partner account.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Select Payment Method',
                              style: ShamiitPalette.sans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefInk),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _PayMethodTile(
                                  label: 'UPI',
                                  sub: 'GPay, PhonePe, etc.',
                                  icon: Icons.qr_code_2_rounded,
                                  selected: _method == 'upi',
                                  onTap: () => setState(() {
                                    _method = 'upi';
                                    _paymentOrder = null;
                                  }),
                                ),
                                _PayMethodTile(
                                  label: 'Credit / Debit Card',
                                  sub: 'Visa, Mastercard, RuPay',
                                  icon: Icons.credit_card_rounded,
                                  selected: _method == 'card',
                                  onTap: () => setState(() {
                                    _method = 'card';
                                    _paymentOrder = null;
                                  }),
                                ),
                                _PayMethodTile(
                                  label: 'Net Banking',
                                  sub: 'All major banks',
                                  icon: Icons.account_balance_rounded,
                                  selected: _method == 'netbanking',
                                  onTap: () => setState(() {
                                    _method = 'netbanking';
                                    _paymentOrder = null;
                                  }),
                                ),
                                _PayMethodTile(
                                  label: 'RTGS / NEFT / IMPS',
                                  sub: 'Smart Collect (Min Fee)',
                                  icon: Icons.savings_outlined,
                                  selected: _method == 'smart_collect',
                                  onTap: () => setState(() {
                                    _method = 'smart_collect';
                                    _paymentOrder = null;
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            if (_method == 'upi') ...[
                              LayoutBuilder(
                                builder: (_, c2) {
                                  final qrBox = Container(
                                    width: 126,
                                    height: 126,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: _kRefSectionBorder),
                                    ),
                                    child: QrImageView(
                                      data:
                                          '${_paymentOrder?['upi_qr_data'] ?? 'upi://pay?pa=$vpaDisplay&pn=EduSHAMIIT&am=${total.toStringAsFixed(2)}&cu=INR'}',
                                      size: 110,
                                    ),
                                  );
                                  final upiInfo = Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Scan & Pay with UPI',
                                        style: ShamiitPalette.sans(
                                            fontSize: 12.8,
                                            fontWeight: FontWeight.w800,
                                            color: _kRefInk),
                                      ),
                                      Text(
                                        'Scan the QR code using any UPI app to make the payment.',
                                        style: ShamiitPalette.sans(
                                            fontSize: 11, color: _kRefMuted),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Pay via UPI ID',
                                        style: ShamiitPalette.sans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: _kRefInk),
                                      ),
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 7),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                              color: _kRefFieldBorder),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: SelectableText(
                                                vpaDisplay,
                                                style: ShamiitPalette.sans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: _kRefInk,
                                                ),
                                              ),
                                            ),
                                            InkWell(
                                              onTap: () {
                                                Clipboard.setData(ClipboardData(
                                                    text: vpaDisplay));
                                                showMasterToast(context,
                                                    'UPI ID copied cleanly.');
                                              },
                                              child: const Icon(
                                                  Icons.copy_rounded,
                                                  size: 15,
                                                  color: _kRefViolet),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                  if (c2.maxWidth < 460) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        qrBox,
                                        const SizedBox(height: 10),
                                        upiInfo,
                                      ],
                                    );
                                  }
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      qrBox,
                                      const SizedBox(width: 14),
                                      Expanded(child: upiInfo),
                                    ],
                                  );
                                },
                              ),
                            ],

                            if (_virtualAccount != null &&
                                '${_virtualAccount?['account_number'] ?? ''}'
                                    .isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFF10B981)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Smart Collect Virtual Account (RTGS / NEFT / IMPS)',
                                      style: ShamiitPalette.sans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF065F46)),
                                    ),
                                    const SizedBox(height: 6),
                                    _PriceRow('Account No.',
                                        '${_virtualAccount?['account_number']}'),
                                    _PriceRow('IFSC Code',
                                        '${_virtualAccount?['ifsc']}'),
                                    _PriceRow('Bank Name',
                                        '${_virtualAccount?['bank_name']}'),
                                  ],
                                ),
                              ),
                            ],

                            if (_paymentOrder != null) ...[
                              const SizedBox(height: 10),
                              if ('${_paymentOrder?['gateway_name'] ?? ''}' ==
                                      'razorpay' &&
                                  (_razorpayKeyId ?? '').isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _refPrimaryCta(
                                    label: 'Open Razorpay Checkout Modal →',
                                    loading: _verifying,
                                    onPressed: () => _openRazorpayModal(
                                      paymentId:
                                          '${_paymentOrder?['id'] ?? ''}',
                                      keyId: _razorpayKeyId!,
                                      orderId:
                                          '${_paymentOrder?['gateway_order_id'] ?? ''}',
                                      amountPaise: _amountPaise > 0
                                          ? _amountPaise
                                          : (total * 100).round(),
                                      prefill: _prefill,
                                    ),
                                  ),
                                ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _utrCtrl,
                                      decoration: _refInputDeco(
                                        'Already transferred? Enter 12-digit UTR / Ref #',
                                        prefixIcon: Icons.receipt_outlined,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _refOutlineButton(
                                    label: 'Submit UTR',
                                    onPressed:
                                        _verifying ? null : _verifyUpiReference,
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );

                final rightPanel = _lavenderSection(
                  icon: Icons.layers_outlined,
                  title: 'Plan Summary',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                                colors: [_kRefViolet, _kRefBlue]),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${selectedPlan['name'] ?? planCode}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final b in planBenefits.take(4))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            children: [
                              const Icon(Icons.check_rounded,
                                  size: 14, color: _kRefViolet),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(b,
                                    style: ShamiitPalette.sans(
                                        fontSize: 11.5, color: _kRefInk)),
                              ),
                            ],
                          ),
                        ),
                      const Divider(height: 20),
                      _PriceRow('Plan Amount',
                          PartnerOnboardingSession.formatInr(base)),
                      if (surcharge > 0)
                        _PriceRow('Zone Surcharge',
                            PartnerOnboardingSession.formatInr(surcharge)),
                      _PriceRow(
                          'GST (18%)', PartnerOnboardingSession.formatInr(tax)),
                      const Divider(height: 18),
                      _PriceRow(
                        isLoan ? 'Estimated Financing' : 'Total Payable',
                        PartnerOnboardingSession.formatInr(total),
                        bold: true,
                      ),
                    ],
                  ),
                );

                if (cons.maxWidth < 740) {
                  return Column(
                    children: [
                      leftPanel,
                      const SizedBox(height: 14),
                      rightPanel,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: leftPanel),
                    const SizedBox(width: 14),
                    Expanded(flex: 4, child: rightPanel),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),

            // Secure Payment Shield Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: _kRefSectionBg,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _kRefSectionBorder),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined,
                      size: 18, color: _kRefViolet),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Secure Payment',
                            style: ShamiitPalette.sans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _kRefViolet)),
                        Text(
                          'Your payment is protected with industry-standard encryption and a secure payment gateway.',
                          style: ShamiitPalette.sans(
                              fontSize: 11, color: _kRefMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                _refOutlineButton(
                  label: '← Previous: Zone Selection',
                  onPressed: () =>
                      context.go('/partner/onboarding/zone-selection'),
                ),
                if (isLoan)
                  _refPrimaryCta(
                    label: 'Submit Loan Application →',
                    loading: _submittingLoan,
                    onPressed: _submitLoan,
                  )
                else
                  _refPrimaryCta(
                    leadingIcon: Icons.lock_outline_rounded,
                    label:
                        'Pay ${PartnerOnboardingSession.formatInr(total)} & Activate Partnership →',
                    loading: _initiating || _verifying,
                    onPressed: _initiatePayment,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PayMethodTile extends StatelessWidget {
  final String label;
  final String sub;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PayMethodTile({
    required this.label,
    required this.sub,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : _kRefFieldBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _kRefViolet : _kRefFieldBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? _kRefViolet : const Color(0xFF94A3B8),
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: _kRefViolet,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
            Icon(icon, size: 17, color: _kRefViolet),
            const SizedBox(width: 7),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: ShamiitPalette.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: _kRefInk)),
                  Text(sub,
                      style: ShamiitPalette.sans(
                          fontSize: 9.8, color: _kRefMuted)),
                ],
              ),
            ),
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
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: ShamiitPalette.sans(
                fontSize: bold ? 13.5 : 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                color: bold ? _kRefInk : _kRefMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: ShamiitPalette.sans(
                fontSize: bold ? 17 : 12.2,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
                color: bold ? _kRefViolet : _kRefInk,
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
    final partnerCode =
        '${a['partner_code'] ?? _sess.applicationCode ?? 'ESH-PART-2026'}';
    final planName = '${a['plan_code'] ?? 'Premium Plan'}'
        .replaceAll('edushamiit_', '')
        .toUpperCase();

    return PartnerOnboardingShell(
      currentStep: 5,
      completedSteps: 4,
      child: _whiteWizardCard(
        child: Column(
          children: [
            // Glowing emerald badge pedestal + confetti feel matching reference
            SizedBox(
              height: 92,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    bottom: 6,
                    child: Container(
                      width: 88,
                      height: 16,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF7C3AED).withValues(alpha: 0.28),
                            const Color(0xFF22D3EE).withValues(alpha: 0.35),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: active
                            ? const [Color(0xFF10B981), Color(0xFF059669)]
                            : const [Color(0xFFF59E0B), Color(0xFFD97706)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (active
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B))
                              .withValues(alpha: 0.45),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                    child: Icon(
                      active
                          ? Icons.check_rounded
                          : Icons.hourglass_top_rounded,
                      size: 38,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                style: ShamiitPalette.sans(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: _kRefInk,
                ),
                children: [
                  TextSpan(text: active ? 'Payment ' : 'Verification '),
                  TextSpan(
                    text: active ? 'Successful!' : 'Pending',
                    style: const TextStyle(color: _kRefViolet),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              active
                  ? 'Your EduSHAMIIT ERP partner registration is complete and your partnership has been activated.'
                  : 'Only server-verified settlement activates partner access. Track confirmation live below.',
              textAlign: TextAlign.center,
              style: ShamiitPalette.sans(fontSize: 13, color: _kRefMuted),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(
                color: active
                    ? const Color(0xFFD1FAE5)
                    : const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.rocket_launch_outlined,
                      size: 16,
                      color: active
                          ? const Color(0xFF047857)
                          : const Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      active
                          ? 'Your Partner Account is Now Active'
                          : 'Awaiting Gateway Verification',
                      style: ShamiitPalette.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: active
                            ? const Color(0xFF047857)
                            : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 4-Column Summary Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _kRefSectionBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kRefSectionBorder),
              ),
              child: _responsiveRow([
                Row(
                  children: [
                    const Icon(Icons.person_outline_rounded,
                        size: 17, color: _kRefViolet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Partner ID',
                              style: ShamiitPalette.sans(
                                  fontSize: 11, color: _kRefMuted)),
                          Text(partnerCode,
                              style: ShamiitPalette.sans(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefViolet)),
                        ],
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Plan',
                        style: ShamiitPalette.sans(
                            fontSize: 11, color: _kRefMuted)),
                    Text('$planName PLAN',
                        style: ShamiitPalette.sans(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: _kRefInk)),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Territory',
                        style: ShamiitPalette.sans(
                            fontSize: 11, color: _kRefMuted)),
                    Text('${a['zone_summary'] ?? 'Pan-Territory'}',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _kRefInk)),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Activation Date',
                        style: ShamiitPalette.sans(
                            fontSize: 11, color: _kRefMuted)),
                    Text(
                        '${a['activated_at'] ?? DateTime.now().toIso8601String().split('T').first}',
                        style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _kRefInk)),
                  ],
                ),
              ], gap: 10),
            ),
            const SizedBox(height: 18),

            Align(
              alignment: Alignment.centerLeft,
              child: Text("What's Next?",
                  style: ShamiitPalette.sans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _kRefInk)),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "You're all set! Here are the next steps to start your journey with EduSHAMIIT ERP.",
                style: ShamiitPalette.sans(fontSize: 12, color: _kRefMuted),
              ),
            ),
            const SizedBox(height: 12),

            _responsiveRow([
              _SuccessNextCard(
                icon: Icons.laptop_mac_rounded,
                title: 'Access Partner Portal',
                sub: 'Log in to your partner dashboard and manage your business.',
                ctaLabel: 'Go to Portal →',
                primary: true,
                onTap: () => context.go('/partner/login'),
              ),
              _SuccessNextCard(
                icon: Icons.school_outlined,
                title: 'Complete Onboarding',
                sub: 'Get product training, sales materials and support.',
                ctaLabel: 'Start Training →',
                onTap: () => context.go('/partner/activate'),
              ),
              _SuccessNextCard(
                icon: Icons.download_rounded,
                title: 'Download Resources',
                sub: 'Access brochures, demos and marketing collateral.',
                ctaLabel: 'Download →',
                onTap: () => context.go('/products'),
              ),
              _SuccessNextCard(
                icon: Icons.headset_mic_outlined,
                title: 'Get Support',
                sub: 'Our partner success team is here to help you.',
                ctaLabel: 'Contact Support →',
                onTap: () => context.go('/contact'),
              ),
            ], gap: 10, breakpoint: 780),
            const SizedBox(height: 18),

            _refPrimaryCta(
              leadingIcon: Icons.home_outlined,
              label: active
                  ? 'Go to Partner Dashboard →'
                  : 'Track Application Status →',
              onPressed: () => context.go(active
                  ? '/partner/login'
                  : '/partner/application/track?ref=${Uri.encodeComponent(_sess.applicationCode ?? '')}'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuccessNextCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  final String ctaLabel;
  final bool primary;
  final VoidCallback onTap;

  const _SuccessNextCard({
    required this.icon,
    required this.title,
    required this.sub,
    required this.ctaLabel,
    this.primary = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _kRefSectionBg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _kRefSectionBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: _kRefViolet),
              const SizedBox(width: 7),
              Expanded(
                child: Text(title,
                    style: ShamiitPalette.sans(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        color: _kRefInk)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(sub,
              style: ShamiitPalette.sans(
                  fontSize: 10.8, color: _kRefMuted, height: 1.3)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: primary
                ? _refPrimaryCta(label: ctaLabel, onPressed: onTap)
                : _refOutlineButton(label: ctaLabel, onPressed: onTap),
          ),
        ],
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
      currentStep: 4,
      completedSteps: 3,
      child: _whiteWizardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stepHeaderRow(
              step: 4,
              title: 'Loan Application & Activation',
              subtitle:
                  'Your loan request has been submitted successfully. We will review your application and update you shortly.',
            ),
            const SizedBox(height: 14),

            // Banner Card matching screenshot
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF3EEFF), Color(0xFFEEF6FF)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kRefSectionBorder),
              ),
              child: LayoutBuilder(
                builder: (_, cons) {
                  final leftInfo = Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.description_outlined,
                            size: 28, color: _kRefViolet),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RichText(
                              text: TextSpan(
                                style: ShamiitPalette.sans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefInk,
                                ),
                                children: const [
                                  TextSpan(text: 'Your Loan Application is '),
                                  TextSpan(
                                    text: 'Under Review!',
                                    style: TextStyle(color: _kRefViolet),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Thank you for choosing EduSHAMIIT ERP Partner Program. Your loan application has been successfully submitted and is currently under review by our finance team.',
                              style: ShamiitPalette.sans(
                                  fontSize: 11.8, color: _kRefMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  final idChip = Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _kRefSectionBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Application ID',
                                  style: ShamiitPalette.sans(
                                      fontSize: 10, color: _kRefMuted)),
                              Text(
                                ref,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ShamiitPalette.sans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: ref));
                            showMasterToast(context, 'Loan ID copied.');
                          },
                          child: const Icon(Icons.copy_rounded,
                              size: 16, color: _kRefViolet),
                        ),
                      ],
                    ),
                  );
                  if (cons.maxWidth < 700) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leftInfo,
                        const SizedBox(height: 10),
                        idChip,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: leftInfo),
                      const SizedBox(width: 14),
                      idChip,
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            _stepSummaryStrip(a),
            const SizedBox(height: 14),

            // 2-Column Lower Body: Status Stepper vs What's Next?
            _responsiveRow([
              _lavenderSection(
                icon: Icons.timeline_rounded,
                title: 'Loan Application Status',
                child: Column(
                  children: [
                    _LoanStageRow(
                      active: true,
                      title: 'Application Submitted',
                      sub: 'Your loan request has been received.',
                      badge: '${a['submitted_at'] ?? a['updated_at'] ?? ''}'
                          .split('T')
                          .first,
                    ),
                    const _LoanStageRow(
                      active: false,
                      title: 'Under Review',
                      sub:
                          'Our finance team is verifying your details and documents.',
                    ),
                    const _LoanStageRow(
                      active: false,
                      title: 'Decision & Approval',
                      sub: 'You will be notified once the loan is approved.',
                    ),
                    const _LoanStageRow(
                      active: false,
                      title: 'Partner Activation',
                      sub:
                          'Your partner account will be activated after loan approval.',
                      last: true,
                    ),
                  ],
                ),
              ),
              _lavenderSection(
                icon: Icons.track_changes_rounded,
                title: "What's Next?",
                subtitle:
                    "Here's what you can expect after submitting your loan application.",
                child: const Column(
                  children: [
                    _NextTimelineRow(
                      icon: Icons.notifications_none_rounded,
                      title: 'Review & Verification',
                      sub:
                          'We will verify your application, KYC and financial details.',
                    ),
                    SizedBox(height: 10),
                    _NextTimelineRow(
                      icon: Icons.mail_outline_rounded,
                      title: 'Get Updates',
                      sub:
                          "We'll keep you informed via email, SMS and WhatsApp.",
                    ),
                    SizedBox(height: 10),
                    _NextTimelineRow(
                      icon: Icons.rocket_launch_outlined,
                      title: 'Activation',
                      sub:
                          "Once approved, your partnership will be activated automatically and you'll get access to the partner dashboard.",
                    ),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 16),

            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              children: [
                _refOutlineButton(
                  label: '← Previous: Zone Selection',
                  onPressed: () =>
                      context.go('/partner/onboarding/zone-selection'),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _refOutlineButton(
                      icon: Icons.description_outlined,
                      label: 'View Application Details',
                      onPressed: () => context.go(
                          '/partner/application/track?ref=${Uri.encodeComponent(ref)}'),
                    ),
                    _refPrimaryCta(
                      leadingIcon: Icons.notifications_outlined,
                      label: 'Track Application Status →',
                      onPressed: () => context.go(
                          '/partner/application/track?ref=${Uri.encodeComponent(ref)}'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LoanStageRow extends StatelessWidget {
  final bool active;
  final String title;
  final String sub;
  final String? badge;
  final bool last;

  const _LoanStageRow({
    required this.active,
    required this.title,
    required this.sub,
    this.badge,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? _kRefViolet : Colors.white,
              border: Border.all(
                  color: active ? _kRefViolet : _kRefFieldBorder, width: 1.5),
            ),
            child: active
                ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: ShamiitPalette.sans(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                        color: _kRefInk)),
                Text(sub,
                    style: ShamiitPalette.sans(
                        fontSize: 11, color: _kRefMuted)),
              ],
            ),
          ),
          if (badge != null && badge!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge!,
                style: ShamiitPalette.sans(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF047857),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NextTimelineRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  const _NextTimelineRow({
    required this.icon,
    required this.title,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: _kRefSectionBorder),
          ),
          child: Icon(icon, size: 17, color: _kRefViolet),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: ShamiitPalette.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _kRefInk)),
              Text(sub,
                  style:
                      ShamiitPalette.sans(fontSize: 11, color: _kRefMuted)),
            ],
          ),
        ),
      ],
    );
  }
}
