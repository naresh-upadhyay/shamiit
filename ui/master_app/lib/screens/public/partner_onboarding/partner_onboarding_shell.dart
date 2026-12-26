import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/shamiit_design_tokens.dart';
import 'partner_onboarding_state.dart';

/// Shared cosmic-indigo Partner Portal shell matching the EduSHAMIIT ERP
/// Partner Onboarding UI reference designs 1:1 across Desktop, Tablet & Mobile.
class PartnerOnboardingShell extends StatelessWidget {
  final int currentStep; // 1..4 for Wizard/Outcome, 0 for Tracker
  final int completedSteps; // Steps <= completedSteps render green/violet checkmarks
  final String pageTitlePrefix;
  final String pageTitleGradient;
  final String pageSubtitle;
  final Widget child;
  final bool showStepBar;
  final bool showLeftShowcase;
  final bool isTrackerSidebar;
  final String? heroSubtitle;
  final Widget? footer;
  final VoidCallback? onStartFresh;

  const PartnerOnboardingShell({
    super.key,
    required this.currentStep,
    this.completedSteps = 0,
    this.pageTitlePrefix = 'EduSHAMIIT ERP ',
    this.pageTitleGradient = 'Partner Onboarding',
    this.pageSubtitle =
        'Join the EduSHAMIIT ERP partner network and grow your business with a trusted education platform.',
    required this.child,
    this.showStepBar = true,
    this.showLeftShowcase = true,
    this.isTrackerSidebar = false,
    this.heroSubtitle,
    this.footer,
    this.onStartFresh,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isDesktop = w >= 1020;
    final isMobile = w < 680;
    final sess = PartnerOnboardingSession.instance;

    return Scaffold(
      backgroundColor: const Color(0xFF04081A),
      body: SelectionArea(
        child: Stack(
          children: [
            // Cosmic top-left & top-right ambient radial glows matching reference screenshots
            Positioned(
              top: -160,
              left: -120,
              child: Container(
                width: 520,
                height: 520,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF5B21B6).withValues(alpha: 0.34),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -140,
              right: -120,
              child: Container(
                width: 520,
                height: 520,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF1D4ED8).withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            if (isTrackerSidebar)
              Positioned(
                top: 90,
                left: 0,
                right: 0,
                height: 160,
                child: CustomPaint(painter: _HeroWavePainter()),
              ),
            Column(
              children: [
                _ReferenceHeaderBar(isMobile: isMobile),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      children: [
                        // Centered Hero Title & Subtitle
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            isMobile ? 16 : 28,
                            isMobile ? 18 : 22,
                            isMobile ? 16 : 28,
                            isMobile ? 12 : 16,
                          ),
                          child: Column(
                            children: [
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    pageTitlePrefix,
                                    textAlign: TextAlign.center,
                                    style: ShamiitPalette.serif(
                                      fontSize: isMobile ? 24 : 33,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                  ShaderMask(
                                    shaderCallback: (rect) => const LinearGradient(
                                      colors: [
                                        Color(0xFFA855F7),
                                        Color(0xFF6366F1),
                                        Color(0xFF22D3EE),
                                      ],
                                    ).createShader(rect),
                                    child: Text(
                                      pageTitleGradient,
                                      textAlign: TextAlign.center,
                                      style: ShamiitPalette.serif(
                                        fontSize: isMobile ? 24 : 33,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                heroSubtitle ?? pageSubtitle,
                                textAlign: TextAlign.center,
                                style: ShamiitPalette.sans(
                                  fontSize: isMobile ? 12.5 : 14,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (showStepBar) ...[
                          _ReferenceStepper(
                            currentStep: currentStep,
                            completedSteps: completedSteps,
                            isMobile: isMobile,
                          ),
                          const SizedBox(height: 18),
                        ],
                        Center(
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 1320),
                            padding: EdgeInsets.fromLTRB(
                              isMobile ? 12 : 26,
                              0,
                              isMobile ? 12 : 26,
                              28,
                            ),
                            child: !showLeftShowcase
                                ? child
                                : (isDesktop
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            width: isTrackerSidebar ? 236 : 272,
                                            child: isTrackerSidebar
                                                ? _TrackerSidebarPanel(
                                                    appCode:
                                                        sess.loanReference ??
                                                            sess.applicationCode,
                                                  )
                                                : _LeftBecomePartnerCard(
                                                    appCode:
                                                        sess.applicationCode,
                                                    onStartFresh: onStartFresh,
                                                  ),
                                          ),
                                          const SizedBox(width: 20),
                                          Expanded(child: child),
                                        ],
                                      )
                                    : Column(
                                        children: [
                                          if (isTrackerSidebar)
                                            _TrackerSidebarPanel(
                                              compact: true,
                                              appCode: sess.loanReference ??
                                                  sess.applicationCode,
                                            )
                                          else
                                            _LeftBecomePartnerCard(
                                              compact: true,
                                              appCode: sess.applicationCode,
                                              onStartFresh: onStartFresh,
                                            ),
                                          const SizedBox(height: 16),
                                          child,
                                        ],
                                      )),
                          ),
                        ),
                        if (footer != null) ...[
                          const SizedBox(height: 24),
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

class _ReferenceHeaderBar extends StatelessWidget {
  final bool isMobile;
  const _ReferenceHeaderBar({required this.isMobile});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: const Color(0xFF060B24).withValues(alpha: 0.96),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 28),
      child: Row(
        children: [
          if (isMobile)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: () => shamiitSmartNavigate(context, '/partner-program'),
                  borderRadius: BorderRadius.circular(10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF7C3AED), Color(0xFF06B6D4)],
                          ),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(Icons.layers_rounded,
                            size: 18, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'EduSHAMIIT ERP®',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ShamiitPalette.sans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            InkWell(
              onTap: () => shamiitSmartNavigate(context, '/partner-program'),
              borderRadius: BorderRadius.circular(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF7C3AED), Color(0xFF06B6D4)],
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.layers_rounded,
                        size: 20, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'EduSHAMIIT ERP®',
                        style: ShamiitPalette.sans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'A Complete Education Management Platform',
                        style: ShamiitPalette.sans(
                          fontSize: 10,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            Container(width: 1, height: 24, color: Colors.white12),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.center,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _TopNavText(
                        label: 'Features',
                        onTap: () =>
                            shamiitSmartNavigate(context, '/edushamiit'),
                      ),
                      _TopNavText(
                        label: 'Plans',
                        onTap: () =>
                            shamiitSmartNavigate(context, '/partner-program'),
                      ),
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1B4B).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0xFF6366F1)
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: InkWell(
                          onTap: () =>
                              shamiitSmartNavigate(context, '/partner-program'),
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 7),
                            child: Text(
                              'Partner Program',
                              style: ShamiitPalette.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        color: const Color(0xFF101735),
                        offset: const Offset(0, 40),
                        onSelected: (r) => shamiitSmartNavigate(context, r),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: '/partner/application/track',
                            child: Text('Track Application Status',
                                style: TextStyle(color: Colors.white)),
                          ),
                          PopupMenuItem(
                            value: '/partner/activate',
                            child: Text('Verify Invitation Token',
                                style: TextStyle(color: Colors.white)),
                          ),
                          PopupMenuItem(
                            value: '/faq',
                            child: Text('Partner FAQs',
                                style: TextStyle(color: Colors.white)),
                          ),
                          PopupMenuItem(
                            value: '/',
                            child: Text('Back to SHAMIIT.com',
                                style: TextStyle(color: Colors.white70)),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Resources',
                                style: ShamiitPalette.sans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(width: 3),
                              const Icon(Icons.keyboard_arrow_down_rounded,
                                  size: 16, color: Colors.white70),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () => shamiitSmartNavigate(context, '/partner/login'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.04),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 10 : 18,
                vertical: 10,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Login',
              style: ShamiitPalette.sans(
                fontSize: isMobile ? 12 : 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          SizedBox(width: isMobile ? 6 : 10),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF06B6D4)],
              ),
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
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 10 : 16,
                  vertical: 10,
                ),
              ),
              child: Text(
                isMobile ? 'Start →' : 'Start Onboarding →',
                style: TextStyle(
                  fontSize: isMobile ? 12 : 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopNavText extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _TopNavText({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        child: Text(
          label,
          style: ShamiitPalette.sans(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
      ),
    );
  }
}

class _ReferenceStepper extends StatelessWidget {
  final int currentStep;
  final int completedSteps;
  final bool isMobile;

  const _ReferenceStepper({
    required this.currentStep,
    required this.completedSteps,
    required this.isMobile,
  });

  static const _steps = [
    (1, 'Personal / Business\nDetails', '/partner/onboarding/personal-details'),
    (2, 'Financial\nDetails', '/partner/onboarding/financial-details'),
    (3, 'Zone\nSelection', '/partner/onboarding/zone-selection'),
    (4, 'Payment &\nActivation', '/partner/onboarding/payment'),
  ];

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < _steps.length; i++) ...[
                _StepperNode(
                  number: _steps[i].$1,
                  label: _steps[i].$2,
                  active: currentStep == _steps[i].$1,
                  completed: completedSteps >= _steps[i].$1 ||
                      currentStep > _steps[i].$1,
                  useEmeraldFirstCheck: i == 0 && currentStep == 2,
                  onTap: () {
                    if (_steps[i].$1 <= math.max(currentStep, completedSteps)) {
                      context.go(_steps[i].$3);
                    }
                  },
                ),
                if (i < _steps.length - 1)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(top: 17),
                      height: 2.2,
                      decoration: BoxDecoration(
                        gradient: (completedSteps > i + 1 ||
                                currentStep > i + 1)
                            ? const LinearGradient(
                                colors: [Color(0xFF7C3AED), Color(0xFF22D3EE)],
                              )
                            : null,
                        color: (completedSteps > i + 1 || currentStep > i + 1)
                            ? null
                            : Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StepperNode extends StatelessWidget {
  final int number;
  final String label;
  final bool active;
  final bool completed;
  final bool useEmeraldFirstCheck;
  final VoidCallback onTap;

  const _StepperNode({
    required this.number,
    required this.label,
    required this.active,
    required this.completed,
    required this.useEmeraldFirstCheck,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fill = completed
        ? (useEmeraldFirstCheck
            ? const Color(0xFF10B981)
            : const Color(0xFF7C3AED))
        : (active ? const Color(0xFF7C3AED) : const Color(0xFF121A3A));
    final borderColor = completed
        ? (useEmeraldFirstCheck
            ? const Color(0xFF34D399)
            : const Color(0xFFC084FC))
        : (active
            ? const Color(0xFFC084FC)
            : Colors.white.withValues(alpha: 0.25));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 82,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: Border.all(color: borderColor, width: 1.8),
                boxShadow: (active || completed)
                    ? [
                        BoxShadow(
                          color: (useEmeraldFirstCheck
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF8B5CF6))
                              .withValues(alpha: 0.65),
                          blurRadius: 14,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Center(
                child: completed
                    ? const Icon(Icons.check_rounded,
                        size: 18, color: Colors.white)
                    : Text(
                        '$number',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: ShamiitPalette.sans(
                fontSize: 10.5,
                height: 1.25,
                fontWeight: active || completed
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: active || completed
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Glowing 3D Laptop Hero Widget + Become an EduSHAMIIT ERP Partner Left Card
class _LeftBecomePartnerCard extends StatelessWidget {
  final bool compact;
  final String? appCode;
  final VoidCallback? onStartFresh;

  const _LeftBecomePartnerCard({
    this.compact = false,
    this.appCode,
    this.onStartFresh,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF111338),
            Color(0xFF161346),
            Color(0xFF281260),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.55),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          children: [
            if (!compact)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 80,
                child: CustomPaint(painter: _BottomCardWavePainter()),
              ),
            Padding(
              padding: EdgeInsets.all(compact ? 16 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact) ...[
                    const _GlowingLaptopHero(height: 162),
                    const SizedBox(height: 10),
                  ],
                  RichText(
                    text: TextSpan(
                      style: ShamiitPalette.serif(
                        fontSize: compact ? 20 : 25,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.15,
                      ),
                      children: const [
                        TextSpan(text: 'Become an\nEduSHAMIIT ERP\n'),
                        TextSpan(
                          text: 'Partner',
                          style: TextStyle(color: Color(0xFFA855F7)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Onboard as an authorized partner and bring a powerful education ERP solution to schools, colleges and institutions in your region.',
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      color: Colors.white.withValues(alpha: 0.8),
                      height: 1.45,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 20),
                    const _RefBenefitRow(
                      icon: Icons.rocket_launch_outlined,
                      title: 'Grow Your Business',
                      sub: 'with a proven product',
                    ),
                    const _RefBenefitRow(
                      icon: Icons.layers_outlined,
                      title: 'Flexible Plans',
                      sub: 'for different business goals',
                    ),
                    const _RefBenefitRow(
                      icon: Icons.verified_user_outlined,
                      title: 'Dedicated Zone Options',
                      sub: 'with focused market support',
                    ),
                    const _RefBenefitRow(
                      icon: Icons.bar_chart_rounded,
                      title: 'Partner Support',
                      sub: 'onboarding, training and assistance',
                    ),
                  ],
                  if (appCode != null && appCode!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saved Draft ID',
                                  style: ShamiitPalette.sans(
                                      fontSize: 10, color: Colors.white60),
                                ),
                                Text(
                                  appCode!,
                                  style: ShamiitPalette.sans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF22D3EE),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (onStartFresh != null)
                            InkWell(
                              onTap: onStartFresh,
                              child: Text(
                                'Reset',
                                style: ShamiitPalette.sans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RefBenefitRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  const _RefBenefitRow({
    required this.icon,
    required this.title,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF6D28D9).withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFFA855F7).withValues(alpha: 0.45),
              ),
            ),
            child: Icon(icon, size: 19, color: const Color(0xFFD8B4FE)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ShamiitPalette.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                Text(
                  sub,
                  style: ShamiitPalette.sans(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.68),
                    height: 1.25,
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

/// Tracker Left Navigation Sidebar matching `EduSHAMIIT Partner Application Tracker.png` 1:1.
class _TrackerSidebarPanel extends StatelessWidget {
  final bool compact;
  final String? appCode;
  const _TrackerSidebarPanel({this.compact = false, this.appCode});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0E1334),
            Color(0xFF151644),
            Color(0xFF28125C),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact) ...[
            const _GlowingLaptopHero(height: 138),
            const SizedBox(height: 12),
          ],
          Text(
            'Partner Onboarding',
            style: ShamiitPalette.sans(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          _TrackerSideNavTile(
            icon: Icons.groups_outlined,
            label: 'Start Onboarding',
            active: false,
            onTap: () => shamiitSmartNavigate(
              context,
              '/partner/onboarding/personal-details',
            ),
          ),
          const SizedBox(height: 8),
          _TrackerSideNavTile(
            icon: Icons.manage_search_rounded,
            label: 'Track Application Status',
            active: true,
            onTap: () =>
                shamiitSmartNavigate(context, '/partner/application/track'),
          ),
          const SizedBox(height: 8),
          _TrackerSideNavTile(
            icon: Icons.help_outline_rounded,
            label: 'Help & Support',
            active: false,
            onTap: () => shamiitSmartNavigate(context, '/contact'),
          ),
          if (!compact) ...[
            const SizedBox(height: 36),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.headset_mic_outlined,
                          size: 18, color: Color(0xFFA855F7)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Need Assistance?',
                          style: ShamiitPalette.sans(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Our partner success team is here to help you.',
                    style: ShamiitPalette.sans(
                        fontSize: 11.5, color: Colors.white70),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () =>
                          shamiitSmartNavigate(context, '/contact'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.28)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Contact Support →',
                          style: TextStyle(fontSize: 12)),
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

class _TrackerSideNavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TrackerSideNavTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  colors: [Color(0xFF7C3AED), Color(0xFF2563EB)],
                )
              : null,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
                    blurRadius: 12,
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: Colors.white),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                label,
                style: ShamiitPalette.sans(
                  fontSize: 12.2,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? Colors.white : Colors.white70,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Futuristic 3D Laptop + S Logo + 3 Floating Glass Icon Cards + Ring Glow.
class _GlowingLaptopHero extends StatelessWidget {
  final double height;
  const _GlowingLaptopHero({this.height = 162});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Neon ellipse base ring
          Positioned(
            bottom: 8,
            child: Container(
              width: 190,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0xFF22D3EE).withValues(alpha: 0.55),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
                    blurRadius: 24,
                    spreadRadius: 4,
                  ),
                ],
              ),
            ),
          ),
          // Glowing Laptop Lid + Base
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.001)
                  ..rotateY(-0.14),
                child: Container(
                  width: 112,
                  height: height * 0.52,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF6D28D9),
                        Color(0xFF3B82F6),
                        Color(0xFF0F172A),
                      ],
                    ),
                    border: Border.all(
                      color: const Color(0xFF22D3EE),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF22D3EE).withValues(alpha: 0.4),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: const Center(
                    child: ShamiitBrandMark(size: 40),
                  ),
                ),
              ),
              Container(
                width: 126,
                height: 11,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF22D3EE), Color(0xFF8B5CF6)],
                  ),
                ),
              ),
            ],
          ),
          // Floating icon tiles (top-left group, top-right handshake, bottom-right chart)
          const Positioned(
            top: 14,
            left: 12,
            child: _FloatingHeroBadge(icon: Icons.groups_rounded),
          ),
          const Positioned(
            top: 18,
            right: 12,
            child: _FloatingHeroBadge(icon: Icons.handshake_outlined),
          ),
          const Positioned(
            bottom: 22,
            right: 20,
            child: _FloatingHeroBadge(icon: Icons.bar_chart_rounded, small: true),
          ),
        ],
      ),
    );
  }
}

class _FloatingHeroBadge extends StatelessWidget {
  final IconData icon;
  final bool small;
  const _FloatingHeroBadge({required this.icon, this.small = false});

  @override
  Widget build(BuildContext context) {
    final s = small ? 34.0 : 40.0;
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        color: const Color(0xFF312E81).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF22D3EE).withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Icon(icon, size: small ? 18 : 21, color: Colors.white),
    );
  }
}

class _HeroWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..shader = LinearGradient(
        colors: [
          const Color(0xFF7C3AED).withValues(alpha: 0.28),
          const Color(0xFF22D3EE).withValues(alpha: 0.22),
          const Color(0xFF7C3AED).withValues(alpha: 0.28),
        ],
      ).createShader(Offset.zero & size)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (var i = 0; i < 4; i++) {
      final path = Path()..moveTo(0, size.height * (0.4 + i * 0.1));
      path.cubicTo(
        size.width * 0.3,
        size.height * (0.1 + i * 0.12),
        size.width * 0.7,
        size.height * (0.85 - i * 0.1),
        size.width,
        size.height * (0.35 + i * 0.08),
      );
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BottomCardWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF22D3EE).withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (var i = 0; i < 6; i++) {
      final path = Path()..moveTo(0, size.height * (0.3 + i * 0.12));
      path.quadraticBezierTo(
        size.width * 0.48,
        size.height * (i.isEven ? 0.05 : 0.95),
        size.width,
        size.height * (0.45 + i * 0.08),
      );
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
