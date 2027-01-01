import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shamiit_core/utils/js_helper.dart'
    show openRazorpayCheckout, openZohoPaymentsCheckout;
import 'package:shamiit_core/widgets/dropdowns/dropdowns.dart'
    show AppSearchableDropdownFormField;
import 'package:shamiit_core/utils/page_visibility_service.dart';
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
  return Container(
    width: double.infinity,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFFFFF), Color(0xFFFAF9FF)],
      ),
      border: Border.all(color: const Color(0xFFEDE9FE), width: 1.4),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.16),
          blurRadius: 34,
          offset: const Offset(0, 14),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.34),
          blurRadius: 28,
          offset: const Offset(0, 16),
        ),
      ],
    ),
    child: Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: child,
    ),
  );
}

Widget _stepHeaderRow({
  required int step,
  required String title,
  required String subtitle,
  Widget? trailing,
}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7.5),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF9333EA), Color(0xFF6D28D9), Color(0xFF4F46E5)],
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFFD8B4FE).withValues(alpha: 0.55),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _kRefViolet.withValues(alpha: 0.42),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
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
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: 10),
        trailing,
      ],
    ],
  );
}

class _PriorStepsWarningBanner extends StatelessWidget {
  final PartnerOnboardingSession sess;
  final int currentStep;

  const _PriorStepsWarningBanner({
    required this.sess,
    required this.currentStep,
  });

  @override
  Widget build(BuildContext context) {
    final noVerifiedDraft =
        (sess.applicationId ?? '').isEmpty || !sess.isEmailVerified;
    if (noVerifiedDraft && currentStep >= 2) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: const Color(0xFFFDBA74), width: 1.2),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.mark_email_unread_outlined,
                  color: Color(0xFFC2410C),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Verify Your Email in Step 1 First',
                        style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF9A3412),
                        ),
                      ),
                      Text(
                        'Your onboarding draft is saved only after your email OTP is verified.',
                        style: ShamiitPalette.sans(
                          fontSize: 11.5,
                          color: const Color(0xFF9A3412),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: () =>
                  context.go('/partner/onboarding/personal-details'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEA580C),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 15),
              label: const Text(
                'Go to Step 1',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    }
    if ((sess.applicationId ?? '').isEmpty) return const SizedBox.shrink();
    final needStep1 = currentStep >= 2 && !sess.isStep1Complete;
    final needStep2 = currentStep >= 3 && !sess.isStep2Complete;
    final needStep3 = currentStep >= 4 && !sess.isStep3Complete;
    if (!needStep1 && !needStep2 && !needStep3) return const SizedBox.shrink();

    final targetStep = needStep1
        ? 1
        : (needStep2 ? 2 : 3);
    final route = needStep1
        ? '/partner/onboarding/personal-details'
        : (needStep2
            ? '/partner/onboarding/financial-details'
            : '/partner/onboarding/zone-selection');
    final missing = sess.missingRequirements
        .where((m) =>
            currentStep >= 4 ||
            !m.contains('Step 4'))
        .take(3)
        .join(' • ');

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFFDBA74), width: 1.2),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.pending_actions_rounded,
                color: Color(0xFFC2410C),
                size: 20,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Previous Step $targetStep Is Incomplete',
                      style: ShamiitPalette.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF9A3412),
                      ),
                    ),
                    Text(
                      missing.isNotEmpty
                          ? missing
                          : 'Complete pending verification or details in Step $targetStep before finalizing.',
                      style: ShamiitPalette.sans(
                        fontSize: 11.8,
                        color: const Color(0xFF7C2D12),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: () => context.go(route),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF9A3412),
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFFDBA74)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 15),
            label: Text(
              'Finish Step $targetStep',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _lavenderSection({
  required IconData icon,
  required String title,
  String? subtitle,
  Widget? trailing,
  required Widget child,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(15, 13, 15, 14),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF9F8FF), Color(0xFFF1EDFF)],
      ),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFDCD5FA), width: 1.15),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF6D28D9).withValues(alpha: 0.06),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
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
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing,
            ],
          ],
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: ShamiitPalette.sans(fontSize: 12, color: _kRefMuted),
          ),
        ],
        const SizedBox(height: 10),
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
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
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
    borderRadius: BorderRadius.circular(13),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        gradient: selected
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF6F2FF), Color(0xFFEBE4FF)],
              )
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFFFFF), Color(0xFFF8F7FC)],
              ),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: selected ? _kRefViolet : _kRefFieldBorder,
          width: selected ? 1.6 : 1.05,
        ),
        boxShadow: [
          BoxShadow(
            color: selected
                ? _kRefViolet.withValues(alpha: 0.16)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: selected ? 14 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFFFFFF), Color(0xFFEDE9FE)],
                    )
                  : const LinearGradient(
                      colors: [Color(0xFFF8F7FF), Color(0xFFEFECFA)],
                    ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? _kRefViolet.withValues(alpha: 0.35)
                    : const Color(0xFFE2DCF7),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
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
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF8B5CF6), Color(0xFF6D28D9), Color(0xFF3B82F6)],
      ),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(
        color: const Color(0xFFD8B4FE).withValues(alpha: 0.45),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: _kRefViolet.withValues(alpha: 0.42),
          blurRadius: 16,
          offset: const Offset(0, 6),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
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
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFFFFF), Color(0xFFF3F0FC)],
      ),
      borderRadius: BorderRadius.circular(11),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: _kRefInk,
        backgroundColor: Colors.transparent,
        side: const BorderSide(color: Color(0xFFD5CEF2)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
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
              style:
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _stepSummaryStrip(Map<String, dynamic> a) {
  final isBiz = '${a['registration_type'] ?? 'individual'}' == 'business';
  final earnDisplay = '${a['earning_type'] ?? ''}'.isNotEmpty
      ? '${a['earning_type']} (${'${a['annual_turnover_range'] ?? a['annual_income_range'] ?? ''}'.isNotEmpty ? (a['annual_turnover_range'] ?? a['annual_income_range']) : 'Configured'})'
      : (isBiz ? 'Company / Business Income' : 'Personal Income');
  final rawZone = '${a['zone_summary'] ?? ''}'.trim();
  final zoneDisplay = rawZone.isNotEmpty ? rawZone : 'Open National';
  final rawPlan = '${a['plan_code'] ?? ''}'.trim();
  final planDisplay =
      rawPlan.isNotEmpty ? _formatPlanTitle(rawPlan) : 'Not Selected';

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
      cell(Icons.layers_outlined, 'Selected Plan', planDisplay,
          accent: true),
    ], gap: 10),
  );
}

// All dropdown items (Gender, Business Type, States, Countries, Salary/Turnover/Budget,
// Coverage Radius) are loaded dynamically from PostgreSQL Lookup Key-Value tables.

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
  String _selectedCountry = 'India';
  String _selectedCountryCode = 'IN';
  String _intlIdType = 'Passport';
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
  String? _emailOtpNotice;
  String? _mobileOtpNotice;
  Timer? _cooldownTimer;
  Timer? _autoSaveTimer;
  bool _hydrating = false;

  // Controllers
  final _fullName = TextEditingController();
  final _dob = TextEditingController();
  final _fatherOrSpouse = TextEditingController();
  final _bizName = TextEditingController();
  String _bizType = 'Private Limited';
  final _authRep = TextEditingController();
  final _bizReg = TextEditingController();
  final _gstin = TextEditingController();
  final _msme = TextEditingController();
  final _ownerPan = TextEditingController();
  final _ownerAadhaar = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _emailOtpCtrl = TextEditingController();
  final _mobileOtpCtrl = TextEditingController();
  final _address = TextEditingController();
  final _stateText = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _pan = TextEditingController();
  final _aadhaar = TextEditingController();

  bool get _isIndia => _selectedCountry.trim().toLowerCase() == 'india';

  String _countryDialHint() {
    for (final opt in _sess.lookupOptions('PARTNER_COUNTRY')) {
      if (opt.label.toLowerCase() == _selectedCountry.trim().toLowerCase()) {
        final d = opt.description.trim();
        if (d.startsWith('+')) {
          return d.split('|').first.trim();
        }
      }
    }
    return _isIndia ? '+91' : '+';
  }

  String _resolveCountryIso(String countryLabel) {
    for (final opt in _sess.lookupOptions('PARTNER_COUNTRY')) {
      if (opt.label.toLowerCase() == countryLabel.trim().toLowerCase()) {
        final d = opt.description;
        if (d.contains('|')) {
          final parts = d.split('|');
          if (parts.length >= 2 && parts[1].trim().length == 2) {
            return parts[1].trim().toUpperCase();
          }
        }
      }
    }
    if (countryLabel.trim().toLowerCase() == 'india') return 'IN';
    return countryLabel.trim().length >= 2
        ? countryLabel.trim().substring(0, 2).toUpperCase()
        : 'IN';
  }

  @override
  void initState() {
    super.initState();
    for (final c in [
      _fullName,
      _dob,
      _fatherOrSpouse,
      _bizName,
      _authRep,
      _bizReg,
      _gstin,
      _msme,
      _ownerPan,
      _ownerAadhaar,
      _email,
      _phone,
      _address,
      _stateText,
      _city,
      _pincode,
      _pan,
      _aadhaar,
    ]) {
      c.addListener(_scheduleAutoSave);
    }
    _load();
  }

  Future<void> _load() async {
    _hydrating = true;
    try {
      await _sess.ensureLoaded(refreshApp: true);
      await Future.wait([
        _sess.ensureLookupOptions('GENDER'),
        _sess.ensureLookupOptions('PARTNER_BUSINESS_TYPE'),
        _sess.ensureLookupOptions('INDIA_STATE'),
        _sess.ensureLookupOptions('PARTNER_COUNTRY'),
        _sess.ensureLookupOptions('INTERNATIONAL_ID_TYPE'),
      ]);
      if (widget.preselectedPlanCode != null &&
          widget.preselectedPlanCode!.isNotEmpty) {
        await _sess.setPreselectedPlanCode(widget.preselectedPlanCode);
      }
      if (_sess.application.isNotEmpty) {
        _hydrateFromSession();
      } else if (_sess.localPreDraft.isNotEmpty) {
        _hydrateFromMap(_sess.localPreDraft);
      }
    } finally {
      _hydrating = false;
    }
  }

  void _hydrateFromMap(Map<String, dynamic> a) {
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
    _msme.text = '${a['msme_number'] ?? ''}';
    _email.text = '${a['email'] ?? ''}';
    _phone.text = '${a['phone'] ?? ''}';
    _address.text = '${a['address'] ?? ''}';
    final ctry = '${a['country'] ?? 'India'}'.trim();
    _selectedCountry = ctry.isNotEmpty ? ctry : 'India';
    final cCode = '${a['country_code'] ?? ''}'.trim().toUpperCase();
    _selectedCountryCode =
        cCode.isNotEmpty ? cCode : _resolveCountryIso(_selectedCountry);
    final ipt = '${a['id_proof_type'] ?? ''}'.trim();
    if (ipt.isNotEmpty) {
      _intlIdType = ipt;
    }
    final st = '${a['state'] ?? ''}'.trim();
    _selectedState = st.isNotEmpty ? st : null;
    _stateText.text = st;
    _city.text = '${a['city'] ?? a['district'] ?? ''}';
    _pincode.text = '${a['pincode'] ?? ''}';
    _emailVerified = a['email_verified'] == true;
    _mobileVerified = a['phone_verified'] == true;
    _termsAccepted =
        a['terms_accepted'] == true && a['declarations_accepted'] == true;
    if (mounted) setState(() {});
  }

  void _hydrateFromSession() {
    _hydrating = true;
    try {
      final a = _sess.application;
      if (a.isEmpty) {
        _regType = 'individual';
        _gender = null;
        _selectedCountry = 'India';
        _selectedCountryCode = 'IN';
        _intlIdType = 'Passport';
        _selectedState = null;
        _emailVerified = false;
        _mobileVerified = false;
        _termsAccepted = false;
        _emailOtpSent = false;
        _mobileOtpSent = false;
        _emailOtpNotice = null;
        _mobileOtpNotice = null;
        for (final c in [
          _fullName,
          _dob,
          _fatherOrSpouse,
          _bizName,
          _authRep,
          _bizReg,
          _gstin,
          _msme,
          _ownerPan,
          _ownerAadhaar,
          _email,
          _phone,
          _emailOtpCtrl,
          _mobileOtpCtrl,
          _address,
          _stateText,
          _city,
          _pincode,
          _pan,
          _aadhaar,
        ]) {
          c.clear();
        }
        if (mounted) setState(() {});
        return;
      }
      _hydrateFromMap(a);
    } finally {
      _hydrating = false;
    }
  }

  Map<String, dynamic> _buildStep1Payload({required bool lenientForAutoSave}) {
    final panClean = _pan.text.trim().toUpperCase();
    final aadhaarClean = _aadhaar.text.trim().toUpperCase();
    final phoneRaw = _phone.text.trim();
    final phoneDigits = phoneRaw.replaceAll(RegExp(r'\D'), '');
    final minPhoneDigits = _isIndia ? 10 : 7;
    final gstinClean = _gstin.text.trim().toUpperCase();
    final resolvedState =
        _isIndia ? (_selectedState ?? '').trim() : _stateText.text.trim();

    final includePhone =
        !lenientForAutoSave || phoneRaw.isEmpty || phoneDigits.length >= minPhoneDigits;
    final includePan = panClean.isNotEmpty &&
        (!lenientForAutoSave ||
            (_isIndia
                ? RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(panClean)
                : panClean.length >= 4));
    final includeAadhaar = aadhaarClean.isNotEmpty &&
        (!lenientForAutoSave ||
            (_isIndia
                ? aadhaarClean.replaceAll(RegExp(r'\D'), '').length == 12
                : aadhaarClean.length >= 4));
    final includeGstin = gstinClean.isEmpty ||
        !lenientForAutoSave ||
        (_isIndia
            ? RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$')
                .hasMatch(gstinClean)
            : gstinClean.length >= 4);

    return {
      'registration_type': _regType,
      'full_name': _fullName.text.trim(),
      'date_of_birth': _dob.text.trim(),
      'gender': _gender ?? '',
      'father_or_spouse_name': _fatherOrSpouse.text.trim(),
      'legal_business_name': _bizName.text.trim(),
      'business_type': _bizType,
      'authorized_representative': _authRep.text.trim(),
      'business_registration_number': _bizReg.text.trim(),
      if (includeGstin) 'gstin': gstinClean,
      'msme_number': _msme.text.trim().toUpperCase(),
      'email': _email.text.trim(),
      if (includePhone) 'phone': phoneRaw,
      'address': _address.text.trim(),
      'country': _selectedCountry,
      'country_code': _selectedCountryCode,
      'id_proof_type': _isIndia ? 'Aadhaar' : _intlIdType,
      'state': resolvedState,
      'district': _city.text.trim(),
      'city': _city.text.trim(),
      'pincode': _pincode.text.trim(),
      if (_isIndia) ...{
        if (includePan) 'pan_number': panClean,
        if (includeAadhaar) 'aadhaar_number': aadhaarClean,
      } else ...{
        if (includePan) 'tax_id_number': panClean,
        if (includeAadhaar) 'national_id_number': aadhaarClean,
      },
      if (_ownerPan.text.trim().isNotEmpty)
        'owner_pan_number': _ownerPan.text.trim().toUpperCase(),
      if (_ownerAadhaar.text.trim().isNotEmpty)
        'owner_aadhaar_number': _ownerAadhaar.text.trim().toUpperCase(),
      if (!lenientForAutoSave && _regType == 'business')
        'require_business_docs': true,
      'declarations_accepted': _termsAccepted,
      'terms_accepted': _termsAccepted,
    };
  }

  void _scheduleAutoSave() {
    if (_hydrating || _saving) return;
    _autoSaveTimer?.cancel();
    if (!_emailVerified || !_sess.hasVerifiedDraft) {
      _autoSaveTimer = Timer(const Duration(milliseconds: 600), () async {
        if (!mounted || _emailVerified) return;
        await _sess.saveLocalPreDraft(_buildStep1Payload(lenientForAutoSave: true));
      });
      return;
    }
    _autoSaveTimer = Timer(const Duration(milliseconds: 1100), () async {
      if (!mounted || !_emailVerified || !_sess.hasVerifiedDraft || _saving) return;
      try {
        await _sess.savePersonalDetails(
          _buildStep1Payload(lenientForAutoSave: true),
          draftSave: true,
          silent: true,
        );
      } catch (_) {}
    });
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
    if (channel == 'mobile' && !_emailVerified) {
      showMasterToast(
        context,
        'Please verify your Email address via OTP first before verifying your phone number.',
        isError: true,
      );
      return;
    }
    if (target.isEmpty) {
      showMasterToast(
        context,
        channel == 'email'
            ? 'Enter email address first'
            : (_isIndia
                ? 'Enter 10-digit mobile number first'
                : 'Enter your international phone number first'),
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
      final res = await _sess.sendOtp(channel: channel, targetValue: target);
      if (!mounted) return;
      final fbSent = res['email_fallback_sent'] == true;
      final fbMail = (res['fallback_email_masked'] ?? '').toString();
      setState(() {
        if (channel == 'email') {
          _emailOtpSent = true;
          _emailCooldown = 30;
          _emailOtpNotice = '6-digit code sent to $target';
        } else {
          _mobileOtpSent = true;
          _mobileCooldown = 30;
          _mobileOtpNotice = fbSent && fbMail.isNotEmpty
              ? 'Code also sent to $fbMail for immediate verification'
              : 'Enter the 6-digit code sent to $target';
        }
      });
      _startCooldownTick();
      showMasterToast(
        context,
        channel == 'mobile' && fbSent && fbMail.isNotEmpty
            ? 'Mobile verification code sent (also mailed to $fbMail).'
            : 'OTP sent to ${channel == 'email' ? target : 'mobile $target'}.',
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
      final res = await _sess.verifyOtp(
        channel: channel,
        otpCode: code,
        targetValue: channel == 'email' ? _email.text.trim() : null,
        registrationType: _regType,
        phone: _phone.text.trim(),
        initialStep1Payload:
            channel == 'email' ? _buildStep1Payload(lenientForAutoSave: true) : null,
      );
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _emailVerified = res['email_verified'] == true || _sess.isEmailVerified;
        _mobileVerified = res['phone_verified'] == true || _sess.isPhoneVerified;
        if (channel == 'email') {
          _emailOtpNotice = null;
        } else {
          _mobileOtpNotice = null;
        }
      });
      showMasterToast(
        context,
        channel == 'email'
            ? 'Email verified & draft ${_sess.applicationCode ?? ''} saved. Your progress will now auto-save.'
            : 'Mobile verified.',
      );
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
    if (!_emailVerified || !_sess.hasVerifiedDraft) {
      showMasterToast(
        context,
        'Please verify your Email address via OTP first before attaching KYC documents.',
        isError: true,
      );
      return;
    }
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

  Future<void> _showResumeDraftDialog() async {
    final resumed = await showDialog<bool>(
      context: context,
      builder: (_) => const _WizardResumeDraftDialog(),
    );
    if (resumed == true && mounted) {
      _hydrateFromSession();
      showMasterToast(
        context,
        'Draft ${_sess.applicationCode ?? ''} loaded cleanly.',
      );
      if (_sess.firstIncompleteStep > 1 && _sess.firstIncompleteStep <= 4) {
        context.go(_sess.firstIncompleteRoute);
      }
    }
  }

  Future<void> _submit({required bool advance}) async {
    if (!_emailVerified || !_sess.hasVerifiedDraft) {
      showMasterToast(
        context,
        advance
            ? 'Please verify your Email address via OTP before proceeding.'
            : 'Please verify your Email address via OTP first to save your draft.',
        isError: true,
      );
      return;
    }
    if (advance) {
      if (!_formKey.currentState!.validate()) return;
      if (!_termsAccepted) {
        showMasterToast(
          context,
          'Please accept the EduSHAMIIT ERP Partner Terms & Conditions and Privacy Policy.',
          isError: true,
        );
        return;
      }
    }
    _autoSaveTimer?.cancel();
    setState(() => _saving = true);
    try {
      final hasPrevPan =
          '${_sess.kyc['tax_id_masked'] ?? _sess.kyc['pan_masked'] ?? _sess.application['tax_id_masked'] ?? _sess.application['pan_masked'] ?? ''}'
              .trim()
              .isNotEmpty;
      final hasPrevAadhaar =
          '${_sess.kyc['aadhaar_last4'] ?? _sess.application['aadhaar_last4'] ?? ''}'
              .trim()
              .isNotEmpty;
      final panClean = _pan.text.trim().toUpperCase();
      final aadhaarClean = _aadhaar.text.trim().toUpperCase();
      final ownerPanClean = _ownerPan.text.trim().toUpperCase();
      final ownerAdhClean = _ownerAadhaar.text.trim().toUpperCase();
      final hasPrevOwnerPan =
          '${_sess.kyc['owner_pan_masked'] ?? _sess.application['owner_pan_masked'] ?? ''}'
              .trim()
              .isNotEmpty;
      final hasPrevOwnerAdh =
          '${_sess.kyc['owner_aadhaar_last4'] ?? _sess.application['owner_aadhaar_last4'] ?? ''}'
              .trim()
              .isNotEmpty;
      final uploadedTypes = _sess.documents
          .map((d) => '${d['document_type'] ?? ''}'.trim().toLowerCase())
          .where((t) => t.isNotEmpty)
          .toSet();
      if (advance) {
        if (_isIndia) {
          if (!hasPrevPan && panClean.isEmpty) {
            throw Exception(
              _regType == 'business'
                  ? 'Valid Company PAN Card number is required.'
                  : 'Valid 10-character PAN number is required.',
            );
          }
          if (_regType == 'individual' &&
              !hasPrevAadhaar &&
              aadhaarClean.replaceAll(RegExp(r'\D'), '').length != 12) {
            throw Exception('Valid 12-digit Aadhaar number is required for KYC.');
          }
          if (_regType == 'business') {
            if (!hasPrevOwnerAdh &&
                ownerAdhClean.replaceAll(RegExp(r'\D'), '').length != 12) {
              throw Exception(
                'Valid 12-digit Business Owner / Partner Aadhaar number is required.',
              );
            }
            if (!hasPrevOwnerPan && !hasPrevPan && ownerPanClean.isEmpty) {
              throw Exception(
                'Business Owner / Partner PAN number is required.',
              );
            }
            const reqBizDocs = {
              'coi': 'Certificate of Incorporation (COI PDF)',
              'gstin': 'GSTIN Certificate',
              'msme': 'MSME / Udyam Certificate',
              'company_pan': 'Company PAN Card',
              'owner_aadhaar': 'Owner / Partner Aadhaar Card',
              'owner_pan': 'Owner / Partner PAN Card',
            };
            final missing = reqBizDocs.entries
                .where((e) => !uploadedTypes.contains(e.key))
                .map((e) => e.value)
                .toList();
            if (missing.isNotEmpty) {
              throw Exception(
                'Please upload required Business & Owner KYC documents: ${missing.join(', ')}',
              );
            }
          }
        } else {
          if (_regType == 'individual' &&
              !hasPrevAadhaar &&
              aadhaarClean.length < 4) {
            throw Exception(
                'Valid $_intlIdType number (min 4 characters) is required for international KYC.');
          }
          if (_regType == 'business') {
            if (!hasPrevPan &&
                panClean.isEmpty &&
                _bizReg.text.trim().isEmpty &&
                _gstin.text.trim().isEmpty) {
              throw Exception(
                  'Enter Company Registration No., VAT ID, or National Tax ID for business KYC.');
            }
            const reqIntlBizDocs = {
              'coi': 'Certificate of Incorporation (COI PDF)',
              'company_pan': 'Company Tax ID / Registration Proof',
              'owner_aadhaar': 'Owner / Partner Passport or National ID',
              'owner_pan': 'Owner / Partner Tax ID',
            };
            final missing = reqIntlBizDocs.entries
                .where((e) => !uploadedTypes.contains(e.key))
                .map((e) => e.value)
                .toList();
            if (missing.isNotEmpty) {
              throw Exception(
                'Please upload required Business & Owner documents: ${missing.join(', ')}',
              );
            }
          }
        }
      }

      await _sess.savePersonalDetails(
        _buildStep1Payload(lenientForAutoSave: !advance),
        draftSave: !advance,
      );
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
    _autoSaveTimer?.cancel();
    _cooldownTimer?.cancel();
    for (final c in [
      _fullName,
      _dob,
      _fatherOrSpouse,
      _bizName,
      _authRep,
      _bizReg,
      _gstin,
      _msme,
      _ownerPan,
      _ownerAadhaar,
      _email,
      _phone,
      _emailOtpCtrl,
      _mobileOtpCtrl,
      _address,
      _stateText,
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
    final savedCountry =
        '${_sess.kyc['country'] ?? _sess.application['country'] ?? 'India'}'
            .trim()
            .toLowerCase();
    final savedCountryMatches =
        (savedCountry == 'india') == _isIndia;
    final savedProofLabel =
        '${_sess.kyc['id_proof_type'] ?? _sess.application['id_proof_type'] ?? ''}'
            .trim();
    final maskedPan = savedCountryMatches
        ? '${_sess.kyc['tax_id_masked'] ?? _sess.kyc['pan_masked'] ?? _sess.application['tax_id_masked'] ?? _sess.application['pan_masked'] ?? ''}'
        : '';
    final last4Aadhaar = savedCountryMatches
        ? '${_sess.kyc['aadhaar_last4'] ?? _sess.application['aadhaar_last4'] ?? ''}'
        : '';
    final genderOptions = {
      ..._sess.lookupOptions('GENDER').map((o) => o.label),
      if (_gender != null && _gender!.isNotEmpty) _gender!,
    }.toList();
    final businessTypeOptions = {
      ..._sess.lookupOptions('PARTNER_BUSINESS_TYPE').map((o) => o.label),
      if (_bizType.isNotEmpty) _bizType,
    }.toList();
    final countryOptions = {
      'India',
      ..._sess.lookupOptions('PARTNER_COUNTRY').map((o) => o.label),
      if (_selectedCountry.isNotEmpty) _selectedCountry,
    }.toList();
    final stateOptions = {
      ..._sess.lookupOptions('INDIA_STATE').map((o) => o.label),
      if (_selectedState != null && _selectedState!.isNotEmpty) _selectedState!,
    }.toList();
    final intlIdOptions = {
      ..._sess.lookupOptions('INTERNATIONAL_ID_TYPE').map((o) => o.code),
      if (_intlIdType.isNotEmpty) _intlIdType,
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
                trailing: OutlinedButton.icon(
                  onPressed: _showResumeDraftDialog,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kRefVioletDeep,
                    backgroundColor: const Color(0xFFF6F2FF),
                    side: BorderSide(color: _kRefViolet.withValues(alpha: 0.32)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.restore_rounded, size: 15),
                  label: const Text(
                    'Resume Draft',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _emailVerified
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF5F3FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _emailVerified
                        ? const Color(0xFFA7F3D0)
                        : _kRefViolet.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _emailVerified
                          ? Icons.cloud_done_rounded
                          : Icons.verified_user_outlined,
                      size: 16,
                      color: _emailVerified
                          ? const Color(0xFF059669)
                          : _kRefViolet,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: _sess,
                        builder: (_, __) {
                          final msg = !_emailVerified
                              ? 'Verify your Email OTP below to create your draft. Once verified, every step auto-saves automatically.'
                              : (_sess.autoSaving
                                  ? 'Email verified • Auto-saving progress...'
                                  : 'Email verified • Your progress is automatically saved at every step.');
                          return Text(
                            msg,
                            style: ShamiitPalette.sans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _emailVerified
                                  ? const Color(0xFF065F46)
                                  : _kRefVioletDeep,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 11),

              // 2-Card Registration Type Switch matching screenshot
              _responsiveRow([
                _radioTileCard(
                  icon: Icons.person_outline_rounded,
                  title: 'Personal (Individual Partner)',
                  subtitle: 'Register as an individual / self-employed partner',
                  selected: _regType == 'individual',
                  onTap: () {
                    setState(() => _regType = 'individual');
                    _scheduleAutoSave();
                  },
                ),
                _radioTileCard(
                  icon: Icons.apartment_rounded,
                  title: 'Business (Company / Organization)',
                  subtitle: 'Register as a company, firm or organization',
                  selected: _regType == 'business',
                  onTap: () {
                    setState(() => _regType = 'business');
                    _scheduleAutoSave();
                  },
                ),
              ]),
              const SizedBox(height: 11),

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
                          field: AppSearchableDropdownFormField<String>(
                            isExpanded: true,
                            value: genderOptions.contains(_gender) ? _gender : null,
                            initialValue:
                                genderOptions.contains(_gender) ? _gender : null,
                            decoration: _refInputDeco(
                              'Select gender',
                              prefixIcon: Icons.wc_outlined,
                            ),
                            items: genderOptions,
                            itemLabel: (g) => g,
                            onChanged: (v) {
                              setState(() => _gender = v);
                              _scheduleAutoSave();
                            },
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
                          field: AppSearchableDropdownFormField<String>(
                            isExpanded: true,
                            value: businessTypeOptions.contains(_bizType)
                                ? _bizType
                                : null,
                            initialValue: businessTypeOptions.contains(_bizType)
                                ? _bizType
                                : null,
                            decoration: _refInputDeco(
                              'Select entity type',
                              prefixIcon: Icons.category_outlined,
                            ),
                            items: businessTypeOptions,
                            itemLabel: (t) => t,
                            onChanged: (v) {
                              setState(() => _bizType = v ?? _bizType);
                              _scheduleAutoSave();
                            },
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
                    const SizedBox(height: 9),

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
                        noticeText: _emailOtpNotice,
                        onSendOtp: () => _sendOtp('email'),
                        onVerifyOtp: () => _verifyOtp('email'),
                      ),
                      _RefOtpInput(
                        label: 'Phone Number (${_countryDialHint()})',
                        optionalBadge: 'Verification Optional',
                        hint: _isIndia
                            ? 'Enter 10-digit mobile number'
                            : 'Enter international phone (${_countryDialHint()} ...)',
                        prefixIcon: Icons.call_outlined,
                        controller: _phone,
                        otpController: _mobileOtpCtrl,
                        verified: _mobileVerified,
                        otpSent: _mobileOtpSent,
                        sending: _sendingMobileOtp,
                        verifying: _verifyingMobileOtp,
                        cooldown: _mobileCooldown,
                        noticeText: _mobileOtpNotice,
                        onSendOtp: () => _sendOtp('mobile'),
                        onVerifyOtp: () => _verifyOtp('mobile'),
                      ),
                    ]),
                    const SizedBox(height: 9),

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
                          label: _isIndia
                              ? 'GSTIN & MSME / CIN Details'
                              : 'VAT / Company Reg. / EIN',
                          requiredMark: _isIndia,
                          field: Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _gstin,
                                  decoration: _refInputDeco(
                                    _isIndia
                                        ? '15-char GSTIN'
                                        : 'VAT, EIN or Incorporation ID',
                                    prefixIcon: Icons.receipt_long_outlined,
                                  ),
                                ),
                              ),
                              if (_isIndia) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _msme,
                                    decoration: _refInputDeco(
                                      'MSME / Udyam No.',
                                      prefixIcon: Icons.verified_outlined,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      _labeledField(
                        label: 'Country',
                        field: AppSearchableDropdownFormField<String>(
                          isExpanded: true,
                          value: countryOptions.contains(_selectedCountry)
                              ? _selectedCountry
                              : 'India',
                          initialValue: countryOptions.contains(_selectedCountry)
                              ? _selectedCountry
                              : 'India',
                          decoration: _refInputDeco(
                            'Select country',
                            prefixIcon: Icons.public_outlined,
                          ),
                          items: countryOptions,
                          itemLabel: (c) => c,
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              final wasIndia = _isIndia;
                              _selectedCountry = v;
                              _selectedCountryCode = _resolveCountryIso(v);
                              if (wasIndia != _isIndia) {
                                _selectedState = null;
                                _stateText.clear();
                              }
                            });
                            _scheduleAutoSave();
                          },
                          validator: (v) =>
                              (v == null || v.isEmpty) ? 'Required' : null,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 9),

                    // Row 4: Full Street Address
                    _labeledField(
                      label: _isIndia
                          ? 'Complete Address'
                          : 'Street Address / Building',
                      field: TextFormField(
                        controller: _address,
                        decoration: _refInputDeco(
                          _isIndia
                              ? 'Enter your complete address'
                              : 'Street address, suite or unit number',
                          prefixIcon: Icons.location_on_outlined,
                        ),
                        validator: (v) => (v == null || v.trim().length < 5)
                            ? 'Required'
                            : null,
                      ),
                    ),
                    const SizedBox(height: 9),

                    // Row 5: State/Province | City | Pincode/Postal Code
                    _responsiveRow([
                      _labeledField(
                        label: _isIndia ? 'State' : 'State / Province / Region',
                        field: _isIndia
                            ? AppSearchableDropdownFormField<String>(
                                isExpanded: true,
                                value: stateOptions.contains(_selectedState)
                                    ? _selectedState
                                    : null,
                                initialValue: stateOptions.contains(_selectedState)
                                    ? _selectedState
                                    : null,
                                decoration: _refInputDeco(
                                  'Select state',
                                  prefixIcon: Icons.location_on_outlined,
                                ),
                                items: stateOptions,
                                itemLabel: (s) => s,
                                onChanged: (v) {
                                  setState(() => _selectedState = v);
                                  _scheduleAutoSave();
                                },
                                validator: (v) => (v == null || v.isEmpty)
                                    ? 'Required'
                                    : null,
                              )
                            : TextFormField(
                                controller: _stateText,
                                decoration: _refInputDeco(
                                  'Enter state, province or region',
                                  prefixIcon: Icons.map_outlined,
                                ),
                              ),
                      ),
                      _labeledField(
                        label: _isIndia ? 'City' : 'City / Town',
                        field: TextFormField(
                          controller: _city,
                          decoration: _refInputDeco(
                            _isIndia ? 'Enter city' : 'Enter city or town',
                            prefixIcon: Icons.location_city_outlined,
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty)
                                  ? 'Required'
                                  : null,
                        ),
                      ),
                      _labeledField(
                        label: _isIndia ? 'Pincode' : 'Postal / ZIP Code',
                        field: TextFormField(
                          controller: _pincode,
                          decoration: _refInputDeco(
                            _isIndia
                                ? 'Enter pincode'
                                : 'Enter postal or ZIP code',
                            prefixIcon: Icons.markunread_mailbox_outlined,
                          ),
                          validator: (v) =>
                              (v == null || v.trim().length < 3)
                                  ? 'Required'
                                  : null,
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Section 2: Identity & Address Proof Details + Lock Note Box
              _lavenderSection(
                icon: Icons.badge_outlined,
                title: 'Identity & Address Proof Details',
                trailing: OutlinedButton.icon(
                  onPressed:
                      _uploadingDoc ? null : () => _uploadKycDoc('pan_card'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kRefVioletDeep,
                    backgroundColor: Colors.white,
                    side: BorderSide(
                        color: _kRefViolet.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.upload_file_rounded,
                      size: 14, color: _kRefViolet),
                  label: Text(
                    _uploadingDoc
                        ? 'Uploading...'
                        : 'Attach KYC Doc (${_sess.documents.length})',
                    style: const TextStyle(
                        fontSize: 11.2, fontWeight: FontWeight.w700),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (maskedPan.isNotEmpty || last4Aadhaar.isNotEmpty) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.verified_user_rounded,
                                size: 16, color: Color(0xFF059669)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Tokenized KYC Saved (${[
                                  if (maskedPan.isNotEmpty)
                                    '${_isIndia ? 'PAN' : 'Tax ID'}: $maskedPan',
                                  if (last4Aadhaar.isNotEmpty)
                                    '${savedProofLabel.isNotEmpty ? savedProofLabel : (_isIndia ? 'Aadhaar' : _intlIdType)}: XXXX-$last4Aadhaar',
                                ].join(' • ')}). Leave fields blank to keep existing details.',
                                style: ShamiitPalette.sans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF065F46),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (!_isIndia && _regType == 'individual') ...[
                      _labeledField(
                        label: 'Government ID Type',
                        field: AppSearchableDropdownFormField<String>(
                          isExpanded: true,
                          value: intlIdOptions.contains(_intlIdType)
                              ? _intlIdType
                              : intlIdOptions.first,
                          initialValue: intlIdOptions.contains(_intlIdType)
                              ? _intlIdType
                              : intlIdOptions.first,
                          decoration: _refInputDeco(
                            'Select ID document type',
                            prefixIcon: Icons.badge_outlined,
                          ),
                          items: intlIdOptions,
                          itemLabel: (v) => v,
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _intlIdType = v);
                              _scheduleAutoSave();
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 9),
                    ],
                    _responsiveRow([
                      if (_regType == 'individual') ...[
                        _labeledField(
                          label: _isIndia
                              ? 'Aadhaar Card Number'
                              : '$_intlIdType Number',
                          requiredMark: true,
                          field: TextFormField(
                            controller: _aadhaar,
                            obscureText: _isIndia,
                            maxLength: _isIndia ? 12 : 32,
                            decoration: _refInputDeco(
                              last4Aadhaar.isNotEmpty
                                  ? 'Verified (XXXX-$last4Aadhaar)'
                                  : (_isIndia
                                      ? 'Enter 12-digit Aadhaar number'
                                      : 'Enter $_intlIdType number'),
                              prefixIcon: _isIndia
                                  ? Icons.fingerprint_rounded
                                  : Icons.badge_outlined,
                            ).copyWith(counterText: ''),
                          ),
                        ),
                        _labeledField(
                          label: _isIndia
                              ? 'PAN Card Number'
                              : 'National Tax ID / TIN / EIN (Optional)',
                          requiredMark: _isIndia,
                          field: TextFormField(
                            controller: _pan,
                            decoration: _refInputDeco(
                              maskedPan.isNotEmpty
                                  ? 'Verified ($maskedPan)'
                                  : (_isIndia
                                      ? 'Enter PAN (e.g. ABCDE1234F)'
                                      : 'Enter TIN, SSN, UTR or Business Tax ID'),
                              prefixIcon: Icons.credit_card_outlined,
                            ),
                          ),
                        ),
                      ] else ...[
                        _labeledField(
                          label: _isIndia
                              ? 'Company PAN Number'
                              : 'Company Tax ID / EIN',
                          requiredMark: true,
                          field: TextFormField(
                            controller: _pan,
                            decoration: _refInputDeco(
                              maskedPan.isNotEmpty
                                  ? 'Verified ($maskedPan)'
                                  : (_isIndia
                                      ? 'Company PAN (e.g. AABCS1234F)'
                                      : 'Company Tax ID / EIN'),
                              prefixIcon: Icons.business_outlined,
                            ),
                          ),
                        ),
                        _labeledField(
                          label: _isIndia
                              ? 'Owner / Partner Aadhaar Number'
                              : 'Owner / Partner National ID / Passport',
                          requiredMark: true,
                          field: TextFormField(
                            controller: _ownerAadhaar,
                            obscureText: _isIndia,
                            maxLength: _isIndia ? 12 : 32,
                            decoration: _refInputDeco(
                              _isIndia
                                  ? '12-digit Owner Aadhaar'
                                  : 'Owner Passport / National ID',
                              prefixIcon: Icons.fingerprint_rounded,
                            ).copyWith(counterText: ''),
                          ),
                        ),
                        _labeledField(
                          label: _isIndia
                              ? 'Owner / Partner PAN Number'
                              : 'Owner / Partner Tax ID',
                          requiredMark: true,
                          field: TextFormField(
                            controller: _ownerPan,
                            decoration: _refInputDeco(
                              _isIndia
                                  ? 'Owner PAN (e.g. ABCDE1234F)'
                                  : 'Owner Personal Tax ID',
                              prefixIcon: Icons.credit_card_outlined,
                            ),
                          ),
                        ),
                      ],
                    ], gap: 12, breakpoint: 720),
                    if (_regType == 'business') ...[
                      const SizedBox(height: 12),
                      Text(
                        'Mandatory Business & Owner Compliance Documents (PDF / Image)',
                        style: ShamiitPalette.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _kRefVioletDeep,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final item in [
                            ('coi', 'COI (Cert. of Incorporation PDF)', true),
                            if (_isIndia) ('gstin', 'GSTIN Certificate', true),
                            if (_isIndia) ('msme', 'MSME / Udyam Certificate', true),
                            ('company_pan', _isIndia ? 'Company PAN Card' : 'Company Tax ID Proof', true),
                            ('owner_aadhaar', _isIndia ? 'Owner Aadhaar Card' : 'Owner Passport / ID', true),
                            ('owner_pan', _isIndia ? 'Owner PAN Card' : 'Owner Tax ID', true),
                          ])
                            Builder(builder: (_) {
                              final docMatch = _sess.documents.cast<Map<String, dynamic>?>().firstWhere(
                                    (d) => '${d?['document_type'] ?? ''}'.trim().toLowerCase() == item.$1,
                                    orElse: () => null,
                                  );
                              final uploaded = docMatch != null;
                              return OutlinedButton.icon(
                                onPressed: _uploadingDoc ? null : () => _uploadKycDoc(item.$1),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: uploaded ? const Color(0xFFECFDF5) : Colors.white,
                                  foregroundColor: uploaded ? const Color(0xFF065F46) : _kRefVioletDeep,
                                  side: BorderSide(
                                    color: uploaded ? const Color(0xFF10B981) : _kRefViolet.withValues(alpha: 0.35),
                                  ),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: Icon(
                                  uploaded ? Icons.check_circle_rounded : Icons.upload_file_rounded,
                                  size: 16,
                                  color: uploaded ? const Color(0xFF059669) : _kRefViolet,
                                ),
                                label: Text(
                                  uploaded ? '${item.$2} ✓' : '${item.$2} *',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                              );
                            }),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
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
                                height: 1.32,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_sess.documents.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Attached: ${_sess.documents.map((d) => d['file_name']).join(', ')}',
                        style: ShamiitPalette.sans(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Checkbox Declaration Row
              InkWell(
                onTap: () {
                  setState(() => _termsAccepted = !_termsAccepted);
                  _scheduleAutoSave();
                },
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Checkbox(
                      value: _termsAccepted,
                      onChanged: (v) {
                        setState(() => _termsAccepted = v == true);
                        _scheduleAutoSave();
                      },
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
              const SizedBox(height: 10),

              // Bottom CTA Row
              SizedBox(
                width: double.infinity,
                child: Wrap(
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
  final String? optionalBadge;
  final String hint;
  final IconData prefixIcon;
  final TextEditingController controller;
  final TextEditingController otpController;
  final bool verified;
  final bool otpSent;
  final bool sending;
  final bool verifying;
  final int cooldown;
  final String? noticeText;
  final VoidCallback onSendOtp;
  final VoidCallback onVerifyOtp;

  const _RefOtpInput({
    required this.label,
    this.optionalBadge,
    required this.hint,
    required this.prefixIcon,
    required this.controller,
    required this.otpController,
    required this.verified,
    required this.otpSent,
    required this.sending,
    required this.verifying,
    required this.cooldown,
    this.noticeText,
    required this.onSendOtp,
    required this.onVerifyOtp,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            children: [
              Flexible(
                child: RichText(
                  text: TextSpan(
                    style: ShamiitPalette.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _kRefInk,
                    ),
                    children: [
                      TextSpan(text: label),
                      const TextSpan(
                        text: ' *',
                        style: TextStyle(color: Color(0xFFDC2626)),
                      ),
                    ],
                  ),
                ),
              ),
              if (optionalBadge != null && !verified) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: Text(
                    optionalBadge!,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Column(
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
              const SizedBox(width: 6),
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
                  minimumSize: const Size(0, 38),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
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
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (!verified && otpSent) ...[
            if (noticeText != null && noticeText!.isNotEmpty) ...[
              const SizedBox(height: 5),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  noticeText!,
                  style: ShamiitPalette.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _kRefViolet,
                  ),
                ),
              ),
            ],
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
  final _otherSectorCtrl = TextEditingController();
  bool _saving = false;
  bool _hydrating = false;
  bool _isBusiness = false;
  String _earningType = 'Personal Income';
  String _incomeRange = '';
  String _turnoverRange = '';
  String _businessCategory = '';
  String _businessExperience = '';
  String _funding = 'self_funded';
  Timer? _autoSaveTimer;

  @override
  void initState() {
    super.initState();
    _otherSectorCtrl.addListener(_scheduleAutoSave);
    _init();
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _otherSectorCtrl.dispose();
    super.dispose();
  }

  void _scheduleAutoSave() {
    if (_hydrating || _saving || !_sess.hasVerifiedDraft) return;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted || _saving || !_sess.hasVerifiedDraft) return;
      final isOthers = _businessCategory.trim().toLowerCase() == 'others';
      final effectiveCategory =
          isOthers ? _otherSectorCtrl.text.trim() : _businessCategory.trim();
      if (isOthers && effectiveCategory.isEmpty) return;
      try {
        await _sess.saveFinancialDetails(
          {
            'earning_type': _earningType,
            'annual_income_range': _isBusiness ? '' : _incomeRange,
            'annual_turnover_range': _isBusiness ? _turnoverRange : '',
            'business_category': effectiveCategory,
            'business_experience': _businessExperience,
            'investment_budget': '',
            'funding_type': _funding,
          },
          draftSave: true,
          silent: true,
        );
      } catch (_) {}
    });
  }

  Future<void> _init() async {
    _hydrating = true;
    try {
      await _sess.ensureLoaded(refreshApp: true);
      await Future.wait([
        _sess.ensureLookupOptions('PARTNER_SALARY_RANGE'),
        _sess.ensureLookupOptions('PARTNER_TURNOVER_RANGE'),
        _sess.ensureLookupOptions('PARTNER_BUSINESS_CATEGORY'),
        _sess.ensureLookupOptions('PARTNER_EXPERIENCE'),
      ]);
      final a = _sess.application;
      final regType =
          '${a['registration_type'] ?? 'individual'}'.trim().toLowerCase();
      _isBusiness = regType == 'business';
      _earningType =
          _isBusiness ? 'Company / Business Income' : 'Personal Income';
      final categories = _categoryOptions();
      if (a.isNotEmpty) {
        _incomeRange =
            sanitizeMojibakeLabel('${a['annual_income_range'] ?? ''}');
        _turnoverRange =
            sanitizeMojibakeLabel('${a['annual_turnover_range'] ?? ''}');
        final savedCat =
            sanitizeMojibakeLabel('${a['business_category'] ?? ''}');
        if (savedCat.isNotEmpty) {
          if (categories
              .any((c) => c.toLowerCase() == savedCat.toLowerCase())) {
            _businessCategory = categories.firstWhere(
                (c) => c.toLowerCase() == savedCat.toLowerCase());
          } else {
            _businessCategory = 'Others';
            _otherSectorCtrl.text = savedCat;
          }
        }
        if ('${a['business_experience'] ?? ''}'.isNotEmpty) {
          _businessExperience =
              sanitizeMojibakeLabel('${a['business_experience']}');
        }
        if ('${a['funding_type'] ?? ''}'.isNotEmpty) {
          _funding = '${a['funding_type']}'.trim().toLowerCase();
        }
      }
      if (_businessCategory.isEmpty && categories.isNotEmpty) {
        _businessCategory = categories.first;
      }
      final expOpts = _sess.lookupOptions('PARTNER_EXPERIENCE');
      if (_businessExperience.isEmpty && expOpts.isNotEmpty) {
        _businessExperience = sanitizeMojibakeLabel(expOpts.first.label);
      }
      if (mounted) setState(() {});
    } finally {
      _hydrating = false;
    }
  }

  List<String> _lookupOrCfgLabels(String lookupKey, String cfgKey) {
    final seen = <String>{};
    final out = <String>[];
    void addClean(String raw) {
      final clean = sanitizeMojibakeLabel(raw);
      if (clean.isEmpty) return;
      final norm = clean.toUpperCase();
      if (seen.add(norm)) out.add(clean);
    }

    final fromLookup = _sess.lookupOptions(lookupKey).map((o) => o.label).toList();
    if (fromLookup.isNotEmpty) {
      for (final s in fromLookup) {
        addClean(s);
      }
      return out;
    }
    final v = _sess.financialRanges[cfgKey];
    if (v is List && v.isNotEmpty) {
      for (final e in v) {
        addClean(e is Map ? '${e['label'] ?? e['value'] ?? ''}' : '$e');
      }
    }
    return out;
  }

  List<String> _categoryOptions() {
    final list = _lookupOrCfgLabels(
      'PARTNER_BUSINESS_CATEGORY',
      'business_categories',
    );
    if (!list.any((e) => e.trim().toLowerCase() == 'others')) {
      list.add('Others');
    }
    return list;
  }

  Future<void> _save({required bool advance}) async {
    final isOthers = _businessCategory.trim().toLowerCase() == 'others';
    final effectiveCategory =
        isOthers ? _otherSectorCtrl.text.trim() : _businessCategory.trim();
    if (isOthers && effectiveCategory.isEmpty) {
      showMasterToast(
        context,
        'Please specify your sector or category under "Others".',
        isError: true,
      );
      return;
    }
    _autoSaveTimer?.cancel();
    setState(() => _saving = true);
    try {
      await _sess.saveFinancialDetails(
        {
          'earning_type': _earningType,
          'annual_income_range': _isBusiness ? '' : _incomeRange,
          'annual_turnover_range': _isBusiness ? _turnoverRange : '',
          'business_category': effectiveCategory,
          'business_experience': _businessExperience,
          'investment_budget': '',
          'funding_type': _funding,
        },
        draftSave: !advance,
      );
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
    final incomes = {
      ..._lookupOrCfgLabels('PARTNER_SALARY_RANGE', 'salary_ranges'),
      if (_incomeRange.isNotEmpty) _incomeRange,
    }.toList();
    final turnovers = {
      ..._lookupOrCfgLabels('PARTNER_TURNOVER_RANGE', 'turnover_ranges'),
      if (_turnoverRange.isNotEmpty) _turnoverRange,
    }.toList();
    final categories = _categoryOptions();
    final experiences = {
      ..._lookupOrCfgLabels('PARTNER_EXPERIENCE', 'business_experience_options'),
      if (_businessExperience.isNotEmpty) _businessExperience,
    }.toList();
    final isOthersSelected =
        _businessCategory.trim().toLowerCase() == 'others';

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
                  'Complete your optional earning details, sector background, and funding preference.',
            ),
            const SizedBox(height: 16),
            _PriorStepsWarningBanner(sess: _sess, currentStep: 2),

            // Section 1: Earning Profile (adapts cleanly to Step 1 registration_type; optional)
            _lavenderSection(
              icon: _isBusiness
                  ? Icons.apartment_rounded
                  : Icons.person_outline_rounded,
              title: _isBusiness
                  ? 'Business Turnover Profile (Optional)'
                  : 'Earning Profile (Optional)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECE9FE),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: _kRefViolet.withValues(alpha: 0.25)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isBusiness
                                  ? Icons.business_center_rounded
                                  : Icons.badge_outlined,
                              size: 14,
                              color: _kRefViolet,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _isBusiness
                                    ? 'Selected Profile: Business Entity'
                                    : 'Selected Profile: Individual Partner',
                                style: ShamiitPalette.sans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _kRefViolet,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            context.go('/partner/onboarding/personal-details'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Change in Step 1',
                          style: ShamiitPalette.sans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _kRefViolet,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_isBusiness)
                    _labeledField(
                      label: 'Annual Turnover (Last Financial Year) — Optional',
                      requiredMark: false,
                      field: AppSearchableDropdownFormField<String>(
                        isExpanded: true,
                        value: turnovers.contains(_turnoverRange)
                            ? _turnoverRange
                            : null,
                        initialValue: turnovers.contains(_turnoverRange)
                            ? _turnoverRange
                            : null,
                        decoration: _refInputDeco(
                          'Select turnover range (optional)',
                          prefixIcon: Icons.bar_chart_rounded,
                        ),
                        items: turnovers,
                        itemLabel: (e) => e,
                        onChanged: (v) {
                          setState(() => _turnoverRange = v ?? '');
                          _scheduleAutoSave();
                        },
                      ),
                    )
                  else
                    _labeledField(
                      label: 'Annual Salary / Income (Approx.) — Optional',
                      requiredMark: false,
                      field: AppSearchableDropdownFormField<String>(
                        isExpanded: true,
                        value: incomes.contains(_incomeRange)
                            ? _incomeRange
                            : null,
                        initialValue: incomes.contains(_incomeRange)
                            ? _incomeRange
                            : null,
                        decoration: _refInputDeco(
                          'Select salary range (optional)',
                          prefixIcon: Icons.currency_rupee_rounded,
                        ),
                        items: incomes,
                        itemLabel: (e) => e,
                        onChanged: (v) {
                          setState(() => _incomeRange = v ?? '');
                          _scheduleAutoSave();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 2: Sector Background & Funding (Investment Budget removed; 'Others' supported)
            _lavenderSection(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Sector Profile & Funding',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _responsiveRow([
                    _labeledField(
                      label: _isBusiness
                          ? 'Business / Sector Category'
                          : 'Sector / Occupation Category',
                      requiredMark: false,
                      field: AppSearchableDropdownFormField<String>(
                        isExpanded: true,
                        value: categories.contains(_businessCategory)
                            ? _businessCategory
                            : null,
                        initialValue: categories.contains(_businessCategory)
                            ? _businessCategory
                            : null,
                        decoration: _refInputDeco(
                          'Select sector category',
                          prefixIcon: Icons.category_outlined,
                        ),
                        items: categories,
                        itemLabel: (c) => c,
                        onChanged: (v) {
                          setState(() {
                            _businessCategory = v ?? _businessCategory;
                            if (_businessCategory.trim().toLowerCase() !=
                                'others') {
                              _otherSectorCtrl.clear();
                            }
                          });
                          _scheduleAutoSave();
                        },
                      ),
                    ),
                    _labeledField(
                      label: 'Business / Industry Experience',
                      requiredMark: false,
                      field: AppSearchableDropdownFormField<String>(
                        isExpanded: true,
                        value: experiences.contains(_businessExperience)
                            ? _businessExperience
                            : null,
                        initialValue: experiences.contains(_businessExperience)
                            ? _businessExperience
                            : null,
                        decoration: _refInputDeco(
                          'Select experience',
                          prefixIcon: Icons.work_history_outlined,
                        ),
                        items: experiences,
                        itemLabel: (x) => x,
                        onChanged: (v) {
                          setState(() =>
                              _businessExperience = v ?? _businessExperience);
                          _scheduleAutoSave();
                        },
                      ),
                    ),
                  ]),
                  if (isOthersSelected) ...[
                    const SizedBox(height: 12),
                    _labeledField(
                      label: 'Specify Sector / Category',
                      field: TextFormField(
                        controller: _otherSectorCtrl,
                        decoration: _refInputDeco(
                          'Enter your business or industry sector',
                          prefixIcon: Icons.edit_note_rounded,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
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
                      onTap: () {
                        setState(() => _funding = 'self_funded');
                        _scheduleAutoSave();
                      },
                    ),
                    _radioTileCard(
                      icon: Icons.account_balance_rounded,
                      title: 'Loan',
                      subtitle: 'I want to apply for a loan to invest',
                      selected: _funding == 'loan',
                      onTap: () {
                        setState(() => _funding = 'loan');
                        _scheduleAutoSave();
                      },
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
                        LayoutBuilder(
                          builder: (_, hc) {
                            final leftCol = Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _StackedCoinsIcon(size: 20),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                            );
                            final rightCol = Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.account_balance_rounded,
                                    size: 20, color: _kRefViolet),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                            );
                            if (hc.maxWidth < 580) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  leftCol,
                                  const Divider(
                                      height: 20, color: Color(0xFFD9D2F8)),
                                  rightCol,
                                ],
                              );
                            }
                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: leftCol),
                                  const VerticalDivider(
                                      width: 24, color: Color(0xFFD6CEFA)),
                                  Expanded(child: rightCol),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,
              child: Wrap(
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
  String _selectedTierCode = 'students_2000';
  String _regionMarket = 'india';
  String _selectedCountryFilter = 'all';
  String _selectedState = 'Uttar Pradesh';
  int _radiusKm = 50;
  bool _checking = false;
  bool _saving = false;
  bool _hydrating = false;
  bool _loadingPlans = true;
  bool _previewLoading = false;
  Map<String, dynamic>? _availability;
  Map<String, dynamic>? _pricingPreview;
  String? _couponFeedback;
  bool _couponFeedbackOk = false;
  Timer? _autoSaveTimer;

  final _country = TextEditingController(text: 'India');
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _couponCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _country.addListener(_scheduleAutoSaveStep3);
    _city.addListener(_scheduleAutoSaveStep3);
    _pincode.addListener(_scheduleAutoSaveStep3);
    _init();
  }

  void _scheduleAutoSaveStep3() {
    if (_hydrating || _saving || !_sess.hasVerifiedDraft) return;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted || _saving || !_sess.hasVerifiedDraft) return;
      try {
        final zoneValid = !_wantsDedicated ||
            (_zoneType == 'domestic' && _pincode.text.trim().length >= 4) ||
            (_zoneType == 'international' &&
                _country.text.trim().isNotEmpty &&
                _country.text.trim().toLowerCase() != 'india');
        if (zoneValid) {
          await _sess.selectZone(
            {
              'wants_dedicated_zone': _wantsDedicated,
              'zone_type': _zoneType,
              'country': _zoneType == 'domestic' ? 'India' : _country.text.trim(),
              'state': _selectedState,
              'district': '',
              'city': _city.text.trim(),
              'pincode': _pincode.text.trim(),
              'coverage_radius_km': _radiusKm,
              if (_selectedZoneId != null) 'zone_id': _selectedZoneId,
            },
            draftSave: true,
            silent: true,
          );
        }
        if ((_selectedPlanCode ?? '').isNotEmpty) {
          await _sess.selectPlan(
            _selectedPlanCode!,
            studentTierCode: _selectedTierCode,
            regionMarket: _regionMarket,
            couponCode: _couponCtrl.text.trim(),
            draftSave: true,
            silent: true,
          );
        }
      } catch (_) {}
    });
  }

  Future<void> _init() async {
    _hydrating = true;
    setState(() => _loadingPlans = _sess.plans.isEmpty);
    try {
      await _sess.ensureLoaded(refreshApp: true);
      await Future.wait([
        _sess.ensureLookupOptions('INDIA_STATE'),
        _sess.ensureLookupOptions('PARTNER_COUNTRY'),
        _sess.ensureLookupOptions('PARTNER_COVERAGE_RADIUS'),
      ]);
    } catch (_) {}
    final radiusOpts = _sess
        .lookupOptions('PARTNER_COVERAGE_RADIUS')
        .map((o) => int.tryParse(o.code.trim()))
        .whereType<int>()
        .toList();
    final a = _sess.application;
    if (a.isNotEmpty) {
      _wantsDedicated = a['wants_dedicated_zone'] ?? true;
      if ('${a['zone_type'] ?? ''}' == 'international') {
        _zoneType = 'international';
        _regionMarket = 'international';
      } else if ('${a['region_market'] ?? ''}'.isNotEmpty) {
        _regionMarket = '${a['region_market']}'.toLowerCase() == 'international'
            ? 'international'
            : 'india';
      }
      _selectedZoneId = a['zone_id']?.toString();
      _selectedPlanCode = a['plan_code']?.toString();
      final stTier = '${a['student_tier_code'] ?? ''}'.trim();
      if (stTier.isNotEmpty) _selectedTierCode = stTier;
      final savedCoup = '${a['coupon_code'] ?? ''}'.trim();
      if (savedCoup.isNotEmpty) _couponCtrl.text = savedCoup;
      final st = '${a['zone_state'] ?? a['state'] ?? ''}'.trim();
      if (st.isNotEmpty) _selectedState = st;
      if ('${a['zone_country'] ?? ''}'.isNotEmpty) {
        _country.text = '${a['zone_country']}';
      }
      _city.text = '${a['zone_city'] ?? ''}';
      _pincode.text = '${a['zone_pincode'] ?? a['pincode'] ?? ''}';
      final r = (a['coverage_radius_km'] as num?)?.toInt();
      if (r != null && (radiusOpts.isEmpty || radiusOpts.contains(r))) {
        _radiusKm = r;
      }
    }
    if (_sess.hasVerifiedDraft) {
      try {
        await _sess.loadOnboardingPlans(regionMarket: _regionMarket);
      } catch (_) {}
    }
    final activeCatalog = _sess.onboardingPlans.isNotEmpty
        ? _sess.onboardingPlans
        : _sess.plans;
    if ((_selectedPlanCode == null || _selectedPlanCode!.isEmpty) &&
        (_sess.preselectedPlanCode ?? '').isNotEmpty &&
        activeCatalog.any((p) => '${p['code']}' == _sess.preselectedPlanCode)) {
      _selectedPlanCode = _sess.preselectedPlanCode;
    }
    if ((_selectedPlanCode == null || _selectedPlanCode!.isEmpty) &&
        activeCatalog.isNotEmpty) {
      final rec = activeCatalog.firstWhere(
        (p) => p['is_recommended'] == true,
        orElse: () => activeCatalog.first,
      );
      _selectedPlanCode = '${rec['code'] ?? ''}';
    }
    _hydrating = false;
    if (mounted) setState(() => _loadingPlans = false);
    if (_sess.hasVerifiedDraft && (_selectedPlanCode ?? '').isNotEmpty) {
      await _refreshPricingPreview(silentCouponError: true);
    }
  }

  Future<void> _refreshPricingPreview({bool silentCouponError = false}) async {
    if (!_sess.hasVerifiedDraft || (_selectedPlanCode ?? '').isEmpty) return;
    setState(() => _previewLoading = true);
    try {
      final res = await _sess.previewPlanPricing(
        planCode: _selectedPlanCode!,
        studentTierCode: _selectedTierCode,
        regionMarket: _regionMarket,
        couponCode: _couponCtrl.text.trim(),
        zoneId: _selectedZoneId,
        wantsDedicatedZone: _wantsDedicated,
        zoneType: _zoneType,
      );
      if (!mounted) return;
      final coupEntered = _couponCtrl.text.trim().isNotEmpty;
      final coupValid = res['coupon_valid'] == true;
      final coupMsg = '${res['coupon_message'] ?? ''}'.trim();
      setState(() {
        _pricingPreview = res;
        _previewLoading = false;
        if (coupEntered && coupMsg.isNotEmpty) {
          _couponFeedback = coupMsg;
          _couponFeedbackOk = coupValid;
        } else if (!coupEntered) {
          _couponFeedback = null;
          _couponFeedbackOk = false;
        }
      });
      if (!silentCouponError && coupEntered && !coupValid && coupMsg.isNotEmpty) {
        showMasterToast(context, coupMsg, isError: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _previewLoading = false);
        if (!silentCouponError) {
          showMasterToast(context, e.toString(), isError: true);
        }
      }
    }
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
    if (_wantsDedicated &&
        _zoneType == 'domestic' &&
        _pincode.text.trim().length < 4) {
      showMasterToast(
        context,
        'Enter a valid pincode for your dedicated territory (or choose "No, show all plans").',
        isError: true,
      );
      return;
    }
    if (_wantsDedicated &&
        _zoneType == 'international' &&
        (_country.text.trim().isEmpty ||
            _country.text.trim().toLowerCase() == 'india')) {
      showMasterToast(
        context,
        'Select an international country for your dedicated territory.',
        isError: true,
      );
      return;
    }
    _autoSaveTimer?.cancel();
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
      await _sess.selectPlan(
        _selectedPlanCode!,
        studentTierCode: _selectedTierCode,
        regionMarket: _regionMarket,
        couponCode: _couponCtrl.text.trim(),
      );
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
    _autoSaveTimer?.cancel();
    _country.dispose();
    _city.dispose();
    _pincode.dispose();
    _couponCtrl.dispose();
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
    final plans = _sess.onboardingPlans.isNotEmpty
        ? _sess.onboardingPlans
        : _sess.plans;
    final stateOpts = {
      ..._sess.lookupOptions('INDIA_STATE').map((o) => o.label),
      if (_selectedState.isNotEmpty) _selectedState,
    }.toList();
    final countryOpts = {
      ..._sess.lookupOptions('PARTNER_COUNTRY').map((o) => o.label),
      if (_country.text.trim().isNotEmpty) _country.text.trim(),
    }.toList();
    final radiusLookupOpts = _sess.lookupOptions('PARTNER_COVERAGE_RADIUS');
    final radiusValues = {
      ...radiusLookupOpts
          .map((o) => int.tryParse(o.code.trim()))
          .whereType<int>(),
      _radiusKm,
    }.toList()
      ..sort();
    final radiusLabelMap = <int, String>{
      for (final o in radiusLookupOpts)
        if (int.tryParse(o.code.trim()) != null)
          int.parse(o.code.trim()): o.label,
    };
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
            _PriorStepsWarningBanner(sess: _sess, currentStep: 3),

            // Top Question Bar: Do you want a Dedicated Zone?
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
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
                        onTap: () {
                          setState(() {
                            _wantsDedicated = true;
                            _availability = null;
                          });
                          _scheduleAutoSaveStep3();
                        },
                      ),
                      _InlineRadioPill(
                        label: 'No, show all plans',
                        selected: !_wantsDedicated,
                        onTap: () {
                          setState(() {
                            _wantsDedicated = false;
                            _availability = null;
                          });
                          _scheduleAutoSaveStep3();
                        },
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
                          leading: const _IndiaFlagIcon(),
                          label: 'India (Domestic)',
                          selected: _zoneType == 'domestic',
                          onTap: () {
                            setState(() {
                              _zoneType = 'domestic';
                              _availability = null;
                            });
                            _scheduleAutoSaveStep3();
                          },
                        ),
                        _InlineRadioPill(
                          leading: const Icon(
                            Icons.language_rounded,
                            size: 17,
                            color: Color(0xFF0284C7),
                          ),
                          label: 'International',
                          selected: _zoneType == 'international',
                          onTap: () {
                            setState(() {
                              _zoneType = 'international';
                              if (_country.text.trim().toLowerCase() ==
                                  'india') {
                                _country.text = '';
                              }
                              _availability = null;
                            });
                            _scheduleAutoSaveStep3();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _responsiveRow([
                      if (_zoneType == 'domestic')
                        _labeledField(
                          label: 'State',
                          field: AppSearchableDropdownFormField<String>(
                            isExpanded: true,
                            value: stateOpts.contains(_selectedState)
                                ? _selectedState
                                : null,
                            initialValue: stateOpts.contains(_selectedState)
                                ? _selectedState
                                : null,
                            decoration: _refInputDeco('Select state',
                                prefixIcon: Icons.apartment_rounded),
                            items: stateOpts,
                            itemLabel: (s) => s,
                            onChanged: (v) {
                              setState(() {
                                _selectedState = v ?? _selectedState;
                                _availability = null;
                              });
                              _scheduleAutoSaveStep3();
                            },
                          ),
                        )
                      else
                        Builder(builder: (_) {
                          final intlCountries = countryOpts
                              .where((c) => c.toLowerCase() != 'india')
                              .toList();
                          final listToUse = intlCountries.isNotEmpty
                              ? intlCountries
                              : countryOpts;
                          final curCountry = _country.text.trim();
                          return _labeledField(
                            label: 'Country',
                            field: AppSearchableDropdownFormField<String>(
                              isExpanded: true,
                              value: listToUse.contains(curCountry)
                                  ? curCountry
                                  : null,
                              initialValue: listToUse.contains(curCountry)
                                  ? curCountry
                                  : null,
                              decoration: _refInputDeco('Select country',
                                  prefixIcon: Icons.public_rounded),
                              items: listToUse,
                              itemLabel: (c) => c,
                              onChanged: (v) {
                                setState(() {
                                  _country.text = v ?? _country.text;
                                  _availability = null;
                                });
                                _scheduleAutoSaveStep3();
                              },
                            ),
                          );
                        }),
                      _labeledField(
                        label: _zoneType == 'domestic'
                            ? 'Pincode'
                            : 'City / Territory',
                        field: _zoneType == 'domestic'
                            ? TextField(
                                key: const ValueKey('zone_pincode'),
                                controller: _pincode,
                                onChanged: (_) =>
                                    setState(() => _availability = null),
                                decoration: _refInputDeco('e.g. 226010',
                                    prefixIcon:
                                        Icons.markunread_mailbox_outlined),
                              )
                            : TextField(
                                key: const ValueKey('zone_city'),
                                controller: _city,
                                decoration: _refInputDeco('City / Territory',
                                    prefixIcon: Icons.location_city_outlined),
                              ),
                      ),
                      _labeledField(
                        label: 'Coverage Radius',
                        field: AppSearchableDropdownFormField<int>(
                          isExpanded: true,
                          value: radiusValues.contains(_radiusKm)
                              ? _radiusKm
                              : null,
                          initialValue: radiusValues.contains(_radiusKm)
                              ? _radiusKm
                              : null,
                          decoration: _refInputDeco('Radius',
                              prefixIcon: Icons.gps_fixed_rounded),
                          items: radiusValues,
                          itemLabel: (r) => radiusLabelMap[r] ?? '$r km',
                          onChanged: (v) {
                            setState(() => _radiusKm = v ?? 50);
                            _scheduleAutoSaveStep3();
                          },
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
                                  _zoneType == 'domestic'
                                      ? 'You will get a dedicated zone within a $_radiusKm km radius from the selected pincode.'
                                      : 'Exclusive territory request for ${_country.text.trim().isNotEmpty ? _country.text.trim() : 'your selected country'} ($_radiusKm km coverage).',
                                  style: ShamiitPalette.sans(
                                      fontSize: 11, color: _kRefMuted),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: _checking ? null : _checkAvailability,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _checking
                                        ? 'Checking availability...'
                                        : (_availability == null
                                            ? 'Check zone availability'
                                            : (_availability!['available'] ==
                                                    true
                                                ? 'Zone Available'
                                                : '${_availability!['conflict_reason'] ?? 'Unavailable'}')),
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
                                if (!_checking) ...[
                                  const SizedBox(width: 4),
                                  Icon(
                                    _availability == null
                                        ? Icons.arrow_forward_rounded
                                        : (_availability!['available'] == true
                                            ? Icons.check_circle_rounded
                                            : Icons.error_outline_rounded),
                                    size: 14,
                                    color: _availability == null
                                        ? _kRefViolet
                                        : (_availability!['available'] == true
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFDC2626)),
                                  ),
                                ],
                              ],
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

            // Section 2: Yearly Partner Plans, Users Capacity Tiers & Live Pricing + Coupons
            _lavenderSection(
              icon: Icons.layers_outlined,
              title: 'Select Your Yearly Plan, Users Capacity & Coupon',
              subtitle:
                  'Annual Partner Licensing (INR for India / USD for International) tailored to zone: $zonePreview.',
              child: plans.isEmpty
                  ? (_loadingPlans
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: _kRefViolet,
                            ),
                          ),
                        )
                      : Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _kRefFieldBorder),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.cloud_off_outlined,
                                  color: _kRefViolet),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Live yearly plan pricing loads directly from database. Tap Retry to refresh catalog.',
                                  style: TextStyle(
                                    color: _kRefMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              _refOutlineButton(
                                label: 'Retry',
                                onPressed: _init,
                              ),
                            ],
                          ),
                        ))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Builder(builder: (_) {
                          final visiblePlans = plans.where((p) {
                            final mr = '${p['market_region'] ?? 'all'}'.toLowerCase();
                            if (mr != 'all' && mr != _regionMarket) return false;
                            if (_regionMarket == 'international' && _selectedCountryFilter != 'all') {
                              final cn = '${p['country_name'] ?? ''}'.trim();
                              if (cn.isNotEmpty && cn != _selectedCountryFilter) return false;
                            }
                            return true;
                          }).toList();
                          final intlCountries = plans
                              .where((p) => '${p['country_name'] ?? ''}'.trim().isNotEmpty)
                              .map((p) => '${p['country_name']}'.trim())
                              .toSet()
                              .toList();

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: _kRefFieldBorder),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (final m in const [
                                          ('india', 'India (INR)'),
                                          ('international', 'International (USD / Country)'),
                                        ])
                                          InkWell(
                                            onTap: () {
                                              setState(() {
                                                _regionMarket = m.$1;
                                                _selectedCountryFilter = 'all';
                                              });
                                              _refreshPricingPreview(silentCouponError: true);
                                              _scheduleAutoSaveStep3();
                                            },
                                            borderRadius: BorderRadius.circular(7),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 12, vertical: 7),
                                              decoration: BoxDecoration(
                                                color: _regionMarket == m.$1
                                                    ? _kRefViolet
                                                    : Colors.transparent,
                                                borderRadius: BorderRadius.circular(7),
                                              ),
                                              child: Text(
                                                m.$2,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: _regionMarket == m.$1
                                                      ? Colors.white
                                                      : _kRefInk,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (_regionMarket == 'international' && intlCountries.isNotEmpty)
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final cName in ['all', ...intlCountries])
                                          ChoiceChip(
                                            selected: _selectedCountryFilter == cName,
                                            label: Text(
                                              cName == 'all' ? 'All Countries / USD' : cName,
                                              style: const TextStyle(fontSize: 11.5),
                                            ),
                                            selectedColor: _kRefViolet.withValues(alpha: 0.16),
                                            onSelected: (_) => setState(() => _selectedCountryFilter = cName),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              LayoutBuilder(
                                builder: (ctx, c) {
                                  final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
                                  const gap = 14.0;
                                  final cw = (c.maxWidth - gap * (cols - 1)) / cols;
                                  return Wrap(
                                    spacing: gap,
                                    runSpacing: gap,
                                    children: [
                                      for (var i = 0; i < visiblePlans.length; i++)
                                        SizedBox(
                                          width: cw,
                                          child: _PlanTierCard(
                                            plan: visiblePlans[i],
                                            icon: _planIcon(i, '${visiblePlans[i]['code']}'),
                                            regionMarket: _regionMarket,
                                            selectedTierCode: _selectedTierCode,
                                            selected:
                                                _selectedPlanCode == '${visiblePlans[i]['code']}',
                                            onSelect: () {
                                              final p = visiblePlans[i];
                                              final capTier = p['is_unlimited_students'] == true || p['max_students'] == null
                                                  ? 'students_unlimited'
                                                  : 'students_${p['max_students']}';
                                              setState(() {
                                                _selectedPlanCode = '${p['code']}';
                                                _selectedTierCode = capTier;
                                              });
                                              _refreshPricingPreview(silentCouponError: true);
                                              _scheduleAutoSaveStep3();
                                            },
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          );
                        }),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _kRefSectionBorder),
                          ),
                          child: Builder(
                            builder: (_) {
                              final pv = _pricingPreview ?? {};
                              final cur = '${pv['currency'] ?? (_regionMarket == 'international' ? 'USD' : 'INR')}';
                              final act = (pv['actual_amount'] as num?) ?? 0;
                              final base = (pv['base_amount'] as num?) ?? 0;
                              final sur = (pv['zone_surcharge'] as num?) ?? 0;
                              final coupDisc = (pv['coupon_discount_amount'] as num?) ?? 0;
                              final tax = (pv['tax_amount'] as num?) ?? 0;
                              final tot = (pv['total_payable'] as num?) ?? 0;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Yearly Checkout Estimate & Coupon Code',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: _kRefInk),
                                      ),
                                      if (_previewLoading)
                                        const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _couponCtrl,
                                          textCapitalization: TextCapitalization.characters,
                                          decoration: _refInputDeco(
                                            'Have a coupon? Enter code (e.g. PARTNER10)',
                                            prefixIcon: Icons.local_offer_outlined,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _refOutlineButton(
                                        label: 'Apply Coupon',
                                        onPressed: _previewLoading
                                            ? () {}
                                            : () {
                                                _refreshPricingPreview();
                                                _scheduleAutoSaveStep3();
                                              },
                                      ),
                                    ],
                                  ),
                                  if (_couponFeedback != null) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      _couponFeedback!,
                                      style: TextStyle(
                                        fontSize: 11.8,
                                        fontWeight: FontWeight.w700,
                                        color: _couponFeedbackOk
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFDC2626),
                                      ),
                                    ),
                                  ],
                                  if (pv.isNotEmpty) ...[
                                    const Divider(height: 18),
                                    if (act > base)
                                      _PriceRow(
                                          'Actual List Price (Yearly)',
                                          PartnerOnboardingSession.formatMoney(act, currency: cur)),
                                    _PriceRow(
                                        'Discounted Plan (${pv['student_tier_label'] ?? _selectedTierCode})',
                                        PartnerOnboardingSession.formatMoney(base, currency: cur)),
                                    if (sur > 0)
                                      _PriceRow(
                                          'Territory Zone Surcharge',
                                          PartnerOnboardingSession.formatMoney(sur, currency: cur)),
                                    if (coupDisc > 0)
                                      _PriceRow(
                                          'Coupon Savings (${pv['coupon_code'] ?? ''})',
                                          '-${PartnerOnboardingSession.formatMoney(coupDisc, currency: cur)}'),
                                    _PriceRow(
                                        'Tax / GST (${pv['tax_rate_pct'] ?? (_regionMarket == 'international' ? 0 : 18)}%)',
                                        PartnerOnboardingSession.formatMoney(tax, currency: cur)),
                                    const Divider(height: 14),
                                    _PriceRow(
                                      'Total Payable (Yearly)',
                                      PartnerOnboardingSession.formatMoney(tot, currency: cur),
                                      bold: true,
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,
              child: Wrap(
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
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineRadioPill extends StatelessWidget {
  final Widget? leading;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _InlineRadioPill({
    this.leading,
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
            if (leading != null) ...[
              const SizedBox(width: 8),
              leading!,
            ],
            const SizedBox(width: 7),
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
  final String regionMarket;
  final String selectedTierCode;
  final bool selected;
  final VoidCallback onSelect;

  const _PlanTierCard({
    required this.plan,
    required this.icon,
    required this.regionMarket,
    required this.selectedTierCode,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final rec = plan['is_recommended'] == true;
    final isIntl = regionMarket == 'international';
    final pCurr = '${plan['currency'] ?? 'INR'}'.toUpperCase();
    final useCustomIntl = isIntl && pCurr != 'INR' && ((plan['actual_price'] as num?) ?? 0) > 0;
    final currency = useCustomIntl ? pCurr : (isIntl ? 'USD' : 'INR');
    final actFee = useCustomIntl
        ? ((plan['actual_price'] as num?) ?? 0)
        : ((plan[isIntl ? 'actual_price_usd' : 'actual_price_inr'] as num?) ?? 0);
    final fee = useCustomIntl
        ? ((plan['current_price'] as num?) ?? 0)
        : ((plan[isIntl ? 'current_price_usd' : 'current_price_inr'] as num?) ?? 0);
    final discPct = (plan[isIntl ? 'international_discount_pct' : 'india_discount_pct'] as num?) ??
        (plan['discount_percent'] as num?) ??
        0;
    final uCount = plan['max_users'] ?? plan['max_students'];
    final isUnlim = plan['is_unlimited_students'] == true;
    final rawCap = '${plan['capacity_label'] ?? ''}'.trim();
    final capacityLabel = rawCap.isNotEmpty
        ? rawCap
        : (isUnlim
            ? 'Unlimited Users'
            : (uCount is num && uCount > 0 ? 'Up to $uCount Users' : ''));
    final maxInst = plan['max_institutes'];
    final hasInst = maxInst is num && maxInst > 0;
    final revRaw = plan['revenue_share_pct'];
    final hasRev = revRaw is num && revRaw > 0;
    final countryName = '${plan['country_name'] ?? ''}'.trim();
    final descText = '${plan['description'] ?? ''}'.trim();
    final tierMetaParts = <String>[
      if (capacityLabel.isNotEmpty) capacityLabel,
      if (hasInst) 'Up to $maxInst Institutes',
      discPct > 0 ? '${discPct.toStringAsFixed(0)}% Off' : 'Yearly',
      if (hasRev) '$revRaw% Rev',
      if (countryName.isNotEmpty) countryName,
    ];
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
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFF6F1FF), Color(0xFFEBE3FF)],
                    )
                  : const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFFFFFF), Color(0xFFF8F7FC)],
                    ),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: selected ? _kRefViolet : const Color(0xFFDAD3F2),
                width: selected ? 1.8 : 1.1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: _kRefViolet.withValues(alpha: 0.24),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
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
                          if (descText.isNotEmpty)
                            Text(
                              descText,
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
                        if (actFee > fee && fee > 0)
                          Text(
                            PartnerOnboardingSession.formatMoney(actFee, currency: currency),
                            style: ShamiitPalette.sans(
                              fontSize: 12,
                              color: _kRefMuted,
                            ).copyWith(decoration: TextDecoration.lineThrough),
                          ),
                        Text(
                          fee > 0
                              ? PartnerOnboardingSession.formatMoney(fee, currency: currency)
                              : (discPct > 0 ? '${discPct.toStringAsFixed(0)}% Off' : 'Yearly'),
                          style: ShamiitPalette.sans(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: _kRefInk,
                          ),
                        ),
                        Text(
                          tierMetaParts.join(' • '),
                          style: ShamiitPalette.sans(
                              fontSize: 10.5, color: _kRefVioletDeep, fontWeight: FontWeight.w700),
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
  bool _checkingStatus = false;
  bool _submittingLoan = false;
  String? _localFundingOverride;
  Map<String, dynamic>? _paymentOrder;
  Map<String, dynamic>? _zohoSession;
  Map<String, dynamic>? _virtualAccount;
  Map<String, dynamic>? _dynamicQr;
  String? _upiVpa;
  String? _razorpayKeyId;
  int _amountPaise = 0;
  Map<String, dynamic> _prefill = {};
  String? _selectedBankCode;
  String _cardNetworkHint = 'Visa / Mastercard';
  final _cardHolderCtrl = TextEditingController();
  final _utrCtrl = TextEditingController();
  final _loanNotesCtrl = TextEditingController();
  final _step4CouponCtrl = TextEditingController();
  bool _applyingCoupon = false;
  Timer? _statusPollTimer;

  @override
  void initState() {
    super.initState();
    _initPaymentOrder();
  }

  Future<void> _switchFundingType(String targetType) async {
    setState(() => _localFundingOverride = targetType);
    if (_sess.applicationId == null) return;
    final a = _sess.application;
    if (!_sess.isStep1Complete) {
      // Unverified Step-1 draft switches interactively in UI without
      // triggering a 400 validation failure on /financial/{id}.
      return;
    }
    try {
      await _sess.saveFinancialDetails({
        'earning_type': '${a['earning_type'] ?? ''}'.isNotEmpty
            ? a['earning_type']
            : ('${a['registration_type'] ?? 'individual'}' == 'business'
                ? 'Company / Business Income'
                : 'Personal Income'),
        if ('${a['annual_income_range'] ?? ''}'.isNotEmpty)
          'annual_income_range': a['annual_income_range'],
        if ('${a['annual_turnover_range'] ?? ''}'.isNotEmpty)
          'annual_turnover_range': a['annual_turnover_range'],
        if ('${a['business_category'] ?? ''}'.isNotEmpty)
          'business_category': a['business_category'],
        if ('${a['business_experience'] ?? ''}'.isNotEmpty)
          'business_experience': a['business_experience'],
        'investment_budget': '${a['investment_budget'] ?? ''}',
        'funding_type': targetType,
      });
      if (mounted) setState(() => _localFundingOverride = null);
    } catch (_) {}
  }

  Future<void> _initPaymentOrder() async {
    await _sess.ensureLoaded(refreshApp: true);
    await _sess.ensureLookupOptions('NETBANKING_BANK');
    if (!mounted) return;
    final a = _sess.application;
    if (_cardHolderCtrl.text.trim().isEmpty) {
      _cardHolderCtrl.text =
          '${a['authorized_representative'] ?? a['full_name'] ?? a['legal_business_name'] ?? ''}'
              .trim();
    }
    final banks = _sess.lookupOptions('NETBANKING_BANK');
    if ((_selectedBankCode ?? '').isEmpty && banks.isNotEmpty) {
      _selectedBankCode = banks.first.code;
    }
    setState(() {});
    // Pre-mint an exact-amount Dynamic UPI QR immediately if prior steps are complete & self-funded
    final isLoan =
        (_localFundingOverride ?? '${a['funding_type'] ?? 'self_funded'}') ==
            'loan';
    if (!isLoan &&
        _method == 'upi' &&
        _paymentOrder == null &&
        _sess.isStep1Complete &&
        _sess.isStep2Complete &&
        _sess.isStep3Complete) {
      await _initiatePayment(launchModal: false);
    }
  }

  void _startPaymentStatusPolling() {
    _statusPollTimer?.cancel();
    final payId = '${_paymentOrder?['id'] ?? ''}'.trim();
    if (payId.isEmpty) return;
    _statusPollTimer = Timer.periodic(const Duration(seconds: 8), (_) async {
      if (!mounted ||
          _verifying ||
          _checkingStatus ||
          !PageVisibilityService.instance.isVisible) {
        return;
      }
      await _pollPaymentStatus(silent: true);
    });
  }

  Future<void> _pollPaymentStatus({bool silent = false}) async {
    final payId = '${_paymentOrder?['id'] ?? ''}'.trim();
    if (payId.isEmpty) return;
    if (!silent && mounted) setState(() => _checkingStatus = true);
    try {
      final res = await _sess.checkPaymentStatus(payId);
      if (!mounted) return;
      if (res['payment_status'] == 'successful') {
        _statusPollTimer?.cancel();
        showMasterToast(
            context, 'Payment confirmed! Partner account is now active.');
        context.go('/partner/onboarding/success');
      } else if (!silent) {
        showMasterToast(
          context,
          'Awaiting payment confirmation. Complete scan or enter UTR reference.',
        );
      }
    } catch (e) {
      if (!silent && mounted) {
        showMasterToast(context, e.toString(), isError: true);
      }
    } finally {
      if (!silent && mounted) setState(() => _checkingStatus = false);
    }
  }

  String _selectedBankName() {
    final code = (_selectedBankCode ?? '').trim();
    if (code.isEmpty) return '';
    for (final opt in _sess.lookupOptions('NETBANKING_BANK')) {
      if (opt.code == code) return opt.label;
    }
    return code;
  }

  Future<void> _initiatePayment({bool launchModal = true}) async {
    if (!_sess.isStep1Complete || !_sess.isStep2Complete || !_sess.isStep3Complete) {
      showMasterToast(
        context,
        'Complete all prior onboarding steps (OTP, KYC, Financial & Plan) before payment.',
        isError: true,
      );
      return;
    }
    if (_method == 'netbanking' && (_selectedBankCode ?? '').trim().isEmpty) {
      showMasterToast(
        context,
        'Please select your Net Banking bank before proceeding.',
        isError: true,
      );
      return;
    }
    if (_method == 'card' && _cardHolderCtrl.text.trim().length < 2) {
      showMasterToast(
        context,
        'Please enter the Cardholder Name to continue.',
        isError: true,
      );
      return;
    }
    setState(() => _initiating = true);
    try {
      final bankName = _selectedBankName();
      final res = await _sess.initiatePayment(
        _method,
        bankCode: _method == 'netbanking' ? _selectedBankCode : null,
        bankName: _method == 'netbanking' ? bankName : null,
        cardHolderName:
            _method == 'card' ? _cardHolderCtrl.text.trim() : null,
        cardNetworkHint: _method == 'card' ? _cardNetworkHint : null,
      );
      if (!mounted) return;
      final pay = (res['payment'] as Map?)?.cast<String, dynamic>();
      final keyId = res['razorpay_key_id']?.toString();
      final zohoSess = (res['zoho_session'] as Map?)?.cast<String, dynamic>();
      final dynQr = (res['dynamic_qr'] as Map?)?.cast<String, dynamic>();
      final paise = (res['amount_paise'] as num?)?.toInt() ?? 0;
      final prefill = (res['prefill'] as Map?)?.cast<String, dynamic>() ?? {};
      setState(() {
        _paymentOrder = pay;
        _zohoSession = zohoSess;
        _dynamicQr = dynQr;
        _virtualAccount =
            (res['virtual_account'] as Map?)?.cast<String, dynamic>();
        _upiVpa = res['upi_vpa']?.toString();
        _razorpayKeyId = keyId;
        _amountPaise = paise;
        _prefill = prefill;
      });
      _startPaymentStatusPolling();
      if (res['gateway_error'] != null) {
        showMasterToast(context, '${res['gateway_error']}', isError: true);
      }
      final gwName = '${pay?['gateway_name'] ?? ''}';
      final gwOrderId = '${pay?['gateway_order_id'] ?? ''}';
      if (launchModal &&
          _method != 'smart_collect' &&
          gwName == 'zoho_payments' &&
          zohoSess != null &&
          '${zohoSess['payments_session_id'] ?? ''}'.isNotEmpty) {
        await _openZohoModal(
          paymentId: '${pay?['id'] ?? ''}',
          zohoSession: zohoSess,
          prefill: prefill,
        );
      } else if (launchModal &&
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

  Future<void> _openZohoModal({
    required String paymentId,
    required Map<String, dynamic> zohoSession,
    required Map<String, dynamic> prefill,
  }) async {
    setState(() => _verifying = true);
    try {
      final sessionId = '${zohoSession['payments_session_id'] ?? ''}';
      final result = await openZohoPaymentsCheckout(
        accountId: '${zohoSession['account_id'] ?? ''}',
        apiKey: '${zohoSession['api_key'] ?? ''}',
        paymentsSessionId: sessionId,
        amount: '${zohoSession['amount'] ?? '0'}',
        currency: '${zohoSession['currency'] ?? 'INR'}',
        businessName: 'SHAMIIT — Shami Innovation & Technologies LLP',
        description:
            'EduSHAMIIT Partner Activation (${_sess.applicationCode ?? 'Partner'})',
        domain: '${zohoSession['domain'] ?? 'IN'}',
        isSandbox: zohoSession['is_sandbox'] == true,
        prefillName: prefill['name']?.toString(),
        prefillEmail: prefill['email']?.toString(),
        prefillContact: prefill['contact']?.toString(),
        preferredMethod: _method == 'smart_collect' ? null : _method,
      );
      if (!mounted) return;
      if (result['status'] == 'success') {
        final verified = await _sess.verifyPayment(
          paymentId: paymentId,
          gatewayProvider: 'ZOHO_PAYMENTS',
          paymentsSessionId:
              result['payments_session_id']?.toString() ?? sessionId,
          gatewayPaymentId: result['payment_id']?.toString(),
          gatewaySignature: result['signature']?.toString(),
        );
        if (!mounted) return;
        if (verified['payment_status'] == 'successful') {
          showMasterToast(
              context, 'Zoho payment verified! Partner account active.');
          context.go('/partner/onboarding/success');
          return;
        }
      } else {
        final err = result['error']?.toString() ?? 'Zoho checkout cancelled';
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
        preferredMethod: _method == 'smart_collect' ? null : _method,
        netbankingBank:
            _method == 'netbanking' ? _selectedBankCode : null,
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
    if (!_sess.isStep1Complete || !_sess.isStep2Complete || !_sess.isStep3Complete) {
      showMasterToast(
        context,
        'Complete all prior onboarding steps (OTP, KYC, Financial & Plan) before submitting loan application.',
        isError: true,
      );
      return;
    }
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

  Future<void> _applyStep4Coupon() async {
    final a = _sess.application;
    final pc = '${a['plan_code'] ?? ''}';
    if (pc.isEmpty) return;
    setState(() => _applyingCoupon = true);
    try {
      await _sess.selectPlan(
        pc,
        studentTierCode: a['student_tier_code']?.toString(),
        regionMarket: a['region_market']?.toString(),
        couponCode: _step4CouponCtrl.text.trim(),
      );
      if (!mounted) return;
      final coupApplied = '${_sess.application['coupon_code'] ?? ''}'.trim();
      if (_step4CouponCtrl.text.trim().isNotEmpty && coupApplied.isEmpty) {
        showMasterToast(context, 'Coupon code could not be applied.', isError: true);
      } else {
        showMasterToast(
          context,
          coupApplied.isNotEmpty
              ? 'Coupon $coupApplied applied! Recalculated total.'
              : 'Coupon removed.',
        );
      }
      setState(() {
        _paymentOrder = null;
        _dynamicQr = null;
      });
    } catch (e) {
      if (mounted) showMasterToast(context, e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _applyingCoupon = false);
    }
  }

  @override
  void dispose() {
    _statusPollTimer?.cancel();
    _cardHolderCtrl.dispose();
    _utrCtrl.dispose();
    _loanNotesCtrl.dispose();
    _step4CouponCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application;
    if (_cardHolderCtrl.text.trim().isEmpty) {
      final candidate =
          '${a['authorized_representative'] ?? a['full_name'] ?? a['legal_business_name'] ?? ''}'
              .trim();
      if (candidate.isNotEmpty) {
        _cardHolderCtrl.text = candidate;
      }
    }
    final isLoan =
        (_localFundingOverride ?? '${a['funding_type'] ?? 'self_funded'}') ==
            'loan';
    final currency = '${a['currency'] ?? 'INR'}'.toUpperCase();
    final actualAmt = (a['actual_amount'] as num?) ?? 0;
    final base = (a['base_amount'] as num?) ?? 0;
    final surcharge = (a['zone_surcharge'] as num?) ?? 0;
    final couponDisc = (a['coupon_discount_amount'] as num?) ?? (a['discount_amount'] as num?) ?? 0;
    final appliedCoupon = '${a['coupon_code'] ?? ''}'.trim();
    if (_step4CouponCtrl.text.isEmpty && appliedCoupon.isNotEmpty) {
      _step4CouponCtrl.text = appliedCoupon;
    }
    final tax = (a['tax_amount'] as num?) ?? 0;
    final total = (a['total_payable'] as num?) ?? 0;
    final taxPct = (a['pricing_snapshot'] is Map
        ? (a['pricing_snapshot']['tax_rate_pct'] as num?)
        : null) ??
        (currency == 'USD' ? 0 : 18);
    final studentTierLabel =
        '${a['student_tier_label'] ?? a['student_tier_code'] ?? 'Yearly License'}';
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
            _PriorStepsWarningBanner(sess: _sess, currentStep: 4),
            _stepSummaryStrip(a),
            const SizedBox(height: 12),

            // 2-Column Interactive Funding Switch Strip matching screenshot
            _responsiveRow([
              InkWell(
                onTap: () => _switchFundingType('self_funded'),
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    gradient: !isLoan
                        ? const LinearGradient(
                            colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
                          )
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
              ),
              InkWell(
                onTap: () => _switchFundingType('loan'),
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    gradient: isLoan
                        ? const LinearGradient(
                            colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
                          )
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
                            _responsiveRow([
                              _PayMethodTile(
                                label: 'UPI',
                                sub: 'GPay, PhonePe, etc.',
                                icon: Icons.qr_code_2_rounded,
                                selected: _method == 'upi',
                                onTap: () {
                                  _statusPollTimer?.cancel();
                                  setState(() {
                                    _method = 'upi';
                                    _paymentOrder = null;
                                    _dynamicQr = null;
                                    _virtualAccount = null;
                                  });
                                  _initiatePayment(launchModal: false);
                                },
                              ),
                              _PayMethodTile(
                                label: 'Credit / Debit Card',
                                sub: 'Visa, Mastercard, RuPay',
                                icon: Icons.credit_card_rounded,
                                selected: _method == 'card',
                                onTap: () {
                                  _statusPollTimer?.cancel();
                                  setState(() {
                                    _method = 'card';
                                    _paymentOrder = null;
                                    _dynamicQr = null;
                                    _virtualAccount = null;
                                  });
                                },
                              ),
                              _PayMethodTile(
                                label: 'Net Banking',
                                sub: 'All major banks',
                                icon: Icons.account_balance_rounded,
                                selected: _method == 'netbanking',
                                onTap: () {
                                  _statusPollTimer?.cancel();
                                  setState(() {
                                    _method = 'netbanking';
                                    _paymentOrder = null;
                                    _dynamicQr = null;
                                    _virtualAccount = null;
                                  });
                                },
                              ),
                            ], gap: 8, breakpoint: 360),
                            const SizedBox(height: 8),
                            _PayMethodTile(
                              label: 'RTGS / NEFT / IMPS Bank Transfer',
                              sub: 'Smart Collect Virtual Account (Lowest Bank Fee)',
                              icon: Icons.savings_outlined,
                              selected: _method == 'smart_collect',
                              onTap: () {
                                _statusPollTimer?.cancel();
                                setState(() {
                                  _method = 'smart_collect';
                                  _paymentOrder = null;
                                  _dynamicQr = null;
                                });
                              },
                            ),
                            const SizedBox(height: 14),

                            if (_method == 'upi') ...[
                              LayoutBuilder(
                                builder: (_, c2) {
                                  final exactStr =
                                      PartnerOnboardingSession.formatInr(total);
                                  final dynQrUrl =
                                      '${_dynamicQr?['image_url'] ?? _paymentOrder?['gateway_qr_image_url'] ?? ''}'
                                          .trim();
                                  final upiPayload =
                                      '${_dynamicQr?['upi_qr_data'] ?? _paymentOrder?['upi_qr_data'] ?? 'upi://pay?pa=$vpaDisplay&pn=EduSHAMIIT&am=${total.toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent(_sess.applicationCode ?? 'PARTNER')}'}';
                                  final qrBox = Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 136,
                                        height: 136,
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: _kRefViolet
                                                  .withValues(alpha: 0.35)),
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            if (dynQrUrl.isNotEmpty)
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                child: Image.network(
                                                  dynQrUrl,
                                                  width: 118,
                                                  height: 118,
                                                  fit: BoxFit.contain,
                                                  errorBuilder: (_, __, ___) =>
                                                      QrImageView(
                                                    data: upiPayload,
                                                    errorCorrectionLevel:
                                                        QrErrorCorrectLevel.H,
                                                    size: 116,
                                                  ),
                                                ),
                                              )
                                            else
                                              QrImageView(
                                                data: upiPayload,
                                                errorCorrectionLevel:
                                                    QrErrorCorrectLevel.H,
                                                size: 116,
                                              ),
                                            if (dynQrUrl.isEmpty)
                                              Container(
                                                width: 24,
                                                height: 24,
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                      color: _kRefSectionBorder),
                                                ),
                                                child: const _UpiEmblemIcon(),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFECFDF5),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                              color: const Color(0xFF10B981)),
                                        ),
                                        child: Text(
                                          'Exact: $exactStr',
                                          style: ShamiitPalette.sans(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: const Color(0xFF065F46),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                  final upiInfo = Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Scan & Pay Exact $exactStr (Dynamic UPI QR)',
                                        style: ShamiitPalette.sans(
                                            fontSize: 12.8,
                                            fontWeight: FontWeight.w800,
                                            color: _kRefInk),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Amount is dynamically locked to $exactStr in GPay, PhonePe & Paytm. Auto-detects payment confirmation.',
                                        style: ShamiitPalette.sans(
                                            fontSize: 11, color: _kRefMuted),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          if (_paymentOrder == null)
                                            _refOutlineButton(
                                              label: _initiating
                                                  ? 'Generating QR...'
                                                  : 'Generate Dynamic QR',
                                              onPressed: _initiating
                                                  ? null
                                                  : () => _initiatePayment(
                                                      launchModal: false),
                                            )
                                          else
                                            _refOutlineButton(
                                              label: _checkingStatus
                                                  ? 'Checking...'
                                                  : 'Check Payment Status',
                                              onPressed: _checkingStatus
                                                  ? null
                                                  : () => _pollPaymentStatus(
                                                      silent: false),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          const Expanded(
                                            child: Divider(
                                              height: 1,
                                              color: _kRefFieldBorder,
                                            ),
                                          ),
                                          Container(
                                            margin: const EdgeInsets.symmetric(
                                                horizontal: 8),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFECE7FF),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              'Or',
                                              style: ShamiitPalette.sans(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: _kRefVioletDeep,
                                              ),
                                            ),
                                          ),
                                          const Expanded(
                                            child: Divider(
                                              height: 1,
                                              color: _kRefFieldBorder,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 7),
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
                            ] else if (_method == 'card') ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: _kRefViolet.withValues(alpha: 0.3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.credit_card_rounded,
                                            size: 18, color: _kRefViolet),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Credit / Debit Card Checkout',
                                            style: ShamiitPalette.sans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: _kRefInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Enter your Cardholder Name and select Card Network. Clicking Pay opens the encrypted PCI-DSS Card Form directly to enter card number, expiry, CVV, and complete 3DS verification.',
                                      style: ShamiitPalette.sans(
                                          fontSize: 11.2, color: _kRefMuted),
                                    ),
                                    const SizedBox(height: 10),
                                    _labeledField(
                                      label: 'Name on Card',
                                      field: TextField(
                                        controller: _cardHolderCtrl,
                                        decoration: _refInputDeco(
                                          'Enter cardholder name as on card',
                                          prefixIcon: Icons.person_outline_rounded,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final net in const [
                                          'Visa / Mastercard',
                                          'RuPay',
                                          'Amex / International',
                                        ])
                                          ChoiceChip(
                                            label: Text(
                                              net,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            selected: _cardNetworkHint == net,
                                            onSelected: (_) => setState(
                                                () => _cardNetworkHint = net),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    _refPrimaryCta(
                                      leadingIcon: Icons.lock_outline_rounded,
                                      label:
                                          'Enter Card Details & Pay ${PartnerOnboardingSession.formatInr(total)} →',
                                      loading: _initiating || _verifying,
                                      onPressed: () =>
                                          _initiatePayment(launchModal: true),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_method == 'netbanking') ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: _kRefViolet.withValues(alpha: 0.3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.account_balance_rounded,
                                            size: 18, color: _kRefViolet),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Select Your Net Banking Bank',
                                            style: ShamiitPalette.sans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: _kRefInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    AppSearchableDropdownFormField<String>(
                                      isExpanded: true,
                                      value: _sess
                                              .lookupOptions('NETBANKING_BANK')
                                              .any((b) =>
                                                  b.code == _selectedBankCode)
                                          ? _selectedBankCode
                                          : null,
                                      initialValue: _sess
                                              .lookupOptions('NETBANKING_BANK')
                                              .any((b) =>
                                                  b.code == _selectedBankCode)
                                          ? _selectedBankCode
                                          : null,
                                      decoration: _refInputDeco(
                                        'Search & select your bank',
                                        prefixIcon:
                                            Icons.account_balance_outlined,
                                      ),
                                      items: _sess
                                          .lookupOptions('NETBANKING_BANK')
                                          .map((b) => b.code)
                                          .toList(),
                                      itemLabel: (code) {
                                        for (final b in _sess
                                            .lookupOptions('NETBANKING_BANK')) {
                                          if (b.code == code) return b.label;
                                        }
                                        return code;
                                      },
                                      onChanged: (v) =>
                                          setState(() => _selectedBankCode = v),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final b in _sess
                                            .lookupOptions('NETBANKING_BANK')
                                            .take(6))
                                          ChoiceChip(
                                            label: Text(
                                              b.label,
                                              style: const TextStyle(
                                                fontSize: 11.2,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            selected:
                                                _selectedBankCode == b.code,
                                            onSelected: (_) => setState(() =>
                                                _selectedBankCode = b.code),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    _refPrimaryCta(
                                      leadingIcon: Icons.account_balance_rounded,
                                      label:
                                          'Proceed to ${_selectedBankName().isNotEmpty ? _selectedBankName() : 'Bank'} (${PartnerOnboardingSession.formatInr(total)}) →',
                                      loading: _initiating || _verifying,
                                      onPressed: () =>
                                          _initiatePayment(launchModal: true),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_method == 'smart_collect' &&
                                _virtualAccount == null) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: _kRefViolet.withValues(alpha: 0.3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Dedicated Virtual Account (RTGS / NEFT / IMPS)',
                                      style: ShamiitPalette.sans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: _kRefInk),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Generate an exclusive Smart Collect Virtual Account locked for ${PartnerOnboardingSession.formatInr(total)} with automatic reconciliation and zero percentage TDR.',
                                      style: ShamiitPalette.sans(
                                          fontSize: 11.2, color: _kRefMuted),
                                    ),
                                    const SizedBox(height: 10),
                                    _refPrimaryCta(
                                      leadingIcon: Icons.savings_outlined,
                                      label: 'Generate Virtual Account Details →',
                                      loading: _initiating,
                                      onPressed: () =>
                                          _initiatePayment(launchModal: false),
                                    ),
                                  ],
                                ),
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
                                      'zoho_payments' &&
                                  _zohoSession != null &&
                                  '${_zohoSession?['payments_session_id'] ?? ''}'
                                      .isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _refPrimaryCta(
                                    label: 'Open Zoho Payments Modal →',
                                    loading: _verifying,
                                    onPressed: () => _openZohoModal(
                                      paymentId:
                                          '${_paymentOrder?['id'] ?? ''}',
                                      zohoSession: _zohoSession!,
                                      prefill: _prefill,
                                    ),
                                  ),
                                ),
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
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)]),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      selectedPlan['name']?.toString().trim().isNotEmpty ==
                              true
                          ? '${selectedPlan['name']}'
                          : _formatPlanTitle(planCode),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                      _PriceRow('Billing Cycle', 'Yearly Plan'),
                      if (studentTierLabel.trim().isNotEmpty && studentTierLabel != 'Yearly License')
                        _PriceRow('Users Capacity', studentTierLabel),
                      if (actualAmt > base)
                        _PriceRow(
                            'Actual Price',
                            PartnerOnboardingSession.formatMoney(actualAmt,
                                currency: currency)),
                      _PriceRow(
                          'Discounted Plan',
                          PartnerOnboardingSession.formatMoney(base,
                              currency: currency)),
                      if (surcharge > 0)
                        _PriceRow(
                            'Zone Surcharge',
                            PartnerOnboardingSession.formatMoney(surcharge,
                                currency: currency)),
                      if (couponDisc > 0)
                        _PriceRow(
                            'Coupon ($appliedCoupon)',
                            '-${PartnerOnboardingSession.formatMoney(couponDisc, currency: currency)}'),
                      _PriceRow(
                          'Tax / GST ($taxPct%)',
                          PartnerOnboardingSession.formatMoney(tax,
                              currency: currency)),
                      const Divider(height: 18),
                      _PriceRow(
                        isLoan ? 'Estimated Financing' : 'Total Payable (Yearly)',
                        PartnerOnboardingSession.formatMoney(total,
                            currency: currency),
                        bold: true,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _step4CouponCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: _refInputDeco(
                                'Coupon Code',
                                prefixIcon: Icons.local_offer_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _refOutlineButton(
                            label: _applyingCoupon ? '...' : 'Apply',
                            onPressed: _applyingCoupon ? () {} : _applyStep4Coupon,
                          ),
                        ],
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

            SizedBox(
              width: double.infinity,
              child: Wrap(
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
                      onPressed: () => _initiatePayment(launchModal: true),
                    ),
                ],
              ),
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ShamiitPalette.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: _kRefInk)),
                  Text(sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
    _sess.ensureLoaded(refreshApp: true).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application;
    final active = '${a['status']}' == 'ACTIVE';
    final partnerCode =
        '${a['partner_code'] ?? _sess.applicationCode ?? 'ESH-PART-2026'}';
    final planDisplay = _formatPlanTitle(
      a['plan_code']?.toString().isNotEmpty == true
          ? a['plan_code'].toString()
          : 'edushamiit_premium',
    );
    final activationDateDisplay = _formatHumanDate(
      a['activated_at'] ?? DateTime.now().toIso8601String(),
    );

    return PartnerOnboardingShell(
      currentStep: 5,
      completedSteps: 4,
      child: _whiteWizardCard(
        child: Column(
          children: [
            // Sculptural 3D emerald/amber sphere medallion + bevelled luminous pedestal + confetti
            SizedBox(
              width: 360,
              height: 118,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  if (active)
                    Positioned.fill(
                      child: CustomPaint(painter: _ConfettiPainter()),
                    ),
                  // 3D Cylindrical Glowing Pedestal Disc
                  Positioned(
                    bottom: 4,
                    child: Container(
                      width: 124,
                      height: 24,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            const Color(0xFF67E8F9).withValues(alpha: 0.55),
                            const Color(0xFF7C3AED).withValues(alpha: 0.35),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0xFFA5F3FC).withValues(alpha: 0.7),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF22D3EE)
                                .withValues(alpha: 0.32),
                            blurRadius: 20,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 3D Spherical Glossy Medallion
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.32, -0.36),
                        radius: 0.92,
                        colors: active
                            ? const [
                                Color(0xFF6EE7B7),
                                Color(0xFF10B981),
                                Color(0xFF047857),
                              ]
                            : const [
                                Color(0xFFFDE68A),
                                Color(0xFFF59E0B),
                                Color(0xFFB45309),
                              ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.65),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (active
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B))
                              .withValues(alpha: 0.5),
                          blurRadius: 24,
                          spreadRadius: 2,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Icon(
                      active
                          ? Icons.check_rounded
                          : Icons.hourglass_top_rounded,
                      size: 40,
                      color: Colors.white,
                      shadows: const [
                        Shadow(
                          color: Color(0x40000000),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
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
                Row(
                  children: [
                    const Icon(Icons.layers_outlined,
                        size: 17, color: _kRefViolet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Plan',
                              style: ShamiitPalette.sans(
                                  fontSize: 11, color: _kRefMuted)),
                          Text(planDisplay,
                              style: ShamiitPalette.sans(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                  color: _kRefInk)),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.track_changes_rounded,
                        size: 17, color: _kRefViolet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Territory',
                              style: ShamiitPalette.sans(
                                  fontSize: 11, color: _kRefMuted)),
                          Text(
                              '${a['zone_summary'] ?? ''}'.trim().isNotEmpty
                                  ? '${a['zone_summary']}'
                                  : 'Open National',
                              style: ShamiitPalette.sans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _kRefInk)),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined,
                        size: 17, color: _kRefViolet),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Activation Date',
                              style: ShamiitPalette.sans(
                                  fontSize: 11, color: _kRefMuted)),
                          Text(activationDateDisplay,
                              style: ShamiitPalette.sans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _kRefInk)),
                        ],
                      ),
                    ),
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
                active
                    ? "You're all set! Your dedicated Partner Portal subdomain has been provisioned — check your email to set your password and sign in on your own portal."
                    : 'While gateway verification completes, you can track progress, explore training materials, or contact partner support.',
                style: ShamiitPalette.sans(fontSize: 12, color: _kRefMuted),
              ),
            ),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final dom = '${a['primary_domain'] ?? ''}'.trim();
              final rawPortalUrl = '${a['portal_login_url'] ?? ''}'.trim();
              final portalUrl = rawPortalUrl.isNotEmpty
                  ? rawPortalUrl
                  : (dom.isNotEmpty ? 'https://$dom/login' : '');
              Future<void> openPartnerPortal() async {
                if (portalUrl.isNotEmpty) {
                  await launchUrl(
                    Uri.parse(portalUrl),
                    mode: LaunchMode.externalApplication,
                  );
                } else {
                  context.go('/activate-partner');
                }
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (active && portalUrl.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.public_rounded,
                              color: Color(0xFF047857), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Your Dedicated Partner Portal URL',
                                  style: ShamiitPalette.sans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF065F46),
                                  ),
                                ),
                                Text(
                                  portalUrl,
                                  style: ShamiitPalette.sans(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: _kRefInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy URL',
                            icon: const Icon(Icons.copy_rounded,
                                size: 17, color: Color(0xFF047857)),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: portalUrl));
                              showMasterToast(context, 'Partner portal URL copied.');
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  _responsiveRow([
                    _SuccessNextCard(
                      icon: Icons.laptop_mac_rounded,
                      title: 'Access Partner Portal',
                      sub: portalUrl.isNotEmpty
                          ? 'Sign in at your dedicated domain ($dom).'
                          : 'Set your password & activate your dedicated partner portal domain.',
                      ctaLabel: portalUrl.isNotEmpty
                          ? 'Open Partner Portal →'
                          : 'Activate Portal →',
                      primary: true,
                      onTap: openPartnerPortal,
                    ),
                    _SuccessNextCard(
                      icon: Icons.school_outlined,
                      title: 'Complete Activation',
                      sub: 'Verify your invitation token and configure your password.',
                      ctaLabel: 'Set Password →',
                      onTap: () => context.go('/activate-partner'),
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
                        ? (portalUrl.isNotEmpty
                            ? 'Open Partner Portal →'
                            : 'Activate Partner Account →')
                        : 'Track Application Status →',
                    onPressed: active
                        ? openPartnerPortal
                        : () => context.go(
                            '/partner/application/track?ref=${Uri.encodeComponent(_sess.applicationCode ?? '')}'),
                  ),
                ],
              );
            }),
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
  Map<String, dynamic> _trackedApp = {};

  @override
  void initState() {
    super.initState();
    _hydrateLoanView();
  }

  Future<void> _hydrateLoanView() async {
    await _sess.ensureLoaded(refreshApp: true);
    final ref = widget.loanRef?.trim().isNotEmpty == true
        ? widget.loanRef!.trim()
        : (_sess.loanReference ?? _sess.applicationCode ?? '');
    if (_sess.application.isEmpty && ref.isNotEmpty) {
      try {
        final tracked = await _sess.fetchTrackingStatus(ref);
        final app = tracked['application'];
        if (app is Map) {
          _trackedApp = Map<String, dynamic>.from(app);
        }
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final a = _sess.application.isNotEmpty ? _sess.application : _trackedApp;
    final ref = widget.loanRef?.isNotEmpty == true
        ? widget.loanRef!
        : (_sess.loanReference ?? _sess.applicationCode ?? 'LOAN-ESH');
    final submittedDisplay = _formatHumanDateTime(
      a['submitted_at'] ?? a['updated_at'] ?? a['created_at'],
    );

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
                      SizedBox(
                        width: 66,
                        height: 66,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Soft backlit radial cyan-violet glow
                            Container(
                              width: 62,
                              height: 62,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: RadialGradient(
                                  colors: [
                                    const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.42),
                                    const Color(0xFF8B5CF6)
                                        .withValues(alpha: 0.22),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                            // 3D Frosted Glass Document Card
                            Container(
                              width: 44,
                              height: 50,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFFE0F2FE),
                                    Color(0xFFDDD6FE),
                                    Color(0xFFC4B5FD),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  width: 1.4,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF6366F1)
                                        .withValues(alpha: 0.28),
                                    blurRadius: 14,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                      height: 3.5,
                                      width: 24,
                                      decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.85),
                                          borderRadius:
                                              BorderRadius.circular(3))),
                                  const SizedBox(height: 5),
                                  Container(
                                      height: 3.5,
                                      width: 18,
                                      decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.7),
                                          borderRadius:
                                              BorderRadius.circular(3))),
                                  const SizedBox(height: 5),
                                  Container(
                                      height: 3.5,
                                      width: 14,
                                      decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.6),
                                          borderRadius:
                                              BorderRadius.circular(3))),
                                ],
                              ),
                            ),
                            // 3D Glossy Emerald Check Sphere
                            Positioned(
                              right: 2,
                              bottom: 2,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const RadialGradient(
                                    center: Alignment(-0.3, -0.3),
                                    colors: [
                                      Color(0xFF6EE7B7),
                                      Color(0xFF10B981),
                                      Color(0xFF047857),
                                    ],
                                  ),
                                  border: Border.all(
                                      color: Colors.white, width: 1.6),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF10B981)
                                          .withValues(alpha: 0.45),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.check_rounded,
                                    size: 13, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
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
                      badge: submittedDisplay,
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

            SizedBox(
              width: double.infinity,
              child: Wrap(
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
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? _kRefViolet : Colors.white,
                    border: Border.all(
                      color: active ? _kRefViolet : _kRefFieldBorder,
                      width: 1.5,
                    ),
                  ),
                  child: active
                      ? const Icon(Icons.check_rounded,
                          size: 14, color: Colors.white)
                      : null,
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: active ? _kRefViolet : const Color(0xFFE2DCF7),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: ShamiitPalette.sans(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                          color: _kRefInk)),
                  Text(sub,
                      style:
                          ShamiitPalette.sans(fontSize: 11, color: _kRefMuted)),
                ],
              ),
            ),
          ),
          if (badge != null && badge!.isNotEmpty)
            Align(
              alignment: Alignment.topRight,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFD1FAE5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.calendar_today_outlined,
                        size: 11, color: Color(0xFF047857)),
                    const SizedBox(width: 5),
                    Text(
                      badge!,
                      style: ShamiitPalette.sans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF047857),
                      ),
                    ),
                  ],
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

class _IndiaFlagIcon extends StatelessWidget {
  const _IndiaFlagIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 13,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2.5),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 0.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(child: Container(color: const Color(0xFFFF9933))),
          Expanded(
            child: Container(
              color: Colors.white,
              alignment: Alignment.center,
              child: Container(
                width: 3.5,
                height: 3.5,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF000080),
                ),
              ),
            ),
          ),
          Expanded(child: Container(color: const Color(0xFF138808))),
        ],
      ),
    );
  }
}

class _StackedCoinsIcon extends StatelessWidget {
  final double size;
  const _StackedCoinsIcon({this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _StackedCoinsPainter(),
    );
  }
}

class _StackedCoinsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = _kRefViolet
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final w = size.width;
    final h = size.height;
    canvas.drawOval(Rect.fromLTWH(w * 0.14, h * 0.15, w * 0.56, h * 0.24), p);
    canvas.drawArc(
      Rect.fromLTWH(w * 0.14, h * 0.36, w * 0.56, h * 0.24),
      0,
      3.14159,
      false,
      p,
    );
    canvas.drawArc(
      Rect.fromLTWH(w * 0.14, h * 0.56, w * 0.56, h * 0.24),
      0,
      3.14159,
      false,
      p,
    );
    canvas.drawOval(Rect.fromLTWH(w * 0.44, h * 0.48, w * 0.42, h * 0.18), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _UpiEmblemIcon extends StatelessWidget {
  const _UpiEmblemIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(16, 16),
      painter: _UpiEmblemPainter(),
    );
  }
}

class _UpiEmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path1 = Path()
      ..moveTo(size.width * 0.28, size.height * 0.18)
      ..lineTo(size.width * 0.68, size.height * 0.50)
      ..lineTo(size.width * 0.28, size.height * 0.82)
      ..close();
    canvas.drawPath(
      path1,
      Paint()..color = const Color(0xFFEA580C),
    );
    final path2 = Path()
      ..moveTo(size.width * 0.48, size.height * 0.24)
      ..lineTo(size.width * 0.84, size.height * 0.50)
      ..lineTo(size.width * 0.48, size.height * 0.76)
      ..close();
    canvas.drawPath(
      path2,
      Paint()..color = const Color(0xFF16A34A),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final items = <({Offset pos, Color color, double w, double h, double rot})>[
      (pos: const Offset(36, 26), color: const Color(0xFFF59E0B), w: 12, h: 4.5, rot: -0.5),
      (pos: const Offset(62, 68), color: const Color(0xFFEC4899), w: 10, h: 4.5, rot: 0.7),
      (pos: const Offset(104, 18), color: const Color(0xFF8B5CF6), w: 14, h: 5, rot: -0.35),
      (pos: const Offset(256, 20), color: const Color(0xFF06B6D4), w: 14, h: 5, rot: 0.4),
      (pos: const Offset(306, 62), color: const Color(0xFFF97316), w: 11, h: 4.5, rot: -0.6),
      (pos: const Offset(328, 28), color: const Color(0xFFA855F7), w: 9, h: 4.5, rot: 0.3),
    ];
    for (final item in items) {
      canvas.save();
      canvas.translate(item.pos.dx, item.pos.dy);
      canvas.rotate(item.rot);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: item.w, height: item.h),
          const Radius.circular(3),
        ),
        Paint()..color = item.color.withValues(alpha: 0.85),
      );
      canvas.restore();
    }
    const dots = <({Offset pos, Color color, double r})>[
      (pos: Offset(48, 52), color: Color(0xFFEF4444), r: 3.2),
      (pos: Offset(90, 44), color: Color(0xFF22D3EE), r: 2.8),
      (pos: Offset(270, 48), color: Color(0xFFF59E0B), r: 3.0),
      (pos: Offset(316, 44), color: Color(0xFF10B981), r: 3.2),
    ];
    for (final d in dots) {
      canvas.drawCircle(d.pos, d.r, Paint()..color = d.color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

String _formatPlanTitle(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return 'Select Plan';
  final stripped =
      clean.toLowerCase().replaceAll('edushamiit_', '').replaceAll('_', ' ').trim();
  if (stripped.isEmpty) return 'Partner Plan';
  final titled = stripped
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
  return titled.toLowerCase().endsWith('plan') ? titled : '$titled Plan';
}

String _formatHumanDate(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (dt == null) return '19 Dec 2026';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
}

String _formatHumanDateTime(dynamic raw) {
  final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (dt == null) return '';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final amPm = dt.hour >= 12 ? 'PM' : 'AM';
  return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}, ${h12.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} $amPm';
}

class _WizardResumeDraftDialog extends StatefulWidget {
  const _WizardResumeDraftDialog();

  @override
  State<_WizardResumeDraftDialog> createState() =>
      _WizardResumeDraftDialogState();
}

class _WizardResumeDraftDialogState extends State<_WizardResumeDraftDialog> {
  final _codeCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  bool _stepTwoOtp = false;
  bool _busy = false;
  String? _maskedTarget;
  String? _errMsg;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final code = _codeCtrl.text.trim();
    if (code.length < 4) {
      setState(
        () => _errMsg = 'Enter your Application ID (e.g. ESH-2026-...)',
      );
      return;
    }
    setState(() {
      _busy = true;
      _errMsg = null;
    });
    try {
      final res = await PartnerOnboardingSession.instance.sendResumeOtp(code);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stepTwoOtp = true;
        _maskedTarget =
            (res['masked_email'] ?? 'your registered email').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errMsg = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyAndHydrate() async {
    if (_otpCtrl.text.trim().length < 6) {
      setState(() => _errMsg = 'Enter the 6-digit Email OTP');
      return;
    }
    setState(() {
      _busy = true;
      _errMsg = null;
    });
    try {
      await PartnerOnboardingSession.instance.verifyResumeOtp(
        lookupRef: _codeCtrl.text.trim(),
        otpCode: _otpCtrl.text.trim(),
      );
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errMsg = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Resume Saved Onboarding Draft',
        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _codeCtrl,
              enabled: !_stepTwoOtp,
              decoration: _refInputDeco(
                'e.g. ESH-2026-939E45',
                prefixIcon: Icons.badge_outlined,
              ),
            ),
            if (_stepTwoOtp) ...[
              const SizedBox(height: 10),
              Text(
                'Enter the 6-digit code sent to ${_maskedTarget ?? "your email"}.',
                style: const TextStyle(fontSize: 12.2, color: _kRefMuted),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: _refInputDeco(
                  '6-digit Resume OTP',
                  prefixIcon: Icons.pin_outlined,
                ).copyWith(counterText: ''),
              ),
            ],
            if (_errMsg != null) ...[
              const SizedBox(height: 8),
              Text(
                _errMsg!,
                style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : (_stepTwoOtp ? _verifyAndHydrate : _sendOtp),
          style: FilledButton.styleFrom(
            backgroundColor: _kRefViolet,
            foregroundColor: Colors.white,
          ),
          child: Text(
            _busy
                ? 'Please wait...'
                : (_stepTwoOtp ? 'Verify & Resume' : 'Send Email OTP'),
          ),
        ),
      ],
    );
  }
}
