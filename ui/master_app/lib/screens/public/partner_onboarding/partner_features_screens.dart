import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shamiit_core/services/master_api_service.dart';

import '../widgets/shamiit_design_tokens.dart';
import 'partner_features_data.dart';
import 'partner_onboarding_shell.dart';

/// Public interactive EduSHAMIIT ERP Feature Showcase (`/features` and `/features/:slug`).
///
/// Mirrors the cosmic-indigo + glowing 3D laptop showcase and crisp white bento grid
/// across All Features and all 7 module detail dashboards with desktop, tablet, and mobile parity.
class PartnerFeaturesScreen extends StatefulWidget {
  final String moduleSlug; // 'all' or any slug in EduFeatureCatalog.modules

  const PartnerFeaturesScreen({
    super.key,
    this.moduleSlug = 'all',
  });

  @override
  State<PartnerFeaturesScreen> createState() => _PartnerFeaturesScreenState();
}

class _PartnerFeaturesScreenState extends State<PartnerFeaturesScreen> {
  EduFeatureModule? get _activeModule =>
      widget.moduleSlug == 'all' ? null : EduFeatureCatalog.bySlug(widget.moduleSlug);

  void _openModule(String slug) {
    final target = slug == 'all' ? '/features' : '/features/$slug';
    shamiitSmartNavigate(context, target);
  }

  void _openDemoDialog({String? initialTopic}) {
    final topic = initialTopic ?? _activeModule?.navLabel ?? 'EduSHAMIIT ERP Suite';
    showDialog<void>(
      context: context,
      builder: (_) => _RequestDemoDialog(initialTopic: topic),
    );
  }

  void _openOverviewDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => _WatchOverviewDialog(
        activeModule: _activeModule,
        onRequestDemo: () {
          Navigator.of(context).pop();
          _openDemoDialog();
        },
        onExploreModule: (slug) {
          Navigator.of(context).pop();
          _openModule(slug);
        },
      ),
    );
  }

  void _openAllModulesDirectory() {
    showDialog<void>(
      context: context,
      builder: (_) => _DirectoryPreviewDialog(
        title: 'Complete EduSHAMIIT ERP Suite (25+ Modules)',
        subtitle:
            'Every academic, administrative, financial, transport, hostel, LMS, and integration capability included in one unified cloud platform.',
        items: EduFeatureCatalog.all25PlatformModules
            .map((m) => (Icons.check_circle_outline_rounded, m, 'Ready out of the box with role-based permissions & mobile support.'))
            .toList(),
        ctaLabel: 'Request Live Demo',
        onCta: () {
          Navigator.of(context).pop();
          _openDemoDialog();
        },
      ),
    );
  }

  void _handleBottomCta(EduFeatureModule module) {
    if (module.bottomCtaMode == 'reports') {
      showDialog<void>(
        context: context,
        builder: (_) => _DirectoryPreviewDialog(
          title: 'EduSHAMIIT Reports & Analytics Library',
          subtitle:
              'Schedule, filter, and export institutional dashboards in PDF, Excel, or CSV formats across single or multi-campus deployments.',
          items: module.bottomChips
              .map((c) => (
                    c.icon,
                    c.label.replaceAll('\n', ' '),
                    c.previewSummary ?? 'Real-time institutional KPI dashboard & drilldown export.',
                  ))
              .toList(),
          ctaLabel: 'Schedule Analytics Demo',
          onCta: () {
            Navigator.of(context).pop();
            _openDemoDialog(initialTopic: 'Reports & Analytics');
          },
        ),
      );
      return;
    }
    if (module.bottomCtaMode == 'integrations') {
      showDialog<void>(
        context: context,
        builder: (_) => _DirectoryPreviewDialog(
          title: 'EduSHAMIIT Ecosystem Connectors & APIs',
          subtitle:
              'Connect existing payment gateways, communication providers, SSO identity hubs, and LMS ecosystems securely.',
          items: module.bottomChips
              .map((c) => (
                    c.icon,
                    c.label.replaceAll('\n', ' '),
                    c.previewSummary ?? 'Enterprise API connector with audit logging.',
                  ))
              .toList(),
          ctaLabel: 'Discuss Technical Integration',
          onCta: () {
            Navigator.of(context).pop();
            _openDemoDialog(initialTopic: 'System & Integration');
          },
        ),
      );
      return;
    }
    _openDemoDialog(initialTopic: module.navLabel);
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final isMobile = w < 700;
    final isTablet = w >= 700 && w < 1080;
    final isDesktop = w >= 1080;
    final module = _activeModule;

    return Scaffold(
      backgroundColor: const Color(0xFF04081A),
      body: Stack(
        children: [
          // Deep cosmic purple/cyan ambient radials + glowing wireframe horizon waves
          Positioned(
            top: -140,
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
            top: -120,
            right: -110,
            child: Container(
              width: 540,
              height: 540,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF2563EB).withValues(alpha: 0.36),
                    const Color(0xFF06B6D4).withValues(alpha: 0.14),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 230,
            left: 0,
            right: 0,
            height: 220,
            child: IgnorePointer(
              child: CustomPaint(painter: PartnerHeroWavePainter()),
            ),
          ),
          Column(
            children: [
              PartnerPortalHeaderBar(
                isMobile: isMobile,
                activeNav: 'features',
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    children: [
                      // 1. COSMIC 3D HERO + 5-ITEM HIGHLIGHT STRIP
                      Center(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 1240),
                          padding: EdgeInsets.fromLTRB(
                            isMobile ? 14 : 28,
                            isMobile ? 20 : 28,
                            isMobile ? 14 : 28,
                            18,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeroRow(module, isMobile: isMobile, isTablet: isTablet),
                              const SizedBox(height: 18),
                              _HeroHighlightsBar(
                                highlights: module?.highlights ?? EduFeatureCatalog.allFeaturesHighlights,
                                isMobile: isMobile,
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 2. CRISP WHITE ELEVATED BENTO SHOWCASE CONTAINER
                      Center(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 1240),
                          margin: EdgeInsets.fromLTRB(
                            isMobile ? 10 : 24,
                            2,
                            isMobile ? 10 : 24,
                            28,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9F9FE),
                            borderRadius: BorderRadius.circular(isMobile ? 18 : 24),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.92),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C3AED).withValues(alpha: 0.28),
                                blurRadius: 38,
                                offset: const Offset(0, 14),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.42),
                                blurRadius: 28,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(isMobile ? 17 : 23),
                            child: Padding(
                              padding: EdgeInsets.all(isMobile ? 14 : 24),
                              child: module == null
                                  ? _buildAllFeaturesBody(
                                      isMobile: isMobile,
                                      isTablet: isTablet,
                                      isDesktop: isDesktop,
                                    )
                                  : _buildModuleDetailBody(
                                      module,
                                      isMobile: isMobile,
                                      isTablet: isTablet,
                                      isDesktop: isDesktop,
                                    ),
                            ),
                          ),
                        ),
                      ),

                      // 3. COMPACT PARTNER ECOSYSTEM FOOTER
                      _FeaturesCosmicFooter(isMobile: isMobile),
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

  Widget _buildHeroRow(
    EduFeatureModule? module, {
    required bool isMobile,
    required bool isTablet,
  }) {
    final leftCopy = _HeroCopyPanel(
      module: module,
      isMobile: isMobile,
      onAllFeaturesTap: () => _openModule('all'),
      onRequestDemo: () => _openDemoDialog(),
      onWatchOverview: _openOverviewDialog,
    );
    final right3D = _Hero3DVisualStage(
      assetPath: module?.heroAssetPath ?? EduFeatureCatalog.showcaseHeroAsset,
      fallbackIcon: module?.navIcon ?? Icons.laptop_mac_rounded,
      height: isMobile ? 225 : (isTablet ? 275 : 310),
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leftCopy,
          const SizedBox(height: 18),
          right3D,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(flex: 11, child: leftCopy),
        const SizedBox(width: 24),
        Expanded(flex: 10, child: right3D),
      ],
    );
  }

  Widget _buildAllFeaturesBody({
    required bool isMobile,
    required bool isTablet,
    required bool isDesktop,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Centered Section Title
        Column(
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Explore EduSHAMIIT ERP ',
                  textAlign: TextAlign.center,
                  style: ShamiitPalette.serif(
                    fontSize: isMobile ? 22 : 29,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF141838),
                    letterSpacing: -0.3,
                  ),
                ),
                ShaderMask(
                  shaderCallback: (rect) => const LinearGradient(
                    colors: [Color(0xFF6D28D9), Color(0xFF2563EB)],
                  ).createShader(rect),
                  child: Text(
                    'Features',
                    textAlign: TextAlign.center,
                    style: ShamiitPalette.serif(
                      fontSize: isMobile ? 22 : 29,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'A complete suite of modules to digitize academics, administration, finance, communication and more.',
              textAlign: TextAlign.center,
              style: ShamiitPalette.sans(
                fontSize: isMobile ? 12.5 : 14,
                color: const Color(0xFF475569),
              ),
            ),
          ],
        ),
        SizedBox(height: isMobile ? 16 : 22),

        // Sidebar + 4x2 Overview Grid + AI Banner
        if (isDesktop)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 242,
                child: _FeaturesSidebarCard(
                  activeSlug: 'all',
                  onSelectSlug: _openModule,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AllFeaturesGrid(
                      crossAxisCount: 4,
                      onExploreSlug: _openModule,
                    ),
                    const SizedBox(height: 16),
                    _AiPoweredBanner(
                      isMobile: false,
                      onSeeAll: _openAllModulesDirectory,
                    ),
                  ],
                ),
              ),
            ],
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FeaturesSidebarCard(
                activeSlug: 'all',
                compact: true,
                onSelectSlug: _openModule,
              ),
              const SizedBox(height: 16),
              _AllFeaturesGrid(
                crossAxisCount: isMobile ? 1 : 2,
                onExploreSlug: _openModule,
              ),
              const SizedBox(height: 16),
              _AiPoweredBanner(
                isMobile: isMobile,
                onSeeAll: _openAllModulesDirectory,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildModuleDetailBody(
    EduFeatureModule module, {
    required bool isMobile,
    required bool isTablet,
    required bool isDesktop,
  }) {
    final centerPanel = _ModuleCenterPanel(module: module, isMobile: isMobile);
    final benefitsCard = _BenefitsForInstitutionCard(benefits: module.benefits);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isDesktop)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 214,
                child: _FeaturesSidebarCard(
                  activeSlug: module.slug,
                  onSelectSlug: _openModule,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: centerPanel),
              const SizedBox(width: 16),
              SizedBox(width: 258, child: benefitsCard),
            ],
          )
        else ...[
          _FeaturesSidebarCard(
            activeSlug: module.slug,
            compact: true,
            onSelectSlug: _openModule,
          ),
          const SizedBox(height: 16),
          if (isTablet)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: centerPanel),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: benefitsCard),
              ],
            )
          else ...[
            centerPanel,
            const SizedBox(height: 16),
            benefitsCard,
          ],
        ],
        const SizedBox(height: 18),
        _ModuleBottomStrip(
          module: module,
          isMobile: isMobile,
          onChipTap: (chip) {
            if (chip.targetSlug != null && chip.targetSlug!.isNotEmpty) {
              _openModule(chip.targetSlug!);
            } else {
              _handleBottomCta(module);
            }
          },
          onCtaTap: () => _handleBottomCta(module),
        ),
      ],
    );
  }
}

class _HeroCopyPanel extends StatelessWidget {
  final EduFeatureModule? module;
  final bool isMobile;
  final VoidCallback onAllFeaturesTap;
  final VoidCallback onRequestDemo;
  final VoidCallback onWatchOverview;

  const _HeroCopyPanel({
    required this.module,
    required this.isMobile,
    required this.onAllFeaturesTap,
    required this.onRequestDemo,
    required this.onWatchOverview,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (module == null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF151748).withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.52),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF7C3AED).withValues(alpha: 0.28),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.school_outlined,
                    size: 15, color: Color(0xFFE9D5FF)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Powerful. Scalable. All-in-One.',
                    style: ShamiitPalette.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          RichText(
            text: TextSpan(
              style: ShamiitPalette.serif(
                fontSize: isMobile ? 28 : 42,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1.14,
              ),
              children: [
                const TextSpan(text: 'Comprehensive Features for\nModern '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      colors: [
                        Color(0xFFA855F7),
                        Color(0xFF6366F1),
                        Color(0xFF22D3EE),
                      ],
                    ).createShader(rect),
                    child: Text(
                      'Educational Institutions',
                      style: ShamiitPalette.serif(
                        fontSize: isMobile ? 28 : 42,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Everything you need to run, manage and grow your school, college or education group — on a single, integrated ERP platform.',
            style: ShamiitPalette.sans(
              fontSize: isMobile ? 13.5 : 15.5,
              color: Colors.white.withValues(alpha: 0.84),
              height: 1.55,
            ),
          ),
        ] else ...[
          // Breadcrumb: Home icon Features > Module
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              InkWell(
                onTap: onAllFeaturesTap,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.home_outlined,
                          size: 16, color: Colors.white70),
                      const SizedBox(width: 6),
                      Text(
                        'Features',
                        style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  size: 16, color: Colors.white54),
              Text(
                module!.navLabel,
                style: ShamiitPalette.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _Frosted3DHeroIconTile(icon: module!.navIcon),
              const SizedBox(width: 16),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: ShamiitPalette.serif(
                      fontSize: isMobile ? 25 : 37,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.12,
                    ),
                    children: [
                      TextSpan(text: module!.heroTitleWhite),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: ShaderMask(
                          shaderCallback: (rect) => const LinearGradient(
                            colors: [
                              Color(0xFFA855F7),
                              Color(0xFF6366F1),
                              Color(0xFF22D3EE),
                            ],
                          ).createShader(rect),
                          child: Text(
                            module!.heroTitleGradient,
                            style: ShamiitPalette.serif(
                              fontSize: isMobile ? 25 : 37,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            module!.heroSubtitle,
            style: ShamiitPalette.sans(
              fontSize: isMobile ? 13.5 : 15,
              color: Colors.white.withValues(alpha: 0.84),
              height: 1.55,
            ),
          ),
        ],
        const SizedBox(height: 22),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            _GlowingGradientActionButton(
              label: 'Request a Demo',
              onTap: onRequestDemo,
            ),
            OutlinedButton.icon(
              onPressed: onWatchOverview,
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: const Text('Watch Overview (2 min)'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor:
                    const Color(0xFF0E1438).withValues(alpha: 0.72),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.42)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                textStyle: ShamiitPalette.sans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Frosted 3D Neon Glass Tile beside Module Hero Title matching the screenshots.
class _Frosted3DHeroIconTile extends StatelessWidget {
  final IconData icon;
  const _Frosted3DHeroIconTile({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 66,
      height: 66,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF312E81),
            Color(0xFF1E1B4B),
            Color(0xFF0F1035),
          ],
        ),
        border: Border.all(
          color: const Color(0xFFA78BFA).withValues(alpha: 0.75),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8B5CF6).withValues(alpha: 0.52),
            blurRadius: 22,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(-2, -2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 4,
            left: 6,
            right: 6,
            height: 22,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.22),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Icon(icon, size: 32, color: const Color(0xFFE9D5FF)),
          ),
        ],
      ),
    );
  }
}

class _GlowingGradientActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _GlowingGradientActionButton({
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFA855F7), Color(0xFF6366F1), Color(0xFF22D3EE)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8B5CF6).withValues(alpha: 0.55),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(4, 2),
          ),
        ],
      ),
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Text(
          label,
          style: ShamiitPalette.sans(
            fontSize: 13.8,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        label: const Icon(Icons.arrow_forward_rounded,
            size: 17, color: Colors.white),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        ),
      ),
    );
  }
}

/// Seamless Cosmic-Feathered 3D Laptop & Floating Tiles Stage.
class _Hero3DVisualStage extends StatelessWidget {
  final String assetPath;
  final IconData fallbackIcon;
  final double height;

  const _Hero3DVisualStage({
    required this.assetPath,
    required this.fallbackIcon,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.28),
            blurRadius: 42,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              assetPath,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    colors: [Color(0xFF28186A), Color(0xFF0A0D28)],
                  ),
                ),
                child: Center(
                  child: Icon(
                    fallbackIcon,
                    size: 74,
                    color: const Color(0xFF22D3EE),
                  ),
                ),
              ),
            ),
            // Smooth radial feather so edges melt seamlessly into the dark cosmic hero
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.0, 0.0),
                    radius: 0.98,
                    stops: [0.58, 0.86, 1.0],
                    colors: [
                      Colors.transparent,
                      Color(0x55080C24),
                      Color(0xDD04081A),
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
                    stops: [0.0, 0.72, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xCC04081A),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 5-column dark glass value strip below the 3D Hero.
class _HeroHighlightsBar extends StatelessWidget {
  final List<EduFeatureHighlight> highlights;
  final bool isMobile;
  const _HeroHighlightsBar({
    required this.highlights,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 18,
        vertical: isMobile ? 12 : 14,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1033).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.36),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: isMobile
          ? Wrap(
              spacing: 12,
              runSpacing: 12,
              children: highlights
                  .map(
                    (h) => SizedBox(
                      width: 155,
                      child: _HighlightTile(item: h),
                    ),
                  )
                  .toList(),
            )
          : IntrinsicHeight(
              child: Row(
                children: [
                  for (var i = 0; i < highlights.length; i++) ...[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: _HighlightTile(item: highlights[i]),
                      ),
                    ),
                    if (i < highlights.length - 1)
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _HighlightTile extends StatelessWidget {
  final EduFeatureHighlight item;
  const _HighlightTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFC084FC), Color(0xFF22D3EE)],
          ).createShader(r),
          child: Icon(item.icon, size: 28, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.line1,
                style: ShamiitPalette.sans(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
              Text(
                item.line2,
                style: ShamiitPalette.sans(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.72),
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared Left Module Navigation Sidebar matching all 8 reference screens.
class _FeaturesSidebarCard extends StatelessWidget {
  final String activeSlug;
  final bool compact;
  final ValueChanged<String> onSelectSlug;

  const _FeaturesSidebarCard({
    required this.activeSlug,
    this.compact = false,
    required this.onSelectSlug,
  });

  @override
  Widget build(BuildContext context) {
    final entries = <(String, String, IconData)>[
      ('all', 'All Features', Icons.grid_view_rounded),
      for (final m in EduFeatureCatalog.modules) (m.slug, m.navLabel, m.navIcon),
    ];

    if (compact) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F2FD),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5DEFF)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: entries.map((e) {
              final active = e.$1 == activeSlug;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () => onSelectSlug(e.$1),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      gradient: active
                          ? const LinearGradient(
                              colors: [Color(0xFF9333EA), Color(0xFF4F46E5)],
                            )
                          : null,
                      color: active ? null : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: active
                          ? null
                          : Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: active
                          ? [
                              BoxShadow(
                                color: const Color(0xFF7C3AED)
                                    .withValues(alpha: 0.35),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          e.$3,
                          size: 16,
                          color: active
                              ? Colors.white
                              : const Color(0xFF4C1D95),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          e.$2,
                          style: ShamiitPalette.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? Colors.white
                                : const Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F5FC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6E0FA)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            _SidebarModuleTile(
              icon: entries[i].$3,
              label: entries[i].$2,
              active: entries[i].$1 == activeSlug,
              onTap: () => onSelectSlug(entries[i].$1),
            ),
            if (i < entries.length - 1) const SizedBox(height: 5),
          ],
        ],
      ),
    );
  }
}

class _SidebarModuleTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SidebarModuleTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          gradient: active
              ? const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xFF9333EA), Color(0xFF6366F1)],
                )
              : null,
          color: active ? null : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: active ? Colors.white : const Color(0xFF4C1D95),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: ShamiitPalette.sans(
                  fontSize: 12.6,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 4x2 Card Grid inside the `All Features` showcase.
class _AllFeaturesGrid extends StatelessWidget {
  final int crossAxisCount;
  final ValueChanged<String> onExploreSlug;

  const _AllFeaturesGrid({
    required this.crossAxisCount,
    required this.onExploreSlug,
  });

  @override
  Widget build(BuildContext context) {
    const cards = EduFeatureCatalog.allFeaturesCards;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        final cardW = crossAxisCount == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - gap * (crossAxisCount - 1)) /
                crossAxisCount;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: cards
              .map(
                (item) => SizedBox(
                  width: cardW,
                  child: _OverviewFeatureCard(
                    item: item,
                    onTap: () => onExploreSlug(item.targetSlug),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _OverviewFeatureCard extends StatefulWidget {
  final EduFeatureOverviewTile item;
  final VoidCallback onTap;
  const _OverviewFeatureCard({required this.item, required this.onTap});

  @override
  State<_OverviewFeatureCard> createState() => _OverviewFeatureCardState();
}

class _OverviewFeatureCardState extends State<_OverviewFeatureCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(minHeight: 178),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _hovered
                  ? const Color(0xFF8B5CF6).withValues(alpha: 0.6)
                  : const Color(0xFFE6E1F8),
              width: _hovered ? 1.4 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: (_hovered
                        ? const Color(0xFF7C3AED)
                        : const Color(0xFF1E1B4B))
                    .withValues(alpha: _hovered ? 0.14 : 0.05),
                blurRadius: _hovered ? 18 : 10,
                offset: Offset(0, _hovered ? 6 : 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Glossy3DPurpleSquircleIcon(icon: widget.item.icon),
                  const SizedBox(height: 12),
                  Text(
                    widget.item.title,
                    style: ShamiitPalette.sans(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF1E1B4B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.item.description,
                    style: ShamiitPalette.sans(
                      fontSize: 11.8,
                      color: const Color(0xFF475569),
                      height: 1.4,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Explore',
                    style: ShamiitPalette.sans(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF5B21B6),
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Icon(Icons.arrow_forward_rounded,
                      size: 14, color: Color(0xFF5B21B6)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 3D Glossy Purple Squircle Icon Badge used in the Showcase grid cards.
class _Glossy3DPurpleSquircleIcon extends StatelessWidget {
  final IconData icon;
  const _Glossy3DPurpleSquircleIcon({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFA855F7),
            Color(0xFF7C3AED),
            Color(0xFF4F46E5),
          ],
        ),
        border: Border.all(
          color: const Color(0xFFE9D5FF).withValues(alpha: 0.7),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.36),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 2,
            left: 4,
            right: 4,
            height: 15,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.28),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// Bottom purple CTA card on the `All Features` showcase.
class _AiPoweredBanner extends StatelessWidget {
  final bool isMobile;
  final VoidCallback onSeeAll;
  const _AiPoweredBanner({
    required this.isMobile,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 16 : 22,
        vertical: isMobile ? 16 : 18,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF7C3AED),
            Color(0xFF6D28D9),
            Color(0xFF4F46E5),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.36),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 14,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.45),
                    width: 1.2,
                  ),
                ),
                child: const Center(
                  child: Text(
                    'AI',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isMobile ? 220 : 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI-Powered Education Management',
                        style: ShamiitPalette.sans(
                          fontSize: isMobile ? 16 : 19,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Smart insights, performance analytics and automation to make your institution more efficient.',
                        style: ShamiitPalette.sans(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: onSeeAll,
            icon: const Text('See All Features'),
            label: const Icon(Icons.arrow_forward_rounded, size: 16),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.6)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              textStyle: ShamiitPalette.sans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Center column for each of the 7 module detail dashboards.
class _ModuleCenterPanel extends StatelessWidget {
  final EduFeatureModule module;
  final bool isMobile;

  const _ModuleCenterPanel({
    required this.module,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          module.overviewQuestion,
          style: ShamiitPalette.serif(
            fontSize: isMobile ? 19 : 22,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF141838),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          module.overviewSummary,
          style: ShamiitPalette.sans(
            fontSize: 13.2,
            color: const Color(0xFF334155),
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: EdgeInsets.all(isMobile ? 12 : 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F4FD),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE7E0FB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                    ).createShader(r),
                    child: const Icon(Icons.layers_rounded,
                        size: 22, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Key Features',
                    style: ShamiitPalette.sans(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF4C1D95),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = isMobile
                      ? 1
                      : (constraints.maxWidth >= 540
                          ? 4
                          : (constraints.maxWidth >= 320 ? 2 : 1));
                  const gap = 10.0;
                  final tileW = cols == 1
                      ? constraints.maxWidth
                      : (constraints.maxWidth - gap * (cols - 1)) / cols;

                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: module.keyFeatures
                        .map(
                          (f) => SizedBox(
                            width: tileW,
                            child: _SubFeatureCard(item: f),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SubFeatureCard extends StatelessWidget {
  final EduFeatureSubItem item;
  const _SubFeatureCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      constraints: const BoxConstraints(minHeight: 126),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E1F7)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF312E81).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFF3E8FF), Color(0xFFE0E7FF)],
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD8B4FE)),
                ),
                child: Icon(item.icon, size: 15, color: const Color(0xFF5B21B6)),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  item.title,
                  style: ShamiitPalette.sans(
                    fontSize: 11.4,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF1E1B4B),
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.description,
            style: ShamiitPalette.sans(
              fontSize: 11.2,
              color: const Color(0xFF475569),
              height: 1.38,
            ),
          ),
        ],
      ),
    );
  }
}

/// Right-hand `Benefits for Your Institution` card matching all 7 detail dashboards.
class _BenefitsForInstitutionCard extends StatelessWidget {
  final List<String> benefits;
  const _BenefitsForInstitutionCard({required this.benefits});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5DEFB)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFEDE9FE), Color(0xFFE0E7FF)],
                ),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFDDD6FE)),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.workspace_premium_outlined,
                      size: 20, color: Color(0xFF5B21B6)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Benefits for Your Institution',
                      style: ShamiitPalette.sans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4C1D95),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: benefits
                    .map(
                      (b) => Padding(
                        padding: const EdgeInsets.only(bottom: 11),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.check_rounded,
                                size: 17,
                                color: Color(0xFF10B981),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                b,
                                style: ShamiitPalette.sans(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E293B),
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom strip (`Related Modules`, `Sample Reports & Dashboards`, `Popular Integrations`).
class _ModuleBottomStrip extends StatelessWidget {
  final EduFeatureModule module;
  final bool isMobile;
  final ValueChanged<EduFeatureBottomChip> onChipTap;
  final VoidCallback onCtaTap;

  const _ModuleBottomStrip({
    required this.module,
    required this.isMobile,
    required this.onChipTap,
    required this.onCtaTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 18,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F4FD),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6E0FA)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 145),
                child: Text(
                  module.bottomStripLabel,
                  style: ShamiitPalette.sans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF4C1D95),
                    height: 1.2,
                  ),
                ),
              ),
              if (!isMobile)
                Container(width: 1, height: 28, color: const Color(0xFFDDD6FE)),
              ...module.bottomChips.map(
                (chip) => InkWell(
                  onTap: () => onChipTap(chip),
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(chip.icon,
                            size: 17, color: const Color(0xFF6D28D9)),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            chip.label,
                            style: ShamiitPalette.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E293B),
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6D28D9).withValues(alpha: 0.36),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: ElevatedButton.icon(
              onPressed: onCtaTap,
              icon: Text(
                module.bottomCtaLabel,
                style: ShamiitPalette.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              label: const Icon(Icons.arrow_forward_rounded,
                  size: 16, color: Colors.white),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturesCosmicFooter extends StatelessWidget {
  final bool isMobile;
  const _FeaturesCosmicFooter({required this.isMobile});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 16 : 32,
        vertical: 20,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF060B24).withValues(alpha: 0.94),
        border: Border(
          top: BorderSide(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.22),
          ),
        ),
      ),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Wrap(
            spacing: 16,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ShamiitBrandMark(size: 26),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'SHAMIIT® • Shami Innovation and Technologies LLP',
                      style: ShamiitPalette.sans(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                children: [
                  _FooterLink(
                    label: 'Partner Program',
                    onTap: () => shamiitSmartNavigate(context, '/partner-program'),
                  ),
                  _FooterLink(
                    label: 'Start Onboarding',
                    onTap: () => shamiitSmartNavigate(
                        context, '/partner/onboarding/personal-details'),
                  ),
                  _FooterLink(
                    label: 'Track Status',
                    onTap: () => shamiitSmartNavigate(
                        context, '/partner/application/track'),
                  ),
                  _FooterLink(
                    label: 'SHAMIIT.com',
                    onTap: () => shamiitSmartNavigate(context, '/'),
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

class _FooterLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _FooterLink({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          label,
          style: ShamiitPalette.sans(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFFA5B4FC),
          ),
        ),
      ),
    );
  }
}

/// Interactive "Request a Demo" modal backed by `/api/public/contact`.
class _RequestDemoDialog extends StatefulWidget {
  final String initialTopic;
  const _RequestDemoDialog({required this.initialTopic});

  @override
  State<_RequestDemoDialog> createState() => _RequestDemoDialogState();
}

class _RequestDemoDialogState extends State<_RequestDemoDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _instCtrl = TextEditingController();
  bool _submitting = false;
  String? _refNo;
  String? _err;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _err = null;
    });
    try {
      final res = await MasterApiService().post('/api/public/contact', {
        'full_name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'company_name': _instCtrl.text.trim(),
        'inquiry_type': 'EduSHAMIIT ERP / B2B Partner',
        'message':
            'Requested live walkthrough for module: ${widget.initialTopic}',
      });
      final data = res['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _refNo =
            '${data['reference_number'] ?? res['reference_number'] ?? 'SHM-DEMO'}';
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _err = 'Unable to submit right now. Please try booking a slot directly.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _refNo != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircleAvatar(
                      radius: 28,
                      backgroundColor: Color(0xFFECFDF5),
                      child: Icon(Icons.check_circle_rounded,
                          size: 36, color: Color(0xFF10B981)),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Demo Request Confirmed',
                      style: ShamiitPalette.serif(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF141838),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Reference: $_refNo — Our EduSHAMIIT specialists will reach out with a tailored walkthrough for ${widget.initialTopic}.',
                      textAlign: TextAlign.center,
                      style: ShamiitPalette.sans(
                        fontSize: 13.5,
                        color: const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            context.go('/book-a-meeting');
                          },
                          child: const Text('Pick Calendar Slot'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                  ],
                )
              : Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Request a Live Demo',
                                    style: ShamiitPalette.serif(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF141838),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Focus: ${widget.initialTopic}',
                                    style: ShamiitPalette.sans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6D28D9),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Full Name *',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) =>
                              (v ?? '').trim().isEmpty ? 'Enter your name' : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Work Email *',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) =>
                              (v ?? '').contains('@') ? null : 'Enter valid email',
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone Number *',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) => (v ?? '').trim().length < 7
                              ? 'Enter valid phone'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _instCtrl,
                          decoration: const InputDecoration(
                            labelText: 'School / Organization Name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        if (_err != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _err!,
                            style: const TextStyle(
                                color: Color(0xFFDC2626), fontSize: 12.5),
                          ),
                        ],
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              TextButton(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  context.go('/book-a-meeting');
                                },
                                child: const Text('Book Meeting Slot →'),
                              ),
                              FilledButton(
                                onPressed: _submitting ? null : _submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF6D28D9),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 13),
                                ),
                                child: _submitting
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Text('Submit Request'),
                              ),
                            ],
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

/// Interactive 2-Minute Platform Overview Tour Modal.
class _WatchOverviewDialog extends StatelessWidget {
  final EduFeatureModule? activeModule;
  final VoidCallback onRequestDemo;
  final ValueChanged<String> onExploreModule;

  const _WatchOverviewDialog({
    required this.activeModule,
    required this.onRequestDemo,
    required this.onExploreModule,
  });

  @override
  Widget build(BuildContext context) {
    final target = activeModule;
    final highlights = target?.keyFeatures.take(4).toList() ??
        [
          const EduFeatureSubItem(
            icon: Icons.school_outlined,
            title: 'Academics & Automated Timetables',
            description: 'Run conflict-free schedules, lesson plans & gradebooks across all branches.',
          ),
          const EduFeatureSubItem(
            icon: Icons.currency_rupee_rounded,
            title: 'Instant Online Fees & Reconciliation',
            description: 'Collect fees via UPI, Razorpay & Zoho with automated GST receipts & ledgers.',
          ),
          const EduFeatureSubItem(
            icon: Icons.campaign_outlined,
            title: 'Parent Portal, App & WhatsApp Alerts',
            description: 'Unite attendance, homework, bus GPS & circulars in real time.',
          ),
          const EduFeatureSubItem(
            icon: Icons.cloud_done_outlined,
            title: 'Multi-Campus Cloud & Partner Ready',
            description: 'Isolated tenant portals, white-label domains & 25+ role-secured modules.',
          ),
        ];

    return Dialog(
      backgroundColor: const Color(0xFF0B1030),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: const Color(0xFF8B5CF6).withValues(alpha: 0.5)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7C3AED), Color(0xFF06B6D4)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            target != null
                                ? '${target.navLabel} — 2-Minute Overview'
                                : 'EduSHAMIIT ERP® — 2-Minute Interactive Tour',
                            style: ShamiitPalette.serif(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'Architecture & live capability walkthrough',
                            style: ShamiitPalette.sans(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: Image.asset(
                      target?.heroAssetPath ?? EduFeatureCatalog.showcaseHeroAsset,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...highlights.map(
                  (h) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: Row(
                        children: [
                          Icon(h.icon, size: 20, color: const Color(0xFF22D3EE)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  h.title,
                                  style: ShamiitPalette.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  h.description,
                                  style: ShamiitPalette.sans(
                                    fontSize: 11.8,
                                    color: Colors.white70,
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
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.end,
                  children: [
                    if (target == null)
                      OutlinedButton(
                        onPressed: () => onExploreModule('academic-management'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.3)),
                        ),
                        child: const Text('Explore Academic Module'),
                      ),
                    _GlowingGradientActionButton(
                      label: 'Book Live Demo',
                      onTap: onRequestDemo,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive preview modal for "See All Features", "Explore All Reports", and "Explore Integrations".
class _DirectoryPreviewDialog extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<(IconData, String, String)> items;
  final String ctaLabel;
  final VoidCallback onCta;

  const _DirectoryPreviewDialog({
    required this.title,
    required this.subtitle,
    required this.items,
    required this.ctaLabel,
    required this.onCta,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: ShamiitPalette.serif(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF141838),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: ShamiitPalette.sans(
                            fontSize: 12.5,
                            color: const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8F7FC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE6E0FA)),
                      ),
                      child: Row(
                        children: [
                          Icon(item.$1,
                              size: 20, color: const Color(0xFF6D28D9)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.$2,
                                  style: ShamiitPalette.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1E1B4B),
                                  ),
                                ),
                                Text(
                                  item.$3,
                                  style: ShamiitPalette.sans(
                                    fontSize: 11.8,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  FilledButton.icon(
                    onPressed: onCta,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: Text(ctaLabel),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF6D28D9),
                    ),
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
