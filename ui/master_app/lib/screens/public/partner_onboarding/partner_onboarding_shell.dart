import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/shamiit_design_tokens.dart';
import 'partner_onboarding_state.dart';

/// Shared futuristic obsidian header, step bar & 2-column showcase wrapper
/// matching the EduSHAMIIT Partner reference UI screens.
class PartnerOnboardingShell extends StatelessWidget {
  final int currentStep; // 0 = Program/Tracker, 1..4 = Wizard, 5 = Outcome
  final String heroTitle;
  final String heroSubtitle;
  final Widget child;
  final bool showStepBar;
  final bool showLeftShowcase;
  final Widget? footer;
  final VoidCallback? onStartFresh;

  const PartnerOnboardingShell({
    super.key,
    required this.currentStep,
    this.heroTitle = 'Become an EduSHAMIIT ERP Partner',
    this.heroSubtitle =
        'Launch your recurring EdTech partnership business with verified territories, automated school billing, and enterprise support.',
    required this.child,
    this.showStepBar = true,
    this.showLeftShowcase = true,
    this.footer,
    this.onStartFresh,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isDesktop = w >= 1024;
    final isMobile = w < 680;
    final sess = PartnerOnboardingSession.instance;

    return Scaffold(
      backgroundColor: ShamiitPalette.navyDeep,
      body: SelectionArea(
        child: Stack(
          children: [
            // Subtle ambient glowing gradients matching obsidian reference screenshots
            Positioned(
              top: -120,
              left: -80,
              child: Container(
                width: 420,
                height: 420,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ShamiitPalette.violet.withValues(alpha: 0.24),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -140,
              right: -100,
              child: Container(
                width: 460,
                height: 460,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ShamiitPalette.cyan.withValues(alpha: 0.16),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Column(
              children: [
                _PartnerHeaderBar(
                  isMobile: isMobile,
                  currentStep: currentStep,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      children: [
                        if (showStepBar && currentStep >= 1 && currentStep <= 4)
                          _WizardStepIndicator(currentStep: currentStep),
                        Center(
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 1280),
                            padding: EdgeInsets.symmetric(
                              horizontal: isMobile ? 14 : 28,
                              vertical: isMobile ? 14 : 24,
                            ),
                            child: showLeftShowcase
                                ? (isDesktop
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            width: 390,
                                            child: _LeftShowcasePanel(
                                              heroTitle: heroTitle,
                                              heroSubtitle: heroSubtitle,
                                              appCode: sess.applicationCode,
                                              onStartFresh: onStartFresh,
                                            ),
                                          ),
                                          const SizedBox(width: 24),
                                          Expanded(child: child),
                                        ],
                                      )
                                    : Column(
                                        children: [
                                          _LeftShowcasePanel(
                                            heroTitle: heroTitle,
                                            heroSubtitle: heroSubtitle,
                                            compact: true,
                                            appCode: sess.applicationCode,
                                            onStartFresh: onStartFresh,
                                          ),
                                          const SizedBox(height: 18),
                                          child,
                                        ],
                                      ))
                                : child,
                          ),
                        ),
                        if (footer != null) ...[
                          const SizedBox(height: 36),
                          footer!,
                        ],
                      ],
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

class _PartnerHeaderBar extends StatelessWidget {
  final bool isMobile;
  final int currentStep;
  const _PartnerHeaderBar({required this.isMobile, required this.currentStep});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: ShamiitPalette.navy.withValues(alpha: 0.94),
        border: Border(
          bottom: BorderSide(
            color: ShamiitPalette.violet.withValues(alpha: 0.25),
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 28),
      child: Row(
        children: [
          Flexible(
            flex: isMobile ? 2 : 0,
            child: InkWell(
              onTap: () => shamiitSmartNavigate(context, '/partner-program'),
              borderRadius: BorderRadius.circular(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ShamiitBrandMark(size: 30),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'EduSHAMIIT',
                                overflow: TextOverflow.ellipsis,
                                style: ShamiitPalette.sans(
                                  fontSize: isMobile ? 14.5 : 16,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (!isMobile) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.violet
                                      .withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: ShamiitPalette.violet
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  'PARTNER PORTAL',
                                  style: ShamiitPalette.sans(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: ShamiitPalette.cyan,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (!isMobile)
                          Text(
                            'Authorized Territory & Reseller Ecosystem',
                            overflow: TextOverflow.ellipsis,
                            style: ShamiitPalette.sans(
                              fontSize: 11,
                              color: Colors.white60,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isMobile) ...[
                      const _HeaderNavLink(
                          label: 'Program', route: '/partner-program'),
                      const _HeaderNavLink(
                        label: 'Track Status',
                        route: '/partner/application/track',
                      ),
                      const _HeaderNavLink(
                          label: 'Activate Token', route: '/partner/activate'),
                      const _HeaderNavLink(label: 'Company Site', route: '/'),
                      const SizedBox(width: 10),
                    ],
                    OutlinedButton(
                      onPressed: () =>
                          shamiitSmartNavigate(context, '/partner/login'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.24)),
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 10 : 16,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        isMobile ? 'Login' : 'Partner Login',
                        style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (!isMobile && currentStep == 0) ...[
                      const SizedBox(width: 10),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: ShamiitPalette.ctaGradient,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ElevatedButton(
                          onPressed: () => shamiitSmartNavigate(
                            context,
                            '/partner/onboarding/personal-details',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                          ),
                          child: const Text(
                            'Start Onboarding →',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                    if (isMobile) ...[
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        icon:
                            const Icon(Icons.menu_rounded, color: Colors.white),
                        color: ShamiitPalette.navyCard,
                        onSelected: (route) =>
                            shamiitSmartNavigate(context, route),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: '/partner-program',
                            child: Text('Partner Program',
                                style: TextStyle(color: Colors.white)),
                          ),
                          const PopupMenuItem(
                            value: '/partner/onboarding/personal-details',
                            child: Text('Start / Resume Onboarding',
                                style: TextStyle(color: Colors.white)),
                          ),
                          const PopupMenuItem(
                            value: '/partner/application/track',
                            child: Text('Track Application Status',
                                style: TextStyle(color: Colors.white)),
                          ),
                          const PopupMenuItem(
                            value: '/partner/activate',
                            child: Text('Verify Invitation Token',
                                style: TextStyle(color: Colors.white)),
                          ),
                          const PopupMenuItem(
                            value: '/',
                            child: Text('Back to SHAMIIT.com',
                                style: TextStyle(color: Colors.white70)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderNavLink extends StatelessWidget {
  final String label;
  final String route;
  const _HeaderNavLink({required this.label, required this.route});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => shamiitSmartNavigate(context, route),
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Text(
        label,
        style: ShamiitPalette.sans(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.white70,
        ),
      ),
    );
  }
}

class _WizardStepIndicator extends StatelessWidget {
  final int currentStep;
  const _WizardStepIndicator({required this.currentStep});

  static const _steps = [
    (1, 'Personal / Business', '/partner/onboarding/personal-details'),
    (2, 'Financial Details', '/partner/onboarding/financial-details'),
    (3, 'Zone & Plan', '/partner/onboarding/zone-selection'),
    (4, 'Payment / Loan', '/partner/onboarding/payment'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: ShamiitPalette.navyCard.withValues(alpha: 0.7),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Center(
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < _steps.length; i++) ...[
              _StepChip(
                number: _steps[i].$1,
                label: _steps[i].$2,
                active: currentStep == _steps[i].$1,
                completed: currentStep > _steps[i].$1,
                onTap: () {
                  if (_steps[i].$1 <= currentStep) {
                    context.go(_steps[i].$3);
                  }
                },
              ),
              if (i < _steps.length - 1)
                Container(
                  width: 22,
                  height: 2,
                  color: currentStep > _steps[i].$1
                      ? const Color(0xFF10B981)
                      : Colors.white24,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StepChip extends StatelessWidget {
  final int number;
  final String label;
  final bool active;
  final bool completed;
  final VoidCallback onTap;

  const _StepChip({
    required this.number,
    required this.label,
    required this.active,
    required this.completed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? ShamiitPalette.violet
        : (completed
            ? const Color(0xFF10B981).withValues(alpha: 0.2)
            : Colors.white.withValues(alpha: 0.06));
    final border = active
        ? ShamiitPalette.cyan
        : (completed ? const Color(0xFF10B981) : Colors.white24);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 10,
              backgroundColor: completed
                  ? const Color(0xFF10B981)
                  : (active ? Colors.white : Colors.white24),
              child: completed
                  ? const Icon(Icons.check, size: 13, color: Colors.white)
                  : Text(
                      '$number',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: active ? ShamiitPalette.navy : Colors.white,
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: ShamiitPalette.sans(
                fontSize: 12.5,
                fontWeight: active || completed ? FontWeight.w700 : FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LeftShowcasePanel extends StatelessWidget {
  final String heroTitle;
  final String heroSubtitle;
  final bool compact;
  final String? appCode;
  final VoidCallback? onStartFresh;

  const _LeftShowcasePanel({
    required this.heroTitle,
    required this.heroSubtitle,
    this.compact = false,
    this.appCode,
    this.onStartFresh,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 24),
      decoration: BoxDecoration(
        color: ShamiitPalette.navyCard.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: ShamiitPalette.violet.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: ShamiitPalette.violet.withValues(alpha: 0.14),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: ShamiitPalette.violet.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.verified_user_rounded,
                    size: 14, color: ShamiitPalette.cyan),
                const SizedBox(width: 6),
                Text(
                  'EDUSHAMIIT ERP ECOSYSTEM',
                  style: ShamiitPalette.sans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: ShamiitPalette.cyan,
                    letterSpacing: 0.9,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            heroTitle,
            style: ShamiitPalette.sans(
              fontSize: compact ? 20 : 24,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            heroSubtitle,
            style: ShamiitPalette.sans(
              fontSize: 13,
              color: Colors.white70,
              height: 1.5,
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/images/product_edushamiit_erp_3d.jpg',
                height: 165,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  height: 130,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        ShamiitPalette.violet.withValues(alpha: 0.35),
                        ShamiitPalette.cyan.withValues(alpha: 0.2),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(
                    child: Icon(Icons.hub_rounded,
                        size: 52, color: ShamiitPalette.cyan),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const _ShowcaseBenefitRow(
              icon: Icons.bolt_rounded,
              title: 'Instant Digital KYC & OTP Verification',
              sub: 'Masked Aadhaar & PAN tokenization with zero document leaks',
            ),
            const _ShowcaseBenefitRow(
              icon: Icons.public_rounded,
              title: 'Exclusive Territory Protection',
              sub: 'Real-time database lock checks across India & International zones',
            ),
            const _ShowcaseBenefitRow(
              icon: Icons.account_balance_wallet_rounded,
              title: 'Self-Funded or Partner Loan Track',
              sub: 'Instant UPI/Razorpay activation or tracked credit desk financing',
            ),
            const _ShowcaseBenefitRow(
              icon: Icons.support_agent_rounded,
              title: 'Dedicated Academy & Launch Playbook',
              sub: 'Automated Partner Portal provisioning & Priority HQ escalation',
            ),
          ],
          if (appCode != null && appCode!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Active Draft Reference',
                          style: ShamiitPalette.sans(
                              fontSize: 11, color: Colors.white60),
                        ),
                        Text(
                          appCode!,
                          style: ShamiitPalette.sans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: ShamiitPalette.cyan,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onStartFresh != null)
                    TextButton(
                      onPressed: onStartFresh,
                      child: const Text(
                        'New Draft',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShowcaseBenefitRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  const _ShowcaseBenefitRow({
    required this.icon,
    required this.title,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: ShamiitPalette.violet.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: ShamiitPalette.cyan),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ShamiitPalette.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  sub,
                  style: ShamiitPalette.sans(
                    fontSize: 11.5,
                    color: Colors.white60,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
