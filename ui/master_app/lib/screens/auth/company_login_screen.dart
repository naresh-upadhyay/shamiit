import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:master_shamiit_com/utils/oauth_callback_store.dart';
import 'package:shamiit_core/config/master_config.dart';
import 'package:shamiit_core/providers/auth_provider.dart';
import 'package:shamiit_core/providers/master_auth_provider.dart';
import 'package:shamiit_core/services/master_api_service.dart';
import 'package:shamiit_core/widgets/master_ui_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import '../public/widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_auth_shell.dart';

class CompanyLoginScreen extends ConsumerStatefulWidget {
  final bool partnerPortal;
  const CompanyLoginScreen({super.key, this.partnerPortal = false});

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
  bool _checkingGoogle = false;
  String? _otpError;
  StreamSubscription<Uri>? _deepLinkSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeGoogleOAuthCallback();
      _listenNativeOAuthDeepLinks();
    });
  }

  void _listenNativeOAuthDeepLinks() {
    if (kIsWeb) return;
    try {
      final appLinks = AppLinks();
      appLinks.getInitialLink().then((uri) {
        if (uri != null && mounted) _handleOAuthCallbackUri(uri);
      }).catchError((_) {});
      _deepLinkSub = appLinks.uriLinkStream.listen(
        (uri) {
          if (mounted) _handleOAuthCallbackUri(uri);
        },
        onError: (_) {},
      );
    } catch (_) {
      // Gracefully ignore on platforms/tests without native AppLinks plugin.
    }
  }

  Future<void> _consumeGoogleOAuthCallback() async {
    if (!kIsWeb) return;
    final captured = OAuthCallbackStore.takeInitialOAuthUri();
    await _handleOAuthCallbackUri(captured ?? Uri.base);
  }

  Future<void> _handleOAuthCallbackUri(Uri uri) async {
    if (_checkingGoogle) return;
    final frag = uri.fragment;
    Map<String, String> fragParams = const {};
    if (frag.isNotEmpty &&
        (frag.contains('oauth_ticket=') ||
            frag.contains('oauth_error=') ||
            frag.contains('access_token='))) {
      try {
        fragParams = Uri.splitQueryString(
          frag.startsWith('?') ? frag.substring(1) : frag,
        );
      } catch (_) {}
    }

    final oauthError =
        uri.queryParameters['oauth_error'] ?? fragParams['oauth_error'];
    if (oauthError != null && oauthError.trim().isNotEmpty) {
      if (kIsWeb) OAuthCallbackStore.clearOAuthUrlFromBar(cleanPath: '/login');
      if (mounted) setState(() => _otpError = oauthError.trim());
      return;
    }

    final oauthTicket =
        uri.queryParameters['oauth_ticket'] ?? fragParams['oauth_ticket'];
    final accessToken =
        uri.queryParameters['access_token'] ?? fragParams['access_token'];

    final isTicket = oauthTicket != null && oauthTicket.trim().isNotEmpty;
    final tokenToUse = isTicket ? oauthTicket : accessToken;
    if (tokenToUse == null || tokenToUse.trim().isEmpty) return;

    if (kIsWeb) OAuthCallbackStore.clearOAuthUrlFromBar(cleanPath: '/login');

    setState(() {
      _checkingGoogle = true;
      _otpError = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    final ok = await container
        .read(masterAuthProvider.notifier)
        .loginWithGoogleToken(tokenToUse, isTicket: isTicket);

    if (ok) {
      final mState = container.read(masterAuthProvider);
      if (mState.token != null && mState.user != null) {
        await container
            .read(platformAuthProvider.notifier)
            .syncFromMasterLogin(mState.token!, mState.user!);
      }
      await container.read(authProvider.notifier).initialize();
      if (mounted) {
        setState(() => _checkingGoogle = false);
        context.go('/platform/dashboard');
      }
      return;
    }

    if (!mounted) return;
    setState(() => _checkingGoogle = false);
    if (container.read(masterAuthProvider).mfaRequired) {
      showMasterToast(
        context,
        'Google account verified. Enter your 6-digit authenticator code to continue.',
      );
    }
  }

  @override
  void dispose() {
    _deepLinkSub?.cancel();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = ref.read(masterAuthProvider);
    if (auth.mfaRequired) {
      if (_totpCtrl.text.trim().length < 6) {
        showMasterToast(
          context,
          'Enter valid 6-digit authenticator or backup code',
          isError: true,
        );
        return;
      }
      final ok = await ref
          .read(masterAuthProvider.notifier)
          .verifyMfa(_totpCtrl.text.trim());
      if (ok) {
        final mState = ref.read(masterAuthProvider);
        if (mState.token != null && mState.user != null) {
          await ref
              .read(platformAuthProvider.notifier)
              .syncFromMasterLogin(mState.token!, mState.user!);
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
        await ref
            .read(platformAuthProvider.notifier)
            .syncFromMasterLogin(mState.token!, mState.user!);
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

  Future<void> _signInWithGoogle() async {
    if (_checkingGoogle) return;
    setState(() => _checkingGoogle = true);
    try {
      final res = await MasterApiService().get('/api/auth/oauth/providers');
      final google =
          (res['data'] as Map<String, dynamic>? ?? {})['google'] as Map? ?? {};
      final enabled = google['enabled'] == true;
      final authPath = '${google['authorize_url'] ?? ''}';
      if (!mounted) return;
      if (enabled && authPath.isNotEmpty) {
        final sep = authPath.contains('?') ? '&' : '?';
        final redirectTo = kIsWeb
            ? '${Uri.base.origin}/login'
            : 'shamiit-master://oauth-callback';
        final targetUrl =
            '${MasterConfig.baseUrl}$authPath${sep}redirect_to=${Uri.encodeComponent(redirectTo)}';
        await launchUrl(
          Uri.parse(targetUrl),
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: kIsWeb ? '_self' : null,
        );
      } else {
        setState(() {
          _otpError =
              'Google Sign-In is currently unavailable. Please sign in using your email and password or Email OTP.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _otpError =
              'Unable to check Google SSO status. Sign in using Company Email & Password or Email OTP.';
        });
      }
    } finally {
      if (mounted) setState(() => _checkingGoogle = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(masterAuthProvider);
    final errMsg = _activeTab == 1 ? _otpError : (auth.error ?? _otpError);

    return ShamiitAuthShell(
      topActionLabel: widget.partnerPortal ? 'Partner Program' : 'Back to Website',
      onTopAction: () =>
          context.go(widget.partnerPortal ? '/partner-program' : '/'),
      badgeLabel: widget.partnerPortal ? 'EduSHAMIIT ERP Partner Portal' : null,
      badgeIcon: widget.partnerPortal ? Icons.handshake_outlined : null,
      heroLine1: widget.partnerPortal ? 'Partner' : 'Company',
      heroHighlight: 'Login',
      heroSubtitle: auth.mfaRequired
          ? 'Enter your 6-digit TOTP authenticator or recovery code to complete verification.'
          : (widget.partnerPortal
              ? 'Sign in to your authorized EduSHAMIIT Partner Portal to manage territories, institutions, commissions & onboarding.'
              : 'Access the SHAMIIT Company Portal to manage partners, licensing, domains and corporate operations.'),
      visualKind: ShamiitAuthVisualKind.loginLaptop,
      pillars: widget.partnerPortal
          ? const [
              ShamiitAuthPillar(
                icon: Icons.public_rounded,
                title: 'Territory Console',
                subtitle: 'Exclusive regional school & campus tracking',
              ),
              ShamiitAuthPillar(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Commissions & Billing',
                subtitle: 'Automated settlements & GST statements',
              ),
              ShamiitAuthPillar(
                icon: Icons.bolt_rounded,
                title: 'Partner Enablement',
                subtitle: 'Sales playbooks & instant provisioning',
              ),
            ]
          : const [
              ShamiitAuthPillar(
                icon: Icons.verified_user_outlined,
                title: 'Secure Access',
                subtitle: 'Enterprise-grade security',
              ),
              ShamiitAuthPillar(
                icon: Icons.layers_outlined,
                title: 'Unified Control',
                subtitle: 'Manage partners, licenses and domains',
              ),
              ShamiitAuthPillar(
                icon: Icons.bolt_rounded,
                title: 'Operational Efficiency',
                subtitle: 'All company operations in one place',
              ),
            ],
      cardSubtitle:
          widget.partnerPortal ? 'Partner Portal Access' : 'Company Portal',
      cardChild: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (errMsg != null && errMsg.isNotEmpty) ...[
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
            if (!auth.mfaRequired) ...[
              Text(
                'Company Email',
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
                  hint: 'Enter your company email',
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
                    onPressed: () => context.go('/forgot-password'),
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
              Text(
                'Authenticator TOTP or Backup Code',
                style: ShamiitPalette.sans(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _totpCtrl,
                style: ShamiitPalette.sans(fontSize: 14, color: Colors.white),
                decoration: shamiitAuthInputDecoration(
                  hint: 'Enter 6-digit code',
                  prefixIcon: Icons.verified_user_outlined,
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
                  child: Text(
                    'Back to Password',
                    style: ShamiitPalette.sans(
                      fontSize: 12.5,
                      color: const Color(0xFFA5B4FC),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            ShamiitAuthPrimaryButton(
              loading: auth.isLoading || _sendingOtp,
              label: auth.mfaRequired
                  ? 'Verify MFA & Enter'
                  : (_activeTab == 1
                      ? 'Send OTP to Email'
                      : 'Sign In to Master Console'),
              onPressed: (auth.isLoading || _sendingOtp) ? null : _submit,
            ),
            const SizedBox(height: 16),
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
                    'Or continue with',
                    style: ShamiitPalette.sans(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.68),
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
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _checkingGoogle ? null : _signInWithGoogle,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xFF0A0F28).withValues(alpha: 0.72),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                minimumSize: const Size.fromHeight(42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              child: _checkingGoogle
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'G',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: Color(0xFF4285F4),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.partnerPortal
                                ? 'Sign in with Google'
                                : 'Sign in with Google (Company Account)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ShamiitPalette.sans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 10),
            Container(
              height: 1,
              color: Colors.white.withValues(alpha: 0.1),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                TextButton.icon(
                  onPressed: () => context.go('/'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.8),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 15),
                  label: Text(
                    'Back to shamiit.com',
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => context.go('/activate-partner'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFC4B5FD),
                  ),
                  icon: const Icon(Icons.groups_outlined, size: 16),
                  label: Text(
                    'Activate Invited Partner',
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFC4B5FD),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
