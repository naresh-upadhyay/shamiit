import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../services/api_service.dart';
import '../services/secure_token_store.dart';
import '../widgets/common_components.dart';
import 'forgot_password_screen.dart';
import 'main_navigation_shell.dart';
import 'otp_verification_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _isLoading = false;
  bool _isSendingOtp = false;
  bool _isCheckingGoogle = false;
  int _activeTab = 0; // 0: Password, 1: OTP
  String? _warningMessage;
  StreamSubscription<Uri>? _deepLinkSub;

  @override
  void initState() {
    super.initState();
    _loadRememberedCredentials();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (kIsWeb) {
        _handleOAuthCallbackUri(Uri.base);
      } else {
        _listenNativeOAuthDeepLinks();
      }
    });
  }

  void _listenNativeOAuthDeepLinks() {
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
    } catch (_) {}
  }

  Future<bool> _promptMfaVerification(String mfaToken) async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Two-Factor Verification'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the 6-digit code from your authenticator app or an 8-character recovery code.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Authenticator / Backup Code',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Verify'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || code.length < 6) return false;
    final res = await ApiService().verifyMfa(mfaToken: mfaToken, code: code);
    if (!mounted) return false;
    if (res['success'] == true) return true;
    setState(() => _warningMessage = res['detail']?.toString() ?? 'Invalid or expired 2FA code.');
    return false;
  }

  Future<void> _completeOrgSelectionAndEnter() async {
    final mems = ApiService().memberships;
    final seen = <String>{};
    final unique = <Map<String, dynamic>>[];
    for (final m in mems) {
      final oid = '${m['org_id'] ?? ''}';
      if (oid.isNotEmpty && seen.add(oid)) unique.add(m);
    }
    if (unique.length > 1 && mounted) {
      final picked = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Select Active Organization'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: unique.map((m) {
                final oid = '${m['org_id']}';
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.business_rounded, color: AppColors.primaryBlue),
                  title: Text('${m['org_name'] ?? oid}'),
                  subtitle: Text('${m['org_type'] ?? ''} • ${m['role_code'] ?? ''}'),
                  onTap: () => Navigator.pop(ctx, oid),
                );
              }).toList(),
            ),
          ),
        ),
      );
      if (picked != null && picked.isNotEmpty && picked != ApiService().instituteId) {
        await ApiService().switchOrganization(picked);
      }
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const MainNavigationShell()),
    );
  }

  Future<void> _handleOAuthCallbackUri(Uri uri) async {
    if (!kIsWeb &&
        (uri.scheme != 'shamiit-sms-gateway' || uri.host != 'oauth-callback')) {
      return;
    }
    final oauthError = uri.queryParameters['oauth_error'];
    if (oauthError != null && oauthError.trim().isNotEmpty) {
      if (mounted) setState(() => _warningMessage = oauthError.trim());
      return;
    }
    String? oauthTicket = uri.queryParameters['oauth_ticket'];
    String? accessToken = kIsWeb ? null : uri.queryParameters['access_token'];
    String? clientState = uri.queryParameters['client_state'];
    if (uri.fragment.isNotEmpty &&
        (uri.fragment.contains('oauth_ticket=') ||
            uri.fragment.contains('access_token=') ||
            uri.fragment.contains('client_state='))) {
      final fp = Uri.splitQueryString(
        uri.fragment.startsWith('?') ? uri.fragment.substring(1) : uri.fragment,
      );
      oauthTicket ??= fp['oauth_ticket'];
      accessToken ??= fp['access_token'];
      clientState ??= fp['client_state'];
    }
    final isTicket = oauthTicket != null && oauthTicket.trim().isNotEmpty;
    final token = isTicket ? oauthTicket : accessToken;
    if (token == null || token.trim().isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final pkce = await SecureTokenStore.consumeOAuthPkce(clientState, prefs);
    if (!pkce.valid) {
      if (mounted) {
        setState(() => _warningMessage =
            'OAuth state verification failed. Please try signing in again.');
      }
      return;
    }

    setState(() {
      _isCheckingGoogle = true;
      _warningMessage = null;
    });
    final res = await ApiService().loginWithGoogleToken(
      token,
      isTicket: isTicket,
      codeVerifier: pkce.codeVerifier,
    );
    if (!mounted) return;
    setState(() => _isCheckingGoogle = false);

    if (res['success'] == true) {
      await _completeOrgSelectionAndEnter();
    } else if (res['mfa_required'] == true &&
        (res['mfa_token']?.toString().isNotEmpty ?? false)) {
      final ok = await _promptMfaVerification(res['mfa_token'].toString());
      if (ok && mounted) await _completeOrgSelectionAndEnter();
    } else {
      setState(() => _warningMessage = res['detail']?.toString() ?? 'Google sign-in failed.');
    }
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isCheckingGoogle) return;
    setState(() {
      _isCheckingGoogle = true;
      _warningMessage = null;
    });
    try {
      final info = await ApiService().getOAuthProviders();
      final google =
          (info['data'] as Map<String, dynamic>? ?? {})['google'] as Map? ?? {};
      final origin = info['origin']?.toString() ?? '';
      final enabled = google['enabled'] == true;
      final authPath = google['authorize_url']?.toString() ?? '';
      if (!mounted) return;
      if (enabled && origin.isNotEmpty && authPath.isNotEmpty) {
        final sep = authPath.contains('?') ? '&' : '?';
        final redirectTo = kIsWeb
            ? '${Uri.base.origin}/'
            : 'shamiit-sms-gateway://oauth-callback';
        final prefs = await SharedPreferences.getInstance();
        final pkce = await SecureTokenStore.createOAuthPkce(prefs);
        final url =
            '$origin$authPath${sep}redirect_to=${Uri.encodeComponent(redirectTo)}'
            '&app=shamiit_sms_gateway'
            '&client_state=${Uri.encodeComponent(pkce.state)}'
            '&code_challenge=${Uri.encodeComponent(pkce.codeChallenge)}'
            '&code_challenge_method=S256';
        await launchUrl(
          Uri.parse(url),
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: kIsWeb ? '_self' : null,
        );
      } else {
        setState(() => _warningMessage =
            'Google Sign-In is currently unavailable. Please sign in with your email and password.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _warningMessage = 'Unable to start Google Sign-In: $e');
      }
    } finally {
      if (mounted) setState(() => _isCheckingGoogle = false);
    }
  }

  Future<void> _loadRememberedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final remember = prefs.getBool('sms_remember_me') ?? false;
    final email = prefs.getString('sms_remembered_email') ?? '';
    await prefs.remove('sms_remembered_password');
    if ((remember || email.isNotEmpty) && mounted) {
      setState(() {
        _rememberMe = true;
        _emailController.text = email;
      });
    }
  }

  @override
  void dispose() {
    _deepLinkSub?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handlePasswordLogin() async {
    if (_isLoading || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isLoading = true;
      _warningMessage = null;
    });
    final email = _emailController.text.trim();
    final pwd = _passwordController.text;

    try {
      final res = await ApiService().loginWithPassword(email: email, password: pwd);
      if (!mounted) return;
      if (res['success'] == true) {
        final prefs = await SharedPreferences.getInstance();
        if (_rememberMe) {
          await prefs.setString('sms_remembered_email', email);
          await prefs.setBool('sms_remember_me', true);
        } else {
          await prefs.remove('sms_remembered_email');
          await prefs.setBool('sms_remember_me', false);
        }
        await prefs.remove('sms_remembered_password');
        TextInput.finishAutofillContext();
        await _completeOrgSelectionAndEnter();
      } else if (res['mfa_required'] == true &&
          (res['mfa_token']?.toString().isNotEmpty ?? false)) {
        final ok = await _promptMfaVerification(res['mfa_token'].toString());
        if (ok && mounted) {
          TextInput.finishAutofillContext();
          await _completeOrgSelectionAndEnter();
        }
      } else {
        setState(() => _warningMessage = res['detail']?.toString() ?? 'Login failed');
      }
    } catch (e) {
      setState(() => _warningMessage = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleSendOtp() async {
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(email)) {
      setState(() => _warningMessage = 'Enter a valid email address');
      return;
    }
    setState(() {
      _isSendingOtp = true;
      _warningMessage = null;
    });
    try {
      final res = await ApiService().sendLoginOtp(email);
      if (!mounted) return;
      if (res['success'] == true) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => OtpVerificationScreen(email: email)),
        );
      } else {
        setState(() => _warningMessage = res['detail']?.toString() ?? 'Failed to send OTP');
      }
    } finally {
      if (mounted) setState(() => _isSendingOtp = false);
    }
  }

  Future<void> _showServerConfigDialog() async {
    final ctrl = TextEditingController(text: ApiService().displayServerHost);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AppDialogFrame(
          icon: Icons.dns_rounded,
          iconColor: AppColors.primaryBlue,
          title: 'Backend Server URL',
          subtitle: 'Select an environment preset or enter custom host',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Cloud (Live)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    onPressed: () => setDlg(() => ctrl.text = AppConstants.liveServerBaseUrl),
                  ),
                  ActionChip(
                    label: const Text('Emulator (10.0.2.2)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    onPressed: () => setDlg(() => ctrl.text = AppConstants.localServerBaseUrlAndroid),
                  ),
                  ActionChip(
                    label: const Text('Localhost', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    onPressed: () => setDlg(() => ctrl.text = AppConstants.localServerBaseUrlLoopback),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'FastAPI Server Host',
                  hintText: 'https://shamiit.com',
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved != null && saved.trim().isNotEmpty) {
      await ApiService().setServerUrl(saved);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SkyHeaderContainer(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: AppShapes.softShadow,
                            ),
                            child: Image.asset(
                              'assets/images/shamiit_logo.png',
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.sms_rounded,
                                color: AppColors.primaryBlue,
                                size: 38,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'SHAMIIT SMS GATEWAY',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : AppColors.primaryText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${AppConstants.companyName} • ${AppConstants.tagline}',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              color: isDark ? AppColors.darkSecondaryText : AppColors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    StatusCard(
                      padding: const EdgeInsets.all(22),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Admin Login',
                              style: GoogleFonts.outfit(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : AppColors.primaryText,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Authenticate to link this Android SMS terminal',
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                color: isDark ? AppColors.darkSecondaryText : AppColors.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: isDark ? AppColors.darkSurfaceElevated : AppColors.background,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _TabPill(
                                      label: 'Password',
                                      active: _activeTab == 0,
                                      onTap: () => setState(() => _activeTab = 0),
                                    ),
                                  ),
                                  Expanded(
                                    child: _TabPill(
                                      label: 'Email OTP',
                                      active: _activeTab == 1,
                                      onTap: () => setState(() => _activeTab = 1),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_warningMessage != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.errorRed.withValues(alpha: 0.16) : AppColors.errorRedBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.4)),
                                ),
                                child: Text(
                                  _warningMessage!,
                                  style: const TextStyle(color: AppColors.errorRed, fontSize: 12),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email Address',
                                prefixIcon: Icon(Icons.email_outlined, size: 18),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return 'Email is required';
                                if (!v.contains('@')) return 'Enter a valid email';
                                return null;
                              },
                            ),
                            if (_activeTab == 0) ...[
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline, size: 18),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword ? Icons.visibility_off : Icons.visibility,
                                      size: 18,
                                    ),
                                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                  ),
                                ),
                                validator: (v) => (v == null || v.isEmpty) ? 'Password is required' : null,
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Checkbox(
                                    value: _rememberMe,
                                    onChanged: (v) => setState(() => _rememberMe = v ?? false),
                                  ),
                                  const Expanded(
                                    child: Text(
                                      'Remember me',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
                                    ),
                                    child: const Text('Forgot Password?'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 48,
                                child: ElevatedButton(
                                  onPressed: _isLoading ? null : _handlePasswordLogin,
                                  child: _isLoading
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                        )
                                      : const Text('Login to Gateway'),
                                ),
                              ),
                            ] else ...[
                              const SizedBox(height: 18),
                              SizedBox(
                                height: 48,
                                child: ElevatedButton(
                                  onPressed: _isSendingOtp ? null : _handleSendOtp,
                                  child: _isSendingOtp
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                        )
                                      : const Text('Send Login OTP'),
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            const Row(
                              children: [
                                Expanded(child: Divider()),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Text('OR', style: TextStyle(fontSize: 11)),
                                ),
                                Expanded(child: Divider()),
                              ],
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              height: 46,
                              child: OutlinedButton.icon(
                                onPressed: _isCheckingGoogle ? null : _handleGoogleSignIn,
                                icon: _isCheckingGoogle
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.g_mobiledata_rounded, size: 24),
                                label: Text(
                                  _isCheckingGoogle
                                      ? 'Connecting to Google...'
                                      : 'Continue with Google',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: TextButton.icon(
                        onPressed: _showServerConfigDialog,
                        icon: const Icon(Icons.dns_outlined, size: 16),
                        label: Text(
                          'Server: ${ApiService().displayServerHost}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _TabPill({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? (isDark ? AppColors.darkCard : Colors.white) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: active && !isDark ? AppShapes.softShadow : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: active
                ? AppColors.primaryBlue
                : (isDark ? AppColors.darkSecondaryText : AppColors.secondaryText),
          ),
        ),
      ),
    );
  }
}
