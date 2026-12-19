import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/shamiit_core.dart';

import '../../screens/auth/widgets/shamiit_auth_shell.dart';
import '../../screens/public/widgets/shamiit_design_tokens.dart';
import '../platform_providers.dart';

class PlatformLoginScreen extends ConsumerStatefulWidget {
  const PlatformLoginScreen({super.key});

  @override
  ConsumerState<PlatformLoginScreen> createState() =>
      _PlatformLoginScreenState();
}

class _PlatformLoginScreenState extends ConsumerState<PlatformLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  bool _obscure = true;
  int _activeTab = 0; // 0: Password, 1: Email OTP
  bool _sendingOtp = false;
  String? _otpError;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pAuth = ref.read(platformAuthProvider);
    if (pAuth.mfaRequired) {
      if (_totpCtrl.text.trim().length < 6) {
        showPlatformToast(
          context,
          'Enter a valid 6-digit authenticator code or backup code',
          isError: true,
        );
        return;
      }
      final ok = await ref
          .read(platformAuthProvider.notifier)
          .verifyMfa(_totpCtrl.text.trim());
      if (ok && mounted) context.go('/platform/dashboard');
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    if (_activeTab == 1) {
      await _sendLoginOtp();
      return;
    }
    final ok = await ref.read(platformAuthProvider.notifier).login(
          _emailCtrl.text.trim(),
          _passCtrl.text,
        );
    if (ok && mounted) {
      context.go('/platform/dashboard');
    }
  }

  Future<void> _sendLoginOtp() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _sendingOtp = true;
      _otpError = null;
    });
    final email = _emailCtrl.text.trim();
    final err =
        await ref.read(platformAuthProvider.notifier).sendLoginOtp(email);
    if (!mounted) return;
    setState(() => _sendingOtp = false);
    if (err == null) {
      showPlatformToast(context, 'Verification OTP sent to your email.');
      context.go('/platform/otp-verification', extra: {
        'email': email,
        'isLogin': true,
      });
    } else {
      setState(() => _otpError = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pAuth = ref.watch(platformAuthProvider);
    final errMsg = _activeTab == 1 ? _otpError : pAuth.error;

    return ShamiitAuthShell(
      topActionLabel: 'Back to Website',
      onTopAction: () => context.go('/'),
      badgeLabel: 'SHAMIIT Corporate Control Plane',
      badgeIcon: Icons.hub_rounded,
      heroLine1: 'Company',
      heroHighlight: 'Console',
      heroSubtitle: pAuth.mfaRequired
          ? 'Enter the 6-digit TOTP verification code from your authenticator app.'
          : 'Executive control plane for SHAMIIT company leadership, operations teams, and B2B Partner licensing.',
      visualKind: ShamiitAuthVisualKind.loginLaptop,
      pillars: const [
        ShamiitAuthPillar(
          icon: Icons.verified_user_outlined,
          title: 'Zero-Trust Auth',
          subtitle: 'Hardware MFA & session control',
        ),
        ShamiitAuthPillar(
          icon: Icons.layers_outlined,
          title: 'Partner Isolation',
          subtitle: 'PostgreSQL RLS per tenant',
        ),
        ShamiitAuthPillar(
          icon: Icons.bolt_rounded,
          title: 'Live Governance',
          subtitle: 'Licensing, domains & telemetry',
        ),
      ],
      cardSubtitle: 'Platform Console',
      cardChild: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (errMsg != null) ...[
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
                  errMsg,
                  style: ShamiitPalette.sans(
                    fontSize: 12.2,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFFECACA),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (!pAuth.mfaRequired) ...[
              Text(
                'Company Team Email',
                style: ShamiitPalette.sans(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                style: ShamiitPalette.sans(fontSize: 13.8, color: Colors.white),
                decoration: shamiitAuthInputDecoration(
                  hint: 'Enter your company team email',
                  prefixIcon: Icons.mail_outline_rounded,
                ),
                onChanged: (_) {
                  if (_otpError != null) setState(() => _otpError = null);
                },
                validator: (v) =>
                    (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
              ),
              const SizedBox(height: 14),
              ShamiitAuthModeToggle(
                activeIndex: _activeTab,
                onChanged: (idx) => setState(() {
                  _activeTab = idx;
                  _otpError = null;
                }),
              ),
              const SizedBox(height: 14),
              if (_activeTab == 0) ...[
                Text(
                  'Password',
                  style: ShamiitPalette.sans(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _passCtrl,
                  obscureText: _obscure,
                  style: ShamiitPalette.sans(fontSize: 13.8, color: Colors.white),
                  decoration: shamiitAuthInputDecoration(
                    hint: 'Enter your password',
                    prefixIcon: Icons.lock_outline_rounded,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                        color: Colors.white60,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  validator: (v) => (_activeTab == 0 && (v == null || v.isEmpty))
                      ? 'Password required'
                      : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => context.go('/platform/forgot-password'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Forgot Password?',
                      style: ShamiitPalette.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFA5B4FC),
                      ),
                    ),
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Text(
                    'We will send a 6-digit one-time verification code to your registered email.',
                    style: ShamiitPalette.sans(
                      fontSize: 12.5,
                      color: const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ],
            ] else ...[
              TextFormField(
                controller: _totpCtrl,
                maxLength: 16,
                style: ShamiitPalette.sans(fontSize: 14, color: Colors.white),
                decoration: shamiitAuthInputDecoration(
                  hint: '6-digit code or backup code',
                  prefixIcon: Icons.verified_user_outlined,
                ).copyWith(
                  counterText: '',
                  labelText: 'Authenticator TOTP or Backup Code',
                ),
                onFieldSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: pAuth.isLoading
                      ? null
                      : () {
                          _totpCtrl.clear();
                          ref.read(platformAuthProvider.notifier).cancelMfa();
                        },
                  child: const Text('Back to Password Login'),
                ),
              ),
            ],
            const SizedBox(height: 18),
            ShamiitAuthPrimaryButton(
              loading: pAuth.isLoading || _sendingOtp,
              label: pAuth.mfaRequired
                  ? 'Verify MFA & Sign In'
                  : (_activeTab == 1
                      ? 'Send OTP to Email'
                      : 'Sign In to Platform Console'),
              onPressed: (pAuth.isLoading || _sendingOtp) ? null : _submit,
            ),
            const SizedBox(height: 16),
            if (TenantDomainService.instance.isTenantDomain) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFFBBF24).withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  'Note: This domain is registered as an institute portal. Use your dedicated Partners domain for platform operations.',
                  style: ShamiitPalette.sans(
                    fontSize: 11.8,
                    color: const Color(0xFFFDE68A),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.arrow_back_rounded, size: 15),
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  label: const Text('Back to shamiit.com'),
                ),
                TextButton.icon(
                  onPressed: () => context.go('/activate-partner'),
                  icon: const Icon(Icons.groups_outlined, size: 16),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFC4B5FD),
                  ),
                  label: const Text('Activate Invited Partner'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
