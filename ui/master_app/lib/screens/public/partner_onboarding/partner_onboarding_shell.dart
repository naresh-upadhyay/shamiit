import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/shamiit_design_tokens.dart';
import '../widgets/shamiit_public_scaffold.dart';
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
  final String activeNav;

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
    this.activeNav = 'partner_program',
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isDesktop = w >= 1020;
    final isMobile = w < 680;
    final sess = PartnerOnboardingSession.instance;

    return Scaffold(
      backgroundColor: const Color(0xFF04081A),
      body: Stack(
          children: [
            // Cosmic top-left & top-right ambient radial glows + glowing 3D horizon wave
            Positioned(
              top: -150,
              left: -120,
              child: Container(
                width: 560,
                height: 560,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF6D28D9).withValues(alpha: 0.44),
                      const Color(0xFF4C1D95).withValues(alpha: 0.16),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -130,
              right: -120,
              child: Container(
                width: 560,
                height: 560,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF2563EB).withValues(alpha: 0.36),
                      const Color(0xFF06B6D4).withValues(alpha: 0.12),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 56,
              left: 0,
              right: 0,
              height: 175,
              child: IgnorePointer(
                child: CustomPaint(painter: PartnerHeroWavePainter()),
              ),
            ),
            Column(
              children: [
                PartnerPortalHeaderBar(
                  isMobile: isMobile,
                  activeNav: activeNav,
                ),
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
                            hasActiveDraft: (sess.applicationId ?? '').isNotEmpty,
                            sess: sess,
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
                        const SizedBox(height: 24),
                        footer ??
                            ShamiitPublicFooter(
                              activeNav: activeNav,
                              floatingChatSpacer: false,
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
      ),
    );
  }
}

/// Shared top navigation bar across EduSHAMIIT Features, Partner Program & Onboarding.
/// Uses the canonical SHAMIIT® company brand mark & legal name consistently with ShamiitPublicScaffold.
class PartnerPortalHeaderBar extends StatelessWidget {
  final bool isMobile;
  final String activeNav; // 'features' | 'partner_program' | 'resources'

  const PartnerPortalHeaderBar({
    super.key,
    required this.isMobile,
    this.activeNav = 'partner_program',
  });

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final compactNav = isMobile || screenW < 920;
    return Container(
      height: 72,
      decoration: BoxDecoration(
        color: ShamiitPalette.navy.withValues(alpha: 0.97),
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withValues(alpha: 0.09),
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compactNav ? 14 : 36),
              child: Row(
                children: [
                  if (compactNav) ...[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          onTap: () => shamiitSmartNavigate(context, '/'),
                          borderRadius: BorderRadius.circular(10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const ShamiitBrandMark(size: 36),
                              const SizedBox(width: 10),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                    maxWidth: screenW >= 660 ? 200 : 135),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'SHAMIIT',
                                            overflow: TextOverflow.ellipsis,
                                            style: ShamiitPalette.sans(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                              height: 1.05,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '®',
                                          style: ShamiitPalette.sans(
                                            fontSize: 10,
                                            color: Colors.white70,
                                            height: 1,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (screenW >= 660)
                                      Text(
                                        'Shami Innovation and Technologies LLP',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ShamiitPalette.sans(
                                          fontSize: 9.8,
                                          color: Colors.white
                                              .withValues(alpha: 0.72),
                                          height: 1.2,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      color: const Color(0xFF101735),
                      offset: const Offset(0, 40),
                      tooltip: 'Browse Menu',
                      onSelected: (r) => shamiitSmartNavigate(context, r),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: '/edushamiit-features',
                          child: Text('Features',
                              style: TextStyle(color: Colors.white)),
                        ),
                        PopupMenuItem(
                          value: '/partner/onboarding/personal-details',
                          child: Text('Start Onboarding',
                              style: TextStyle(color: Colors.white)),
                        ),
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
                          value: '/partner-program',
                          child: Text('Partner Program',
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
                            horizontal: 8, vertical: 6),
                        child: Icon(
                          Icons.menu_rounded,
                          size: 22,
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                  ] else ...[
                    InkWell(
                      onTap: () => shamiitSmartNavigate(context, '/'),
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const ShamiitBrandMark(size: 36),
                          const SizedBox(width: 10),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 215),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'SHAMIIT',
                                        overflow: TextOverflow.ellipsis,
                                        style: ShamiitPalette.sans(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          height: 1.05,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '®',
                                      style: ShamiitPalette.sans(
                                        fontSize: 10,
                                        color: Colors.white70,
                                        height: 1,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  'Shami Innovation and Technologies LLP',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ShamiitPalette.sans(
                                    fontSize: 9.8,
                                    color: Colors.white.withValues(alpha: 0.72),
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Container(
                      width: 1,
                      height: 26,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.center,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _TopNavItem(
                                label: 'Features',
                                active: activeNav == 'features',
                                onTap: () => shamiitSmartNavigate(
                                    context, '/edushamiit-features'),
                              ),
                              _TopNavItem(
                                label: 'Start Onboarding',
                                active: activeNav == 'onboarding' ||
                                    activeNav == 'partner_program',
                                onTap: () => shamiitSmartNavigate(context,
                                    '/partner/onboarding/personal-details'),
                              ),
                              PopupMenuButton<String>(
                                color: const Color(0xFF101735),
                                offset: const Offset(0, 40),
                                onSelected: (r) =>
                                    shamiitSmartNavigate(context, r),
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
                                    value: '/partner-program',
                                    child: Text('Partner Program',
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
                                        style:
                                            TextStyle(color: Colors.white70)),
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
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: Colors.white70,
                                      ),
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
                    onPressed: () =>
                        shamiitSmartNavigate(context, '/login'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.25)),
                      padding: EdgeInsets.symmetric(
                        horizontal: compactNav ? 12 : 20,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Login',
                      style: ShamiitPalette.sans(
                        fontSize: compactNav ? 12 : 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopNavItem extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _TopNavItem({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (active) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1B4B).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.65),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7C3AED).withValues(alpha: 0.35),
              blurRadius: 12,
            ),
          ],
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
            child: Text(
              label,
              style: ShamiitPalette.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }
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
  final bool hasActiveDraft;
  final PartnerOnboardingSession? sess;
  final bool isMobile;

  const _ReferenceStepper({
    required this.currentStep,
    required this.completedSteps,
    this.hasActiveDraft = false,
    this.sess,
    required this.isMobile,
  });

  static const _steps = [
    (1, 'Personal / Business\nDetails', '/partner/onboarding/personal-details'),
    (2, 'Financial\nDetails', '/partner/onboarding/financial-details'),
    (3, 'Zone\nSelection', '/partner/onboarding/zone-selection'),
    (4, 'Payment &\nActivation', '/partner/onboarding/payment'),
  ];

  bool _isStepCompleted(int step) {
    final s = sess;
    if (s != null && s.application.isNotEmpty) {
      switch (step) {
        case 1:
          return s.isStep1Complete;
        case 2:
          return s.isStep2Complete;
        case 3:
          return s.isStep3Complete;
        case 4:
          return s.isStep4Complete;
      }
    }
    return completedSteps >= step || currentStep > step;
  }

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
                  completed: _isStepCompleted(_steps[i].$1),
                  useEmeraldFirstCheck: i == 0 && _isStepCompleted(1),
                  onTap: () {
                    if (hasActiveDraft ||
                        _steps[i].$1 <= math.max(currentStep, completedSteps)) {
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
                        gradient: _isStepCompleted(i + 1)
                            ? const LinearGradient(
                                colors: [Color(0xFF7C3AED), Color(0xFF22D3EE)],
                              )
                            : null,
                        color: _isStepCompleted(i + 1)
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
    final borderColor = completed
        ? (useEmeraldFirstCheck
            ? const Color(0xFF6EE7B7)
            : const Color(0xFFD8B4FE))
        : (active
            ? const Color(0xFFD8B4FE)
            : Colors.white.withValues(alpha: 0.25));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 82,
        child: Column(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: (completed || active)
                    ? RadialGradient(
                        center: const Alignment(-0.35, -0.35),
                        radius: 1.0,
                        colors: useEmeraldFirstCheck && completed
                            ? const [
                                Color(0xFF6EE7B7),
                                Color(0xFF10B981),
                                Color(0xFF047857),
                              ]
                            : const [
                                Color(0xFFC084FC),
                                Color(0xFF7C3AED),
                                Color(0xFF4C1D95),
                              ],
                      )
                    : const RadialGradient(
                        center: Alignment(-0.3, -0.3),
                        colors: [
                          Color(0xFF232C5C),
                          Color(0xFF0E1436),
                        ],
                      ),
                border: Border.all(color: borderColor, width: 1.6),
                boxShadow: (active || completed)
                    ? [
                        BoxShadow(
                          color: (useEmeraldFirstCheck && completed
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF8B5CF6))
                              .withValues(alpha: 0.7),
                          blurRadius: 16,
                          spreadRadius: 1.5,
                        ),
                      ]
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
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
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0D0A2E),
            Color(0xFF141145),
            Color(0xFF281263),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF8B5CF6).withValues(alpha: 0.58),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.34),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 24,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Stack(
          children: [
            if (!compact)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 88,
                child: CustomPaint(painter: _BottomCardWavePainter()),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!compact) const _GlowingLaptopHero(height: 192),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 16 : 20,
                    compact ? 16 : 8,
                    compact ? 16 : 20,
                    compact ? 16 : 20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF171347).withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFF22D3EE)
                                .withValues(alpha: 0.35)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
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
                                const SizedBox(height: 2),
                                SelectableText(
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
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: Colors.white
                                          .withValues(alpha: 0.18)),
                                ),
                                child: Text(
                                  'Reset',
                                  style: ShamiitPalette.sans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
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
            width: 39,
            height: 39,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF6D28D9).withValues(alpha: 0.55),
                  const Color(0xFF1E1B4B).withValues(alpha: 0.85),
                ],
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: const Color(0xFFC084FC).withValues(alpha: 0.62),
                width: 1.15,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF7C3AED).withValues(alpha: 0.42),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(icon, size: 19, color: const Color(0xFFE9D5FF)),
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
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0C0A2D),
            Color(0xFF151644),
            Color(0xFF28125C),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF8B5CF6).withValues(alpha: 0.52),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.3),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!compact) const _GlowingLaptopHero(height: 162),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
            ),
          ],
        ),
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

/// Studio 3D Isometric Stacked Glass Brand Icon (`partner_brand_stack_3d.jpg`).
class PartnerBrandStack3DLogo extends StatelessWidget {
  final double size;
  const PartnerBrandStack3DLogo({super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.45),
            blurRadius: 12,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          'assets/images/partner_brand_stack_3d.jpg',
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7C3AED), Color(0xFF06B6D4)],
              ),
            ),
            child: const Icon(Icons.layers_rounded,
                size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Photorealistic 3D Isometric Neon Laptop + Floating Glass Tiles (`partner_hero_laptop_3d.jpg`)
/// seamlessly blended into the cosmic left showcase panel.
class _GlowingLaptopHero extends StatelessWidget {
  final double height;
  const _GlowingLaptopHero({this.height = 192});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/partner_hero_laptop_3d.jpg',
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (_, __, ___) => const ColoredBox(
              color: Color(0xFF141145),
              child: Center(
                child: Icon(
                  Icons.laptop_mac_rounded,
                  size: 64,
                  color: Color(0xFF22D3EE),
                ),
              ),
            ),
          ),
          // Smooth bottom + soft radial edge feathering so the render melts seamlessly into the sidebar
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.0, -0.08),
                  radius: 0.92,
                  stops: [0.55, 0.85, 1.0],
                  colors: [
                    Colors.transparent,
                    Color(0x66120F3E),
                    Color(0xFF110F3C),
                  ],
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.65, 1.0],
                  colors: [
                    Colors.transparent,
                    Colors.transparent,
                    Color(0xFF141145),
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

class PartnerHeroWavePainter extends CustomPainter {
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
