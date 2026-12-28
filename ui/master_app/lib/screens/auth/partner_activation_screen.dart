import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:url_launcher/url_launcher.dart';

import '../public/widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_auth_shell.dart';

class PartnerActivationScreen extends StatefulWidget {
  final String? initialToken;
  const PartnerActivationScreen({super.key, this.initialToken});

  @override
  State<PartnerActivationScreen> createState() =>
      _PartnerActivationScreenState();
}

class _PartnerActivationScreenState extends State<PartnerActivationScreen> {
  final _tokenFormKey = GlobalKey<FormState>();
  final _setupFormKey = GlobalKey<FormState>();

  final _tokenCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _domainCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  int _step = 1; // 1 = Verify Token, 2 = Set Password & Review, 3 = Activate Account / Done
  bool _loading = false;
  bool _obscurePw = true;
  bool _obscureConfirm = true;
  String? _errorMsg;
  String? _infoMsg;

  Map<String, dynamic>? _invite;
  Map<String, dynamic>? _activatedResult;

  @override
  void initState() {
    super.initState();
    if (widget.initialToken != null && widget.initialToken!.trim().isNotEmpty) {
      _tokenCtrl.text = widget.initialToken!.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookupToken());
    }
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _domainCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupToken() async {
    if (_loading) return;
    if (!(_tokenFormKey.currentState?.validate() ?? true)) return;
    final tok = _tokenCtrl.text.trim();
    if (tok.isEmpty) {
      setState(() => _errorMsg = 'Please enter your partner activation token.');
      return;
    }
    setState(() {
      _loading = true;
      _errorMsg = null;
      _infoMsg = null;
    });
    try {
      final res = await MasterApiService()
          .get('/api/auth/activate-partner/${Uri.encodeComponent(tok)}');
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _invite = d;
        _nameCtrl.text = '${d['full_name'] ?? ''}'.trim();
        _phoneCtrl.text = '${d['phone'] ?? ''}'.trim();
        _domainCtrl.text = '${d['primary_domain'] ?? ''}'.trim();
        _step = 2;
        _loading = false;
      });
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg =
            'Unable to verify this invitation token. Please check the code or click Resend Token.';
      });
    }
  }

  Future<void> _completeActivation() async {
    if (_loading) return;
    if (!(_setupFormKey.currentState?.validate() ?? false)) return;
    setState(() {
      _loading = true;
      _errorMsg = null;
      _infoMsg = null;
    });
    try {
      final res = await MasterApiService().post('/api/auth/activate-partner', {
        'token': _tokenCtrl.text.trim(),
        'owner_name': _nameCtrl.text.trim(),
        'owner_phone': _phoneCtrl.text.trim(),
        'primary_domain': _domainCtrl.text.trim(),
        'password': _passwordCtrl.text.trim(),
      });
      final d = Map<String, dynamic>.from(res['data'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _activatedResult = d;
        _step = 3;
        _loading = false;
      });
    } on MasterApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg = 'Activation failed. Please verify your details and retry.';
      });
    }
  }

  Future<void> _openResendDialog() async {
    final emailCtrl = TextEditingController(
      text: '${_invite?['email'] ?? ''}'.trim(),
    );
    bool sending = false;
    String? dlgError;

    await showDialog<void>(
      context: context,
      builder: (dlg) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF101735),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: ShamiitPalette.violet.withValues(alpha: 0.45)),
          ),
          title: Text(
            'Resend Activation Token',
            style: ShamiitPalette.serif(fontSize: 22, color: Colors.white),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter the registered partner email address used during onboarding to receive a fresh 72-hour activation token.',
                  style: ShamiitPalette.sans(
                    fontSize: 13,
                    color: const Color(0xFFCBD5E1),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
                  decoration: shamiitAuthInputDecoration(
                    hint: 'partner@company.com',
                    prefixIcon: Icons.mail_outline_rounded,
                  ),
                ),
                if (dlgError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dlgError!,
                    style: ShamiitPalette.sans(
                      fontSize: 12,
                      color: const Color(0xFFFCA5A5),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(dlg),
              child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
            ),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final em = emailCtrl.text.trim();
                      final tok = _tokenCtrl.text.trim();
                      if (em.isEmpty && tok.isEmpty) {
                        setD(() => dlgError = 'Enter your registered email.');
                        return;
                      }
                      setD(() {
                        sending = true;
                        dlgError = null;
                      });
                      try {
                        final r = await MasterApiService().post(
                          '/api/auth/activate-partner/resend',
                          {'email': em, 'token': tok},
                        );
                        if (!mounted) return;
                        Navigator.of(context).pop();
                        setState(() {
                          _infoMsg =
                              '${r['message'] ?? 'If a pending invitation exists, a fresh activation token has been sent.'}';
                          _errorMsg = null;
                        });
                      } on MasterApiException catch (e) {
                        setD(() {
                          sending = false;
                          dlgError = e.message;
                        });
                      } catch (_) {
                        setD(() {
                          sending = false;
                          dlgError = 'Unable to resend token right now.';
                        });
                      }
                    },
              style: FilledButton.styleFrom(
                backgroundColor: ShamiitPalette.violet,
              ),
              child: Text(sending ? 'Sending...' : 'Send Fresh Token'),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShamiitAuthShell(
      topActionLabel: 'Back to Login',
      onTopAction: () => context.go('/login'),
      badgeLabel: 'Activate Partner Access',
      badgeIcon: Icons.groups_outlined,
      heroLine1: 'Verify Token &',
      heroHighlight: 'Activate Partner',
      heroSubtitle:
          'Enter the activation token shared by SHAMIIT to verify your invitation and activate your partner account.',
      visualKind: ShamiitAuthVisualKind.activationShield,
      pillars: const [
        ShamiitAuthPillar(
          icon: Icons.bolt_rounded,
          title: 'Quick Activation',
          subtitle: 'Get started in minutes',
        ),
        ShamiitAuthPillar(
          icon: Icons.verified_user_outlined,
          title: 'Secure Verification',
          subtitle: 'Token-based, invitation only',
        ),
        ShamiitAuthPillar(
          icon: Icons.layers_outlined,
          title: 'Partner Access',
          subtitle: 'Manage your partnership with SHAMIIT',
        ),
      ],
      cardSubtitle: 'Partner Activation',
      cardChild: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StepProgressBar(currentStep: _step),
          const SizedBox(height: 20),

          if (_errorMsg != null && _errorMsg!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFFCA5A5).withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                _errorMsg!,
                style: ShamiitPalette.sans(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFFECACA),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          if (_infoMsg != null && _infoMsg!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF34D399).withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                _infoMsg!,
                style: ShamiitPalette.sans(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFA7F3D0),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          if (_step == 1) _buildStep1VerifyToken(),
          if (_step == 2) _buildStep2SetupPassword(),
          if (_step == 3) _buildStep3Activated(),
        ],
      ),
    );
  }

  Widget _buildStep1VerifyToken() {
    return Form(
      key: _tokenFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Verify Your ',
                  style: ShamiitPalette.serif(fontSize: 26, color: Colors.white),
                ),
                GradientText(
                  'Token',
                  gradient: ShamiitPalette.textLightGradient,
                  style: ShamiitPalette.serif(fontSize: 26),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Enter the partner activation token (invitation code) sent to your registered email to continue.',
            textAlign: TextAlign.center,
            style: ShamiitPalette.sans(
              fontSize: 12.8,
              color: const Color(0xFFCBD5E1),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          TextFormField(
            controller: _tokenCtrl,
            style: ShamiitPalette.sans(fontSize: 13.8, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Enter activation token',
              prefixIcon: Icons.vpn_key_outlined,
            ),
            validator: (v) => (v == null || v.trim().length < 6)
                ? 'Enter a valid activation token'
                : null,
            onFieldSubmitted: (_) => _lookupToken(),
          ),
          const SizedBox(height: 16),
          ShamiitAuthPrimaryButton(
            loading: _loading,
            label: 'Verify Token & Continue',
            onPressed: _loading ? null : _lookupToken,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Need Help?',
                  style: ShamiitPalette.sans(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0A0F28).withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 270),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.mail_outline_rounded,
                        size: 18,
                        color: Color(0xFFC4B5FD),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Didn\'t receive the token?',
                              style: ShamiitPalette.sans(
                                fontSize: 12.8,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Check your email (including spam) or request a fresh invitation token.',
                              style: ShamiitPalette.sans(
                                fontSize: 11.4,
                                color: Colors.white60,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _openResendDialog,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: ShamiitPalette.purple.withValues(alpha: 0.5),
                    ),
                    backgroundColor:
                        ShamiitPalette.violet.withValues(alpha: 0.15),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: Text(
                    'Resend Token',
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2SetupPassword() {
    final companyName = '${_invite?['company_name'] ?? 'Partner Organization'}';
    final partnerCode = '${_invite?['partner_code'] ?? ''}';
    final email = '${_invite?['email'] ?? ''}';
    final planCode = '${_invite?['plan_code'] ?? ''}';

    return Form(
      key: _setupFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ShamiitPalette.violet.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: ShamiitPalette.purple.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_rounded,
                  color: Color(0xFF34D399),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        partnerCode.isNotEmpty
                            ? '$companyName ($partnerCode)'
                            : companyName,
                        style: ShamiitPalette.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '$email • Plan: ${planCode.isNotEmpty ? planCode : 'Standard'}',
                        style: ShamiitPalette.sans(
                          fontSize: 12,
                          color: const Color(0xFFCBD5E1),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _loading ? null : () => setState(() => _step = 1),
                  child: Text(
                    'Change',
                    style: ShamiitPalette.sans(
                      fontSize: 12,
                      color: const Color(0xFFA5B4FC),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Set Password & Activate Account',
            style: ShamiitPalette.sans(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _nameCtrl,
            style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Partner Owner Full Name *',
              prefixIcon: Icons.person_outline_rounded,
            ),
            validator: (v) =>
                (v == null || v.trim().length < 2) ? 'Owner name required' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Phone Number',
              prefixIcon: Icons.phone_outlined,
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _domainCtrl,
            style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Primary Partner Domain (e.g. partners.acme.com)',
              prefixIcon: Icons.language_rounded,
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _passwordCtrl,
            obscureText: _obscurePw,
            style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Create Password (min 8 characters) *',
              prefixIcon: Icons.lock_outline_rounded,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePw
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: Colors.white60,
                ),
                onPressed: () => setState(() => _obscurePw = !_obscurePw),
              ),
            ),
            validator: (v) => (v == null || v.trim().length < 8)
                ? 'Password must be at least 8 characters'
                : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _confirmCtrl,
            obscureText: _obscureConfirm,
            style: ShamiitPalette.sans(fontSize: 13.5, color: Colors.white),
            decoration: shamiitAuthInputDecoration(
              hint: 'Confirm Password *',
              prefixIcon: Icons.lock_reset_rounded,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureConfirm
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: Colors.white60,
                ),
                onPressed: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
            validator: (v) => (v != _passwordCtrl.text)
                ? 'Passwords do not match'
                : null,
          ),
          const SizedBox(height: 18),
          ShamiitAuthPrimaryButton(
            loading: _loading,
            label: 'Complete Activation & Set Password',
            onPressed: _loading ? null : _completeActivation,
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Activated() {
    final comp =
        '${_activatedResult?['company_name'] ?? _invite?['company_name'] ?? 'Partner'}';
    final email = '${_activatedResult?['email'] ?? _invite?['email'] ?? ''}';
    final dom =
        '${_activatedResult?['primary_domain'] ?? _domainCtrl.text.trim()}'.trim();
    final rawPortal = '${_activatedResult?['portal_login_url'] ?? ''}'.trim();
    final portalUrl =
        rawPortal.isNotEmpty ? rawPortal : (dom.isNotEmpty ? 'https://$dom/login' : '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF34D399).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF34D399),
                size: 46,
              ),
              const SizedBox(height: 10),
              Text(
                'Partner Account Activated!',
                style: ShamiitPalette.serif(fontSize: 24, color: Colors.white),
              ),
              const SizedBox(height: 6),
              Text(
                '$comp is now active and credentials are provisioned for $email.',
                textAlign: TextAlign.center,
                style: ShamiitPalette.sans(
                  fontSize: 13.2,
                  color: const Color(0xFFD1FAE5),
                  height: 1.5,
                ),
              ),
              if (portalUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.public_rounded,
                          size: 16, color: Color(0xFF6EE7B7)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          portalUrl,
                          overflow: TextOverflow.ellipsis,
                          style: ShamiitPalette.sans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy Partner Portal URL',
                        icon: const Icon(Icons.copy_rounded,
                            size: 16, color: Colors.white70),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: portalUrl));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Partner portal URL copied'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (portalUrl.isNotEmpty)
          ShamiitAuthPrimaryButton(
            label: 'Sign In on Your Partner Portal →',
            onPressed: () => launchUrl(
              Uri.parse(portalUrl),
              mode: LaunchMode.externalApplication,
            ),
          )
        else
          ShamiitAuthPrimaryButton(
            label: 'Return to Website',
            onPressed: () => context.go('/'),
          ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => context.go('/'),
          child: Text(
            'Return to shamiit.com',
            style: ShamiitPalette.sans(
              fontSize: 13,
              color: Colors.white70,
            ),
          ),
        ),
      ],
    );
  }
}

class _StepProgressBar extends StatelessWidget {
  final int currentStep; // 1, 2, or 3
  const _StepProgressBar({required this.currentStep});

  @override
  Widget build(BuildContext context) {
    Widget node(int num, String label) {
      final active = currentStep == num;
      final done = currentStep > num;
      return Expanded(
        flex: 3,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: active || done
                    ? const LinearGradient(
                        colors: [Color(0xFF853BFF), Color(0xFF6366F1)],
                      )
                    : null,
                color: (active || done) ? null : const Color(0xFF101738),
                border: Border.all(
                  color: active || done
                      ? const Color(0xFFA855F7)
                      : Colors.white.withValues(alpha: 0.25),
                  width: 1.4,
                ),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: ShamiitPalette.violet.withValues(alpha: 0.45),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              child: done
                  ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                  : Text(
                      '$num',
                      style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ShamiitPalette.sans(
                fontSize: 11.4,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active || done ? Colors.white : Colors.white60,
              ),
            ),
          ],
        ),
      );
    }

    Widget line(bool filled) {
      return Expanded(
        flex: 1,
        child: Container(
          height: 1.5,
          margin: const EdgeInsets.only(bottom: 20, left: 4, right: 4),
          decoration: BoxDecoration(
            gradient: filled
                ? const LinearGradient(
                    colors: [Color(0xFF853BFF), Color(0xFF19D5F2)],
                  )
                : null,
            color: filled ? null : Colors.white.withValues(alpha: 0.2),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          node(1, 'Verify Token'),
          line(currentStep >= 2),
          node(2, 'Set Password'),
          line(currentStep >= 3),
          node(3, 'Activate Account'),
        ],
      ),
    );
  }
}
