import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';

class CompanyLoginScreen extends ConsumerStatefulWidget {
  const CompanyLoginScreen({super.key});

  @override
  ConsumerState<CompanyLoginScreen> createState() => _CompanyLoginScreenState();
}

class _CompanyLoginScreenState extends ConsumerState<CompanyLoginScreen> {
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
    final auth = ref.read(masterAuthProvider);
    if (auth.mfaRequired) {
      if (_totpCtrl.text.trim().length < 6) {
        showMasterToast(context, 'Enter valid 6-digit authenticator or backup code', isError: true);
        return;
      }
      final ok = await ref.read(masterAuthProvider.notifier).verifyMfa(_totpCtrl.text.trim());
      if (ok) {
        final mState = ref.read(masterAuthProvider);
        if (mState.token != null && mState.user != null) {
          await ref.read(platformAuthProvider.notifier).syncFromMasterLogin(mState.token!, mState.user!);
        }
        await ref.read(authProvider.notifier).initialize();
        if (mounted) context.go('/platform/dashboard');
      }
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    if (_activeTab == 1) {
      await _sendLoginOtp();
      return;
    }
    final ok = await ref.read(masterAuthProvider.notifier).login(
          _emailCtrl.text.trim(),
          _passCtrl.text,
        );
    if (ok) {
        final mState = ref.read(masterAuthProvider);
        if (mState.token != null && mState.user != null) {
          await ref.read(platformAuthProvider.notifier).syncFromMasterLogin(mState.token!, mState.user!);
        }
        await ref.read(authProvider.notifier).initialize();
        if (mounted) context.go('/platform/dashboard');
      }
  }

  Future<void> _sendLoginOtp() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _sendingOtp = true;
      _otpError = null;
    });
    final email = _emailCtrl.text.trim();
    final err = await ref.read(masterAuthProvider.notifier).sendLoginOtp(email);
    if (!mounted) return;
    setState(() => _sendingOtp = false);
    if (err == null) {
      showMasterToast(context, 'Verification OTP sent to your email.');
      context.go('/otp-verification', extra: {
        'email': email,
        'isLogin': true,
      });
    } else {
      setState(() => _otpError = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(masterAuthProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF060913), const Color(0xFF0F172A)]
                : [const Color(0xFFECFDF5), const Color(0xFFF8FAFC), const Color(0xFFE0F2FE)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const BrandLogoBadge(
                              size: 42,
                              borderRadius: 12,
                              fallbackIcon: Icons.hub_rounded,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SHAMIIT MASTER CONTROL PLANE',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.1,
                                      color: primary,
                                    ),
                                  ),
                                  Text(
                                    'Company Owner Sign In',
                                    style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          auth.mfaRequired
                              ? 'Enter your 6-digit TOTP authenticator or recovery code.'
                              : 'Manage all EduSHAMIIT B2B Partners, licensing, custom domains, and corporate teams.',
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 18),
                        if ((_activeTab == 1 ? _otpError : auth.error) != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              (_activeTab == 1 ? _otpError : auth.error)!,
                              style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (!auth.mfaRequired) ...[
                          TextFormField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Company Email',
                              prefixIcon: Icon(Icons.alternate_email_rounded),
                            ),
                            onChanged: (_) {
                              if (_otpError != null) setState(() => _otpError = null);
                            },
                            validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                          ),
                          const SizedBox(height: 14),
                          LoginMethodSelector(
                            activeTab: _activeTab,
                            onChanged: (idx) => setState(() {
                              _activeTab = idx;
                              _otpError = null;
                            }),
                          ),
                          const SizedBox(height: 14),
                          if (_activeTab == 0) ...[
                            TextFormField(
                              controller: _passCtrl,
                              obscureText: _obscure,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                ),
                              ),
                              validator: (v) => (_activeTab == 0 && (v == null || v.isEmpty)) ? 'Password required' : null,
                              onFieldSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => context.go('/forgot-password'),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Forgot Password?',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                              ),
                            ),
                          ] else ...[
                            Text(
                              'We will send a 6-digit one-time verification code to your registered email.',
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ] else ...[
                          TextFormField(
                            controller: _totpCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Authenticator TOTP or Backup Code',
                              prefixIcon: Icon(Icons.verified_user_outlined),
                            ),
                            onFieldSubmitted: (_) => _submit(),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                _totpCtrl.clear();
                                ref.read(masterAuthProvider.notifier).cancelMfa();
                              },
                              child: const Text('Back to Password'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: FilledButton(
                            onPressed: (auth.isLoading || _sendingOtp) ? null : _submit,
                            child: (auth.isLoading || _sendingOtp)
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : Text(auth.mfaRequired
                                    ? 'Verify MFA & Enter'
                                    : (_activeTab == 1
                                        ? 'Send OTP to Email'
                                        : 'Sign In to Master Console')),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Divider(),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: () => context.go('/'),
                              child: const Text('← Back to shamiit.com'),
                            ),
                            TextButton(
                              onPressed: () => context.go('/activate-partner'),
                              child: const Text('Activate Invited Partner'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
