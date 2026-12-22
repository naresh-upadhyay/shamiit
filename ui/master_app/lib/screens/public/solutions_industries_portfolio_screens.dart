import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'public_website_provider.dart';
import 'widgets/shamiit_design_tokens.dart';
import 'widgets/shamiit_product_art.dart';
import 'widgets/shamiit_public_scaffold.dart';

Color _pastelForTheme(String? themeClass) {
  switch ((themeClass ?? '').toLowerCase()) {
    case 'card-pink':
    case 'pink':
    case 'rose':
      return const Color(0xFFFFF1F2);
    case 'card-violet':
    case 'violet':
    case 'purple':
      return const Color(0xFFF5F3FF);
    case 'card-green':
    case 'green':
    case 'emerald':
      return const Color(0xFFECFDF5);
    case 'card-amber':
    case 'amber':
    case 'orange':
      return const Color(0xFFFFFBEB);
    case 'card-cyan':
    case 'cyan':
      return const Color(0xFFECFEFF);
    default:
      return const Color(0xFFF0F9FF);
  }
}

Color _accentForHex(String? hex, {Color fallback = ShamiitPalette.violet}) {
  if (hex == null || hex.isEmpty) return fallback;
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

IconData _iconForName(String? name) {
  switch ((name ?? '').toLowerCase()) {
    case 'code':
    case 'terminal':
      return Icons.code_rounded;
    case 'ai':
    case 'cpu':
    case 'sparkles':
      return Icons.auto_awesome_rounded;
    case 'layers':
    case 'erp':
      return Icons.layers_rounded;
    case 'smartphone':
    case 'mobile':
      return Icons.smartphone_rounded;
    case 'cloud':
    case 'server':
      return Icons.cloud_done_rounded;
    case 'pen':
    case 'design':
      return Icons.draw_rounded;
    case 'gamepad':
    case 'game':
      return Icons.sports_esports_rounded;
    case 'compass':
    case 'target':
      return Icons.track_changes_rounded;
    case 'graduation':
    case 'school':
      return Icons.school_rounded;
    case 'heart':
    case 'clinic':
    case 'health':
      return Icons.favorite_rounded;
    case 'leaf':
    case 'agri':
    case 'sprout':
      return Icons.eco_rounded;
    case 'cart':
    case 'shop':
    case 'retail':
      return Icons.shopping_cart_rounded;
    case 'dumbbell':
    case 'fitness':
      return Icons.fitness_center_rounded;
    case 'rocket':
    case 'startup':
      return Icons.rocket_launch_rounded;
    case 'users':
    case 'hr':
      return Icons.groups_rounded;
    case 'building':
    case 'enterprise':
      return Icons.apartment_rounded;
    case 'briefcase':
      return Icons.work_outline_rounded;
    default:
      return Icons.memory_rounded;
  }
}

void _navigateSmart(BuildContext context, String href) {
  final target = href.trim();
  if (target.isEmpty) {
    context.go('/solutions');
    return;
  }
  var clean = target;
  if (clean.startsWith('https://shamiit.com')) {
    clean = clean.replaceFirst('https://shamiit.com', '');
  }
  if (!clean.startsWith('/')) clean = '/$clean';
  if (clean.length > 1 && clean.endsWith('/')) {
    clean = clean.substring(0, clean.length - 1);
  }
  context.go(clean);
}

// ---------------------------------------------------------------------------
// 1. SOLUTIONS SCREEN (/solutions, /service, /software-development, /game-development)
// ---------------------------------------------------------------------------

class SolutionsScreen extends ConsumerStatefulWidget {
  final String? initialCategory;
  final String pageTitleOverride;
  final String mode; // 'solutions' | 'service' | 'software' | 'gaming'

  const SolutionsScreen({
    super.key,
    this.initialCategory,
    this.pageTitleOverride = '',
    this.mode = 'solutions',
  });

  @override
  ConsumerState<SolutionsScreen> createState() => _SolutionsScreenState();
}

class _SolutionsScreenState extends ConsumerState<SolutionsScreen> {
  final _catalogueKey = GlobalKey();
  late String _selectedCategory;
  String _query = '';

  static const _fallbackPillars = [
    (
      slug: 'core-software',
      route: '/software-development',
      title: 'Software Engineering',
      desc: 'Custom, scalable and high-performance software solutions tailored to real business workflows.',
      icon: 'code',
      theme: 'card-blue',
      accent: '#2563EB',
    ),
    (
      slug: 'ai-automation',
      route: '/parth-ai',
      title: 'AI & Automation',
      desc: 'AI-powered workflows, intelligent agents, RAG copilots and process automation.',
      icon: 'ai',
      theme: 'card-violet',
      accent: '#853BFF',
    ),
    (
      slug: 'enterprise-systems',
      route: '/school-erp',
      title: 'Enterprise Platforms',
      desc: 'Multi-tenant ERP, CRM and integrated platforms to digitize and scale operations.',
      icon: 'layers',
      theme: 'card-cyan',
      accent: '#0891B2',
    ),
    (
      slug: 'core-software',
      route: '/software-development',
      title: 'Web & Mobile Applications',
      desc: 'High-performance cross-platform mobile apps and SEO-first web systems for real users.',
      icon: 'smartphone',
      theme: 'card-pink',
      accent: '#7C3AED',
    ),
    (
      slug: 'cloud-devops',
      route: '/service',
      title: 'Cloud & DevOps',
      desc: 'Reliable, secure and cost-efficient cloud infrastructure & CI/CD automation.',
      icon: 'cloud',
      theme: 'card-green',
      accent: '#059669',
    ),
    (
      slug: 'design-growth',
      route: '/service',
      title: 'UI/UX & Digital Growth',
      desc: 'User-centric design systems, better digital experiences and measurable technical SEO.',
      icon: 'pen',
      theme: 'card-violet',
      accent: '#9333EA',
    ),
    (
      slug: 'gaming',
      route: '/game-development',
      title: 'Gaming & Interactive',
      desc: 'Engaging games, gamification and interactive experiences for education and entertainment.',
      icon: 'gamepad',
      theme: 'card-blue',
      accent: '#4F46E5',
    ),
    (
      slug: 'consulting-talent',
      route: '/start-a-project',
      title: 'Technology Consulting',
      desc: 'Strategic architecture guidance to turn ideas into scalable, business-ready solutions.',
      icon: 'compass',
      theme: 'card-amber',
      accent: '#D97706',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory ?? 'all';
  }

  void _scrollToCatalogue([String? categorySlug]) {
    if (categorySlug != null) {
      setState(() => _selectedCategory = categorySlug);
    }
    final ctx = _catalogueKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final activePageKey = widget.mode == 'service' ? 'service' : 'solutions';
    final page = data.page(activePageKey).isNotEmpty
        ? data.page(activePageKey)
        : data.page('solutions');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final heroTitle = switch (widget.mode) {
      'service' => '${page['hero_title'] ?? 'All Engineering'}',
      'software' => 'Software & App',
      'gaming' => 'Game & Interactive',
      _ => widget.pageTitleOverride.isNotEmpty
          ? widget.pageTitleOverride
          : '${page['hero_title'] ?? 'Our'}'.trim(),
    };
    final heroHighlight = switch (widget.mode) {
      'service' => '${page['hero_highlight'] ?? 'Services'}',
      'software' => 'Engineering Studio',
      'gaming' => 'Development Studio',
      _ => widget.pageTitleOverride.isNotEmpty
          ? 'Engineering'
          : '${page['hero_highlight'] ?? 'Solutions'}'.trim(),
    };
    final heroSubtitle = switch (widget.mode) {
      'service' =>
        '${page['hero_subtitle'] ?? 'Explore SHAMIIT’s full technology services catalog — custom software engineering, AI & RAG systems, enterprise ERPs, cloud DevOps, technical SEO, and startup MVP delivery.'}',
      'software' =>
        'Architecting fast corporate websites, Android & cross-platform mobile apps, multi-tenant SaaS platforms, and custom CRMs with clean REST APIs and 100% source code & IP handover.',
      'gaming' =>
        'From casual Google Play mobile games to Windows PC titles including Typing Guru, Keyboard Jump, and Keyboard Ninja.',
      _ =>
        '${page['hero_subtitle'] ?? 'Comprehensive technology solutions to build, transform and scale your business in the digital era.'}',
    };

    final breadcrumbs = switch (widget.mode) {
      'service' => const [('Home', '/'), ('Solutions', '/solutions'), ('All Services', '/service')],
      'software' => const [('Home', '/'), ('Solutions', '/solutions'), ('Software Engineering', '/software-development')],
      'gaming' => const [('Home', '/'), ('Solutions', '/solutions'), ('Game Studio', '/game-development')],
      _ => const [('Home', '/'), ('Solutions', '/solutions')],
    };

    // Group DB services by category_slug so we preserve dynamic services + categories
    final dbServices = data.services;
    final catNames = <String, String>{'all': 'All Services'};
    for (final s in dbServices) {
      final slug = '${s['category_slug'] ?? 'general'}';
      final title = '${s['category_title'] ?? slug}';
      catNames[slug] = title;
    }

    final filteredServices = dbServices.where((s) {
      final slug = '${s['category_slug'] ?? ''}'.toLowerCase();
      final name = '${s['name'] ?? ''}'.toLowerCase();
      final sel = _selectedCategory.toLowerCase();
      final catOk = sel == 'all' ||
          slug == sel ||
          slug.contains(sel) ||
          (sel == 'software' && slug.contains('software'));
      if (!catOk) return false;
      if (_query.trim().isEmpty) return true;
      final q = _query.toLowerCase();
      return name.contains(q) ||
          '${s['short_desc'] ?? ''}'.toLowerCase().contains(q) ||
          '${s['category_title'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return ShamiitPublicScaffold(
      activeNav: 'solutions',
      pageKey: activePageKey,
      bannerTitle: 'Need a tailored ',
      bannerHighlight: 'solution?',
      bannerSub:
          'Tell us about your idea, and our engineering team will recommend the right architecture, technology stack and roadmap.',
      bannerButtonLabel: 'Discuss Your Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: breadcrumbs,
            title: heroTitle,
            highlight: heroHighlight,
            subtitle: heroSubtitle,
            primaryLabel: '${page['primary_cta_label'] ?? 'Discuss Your Requirement'}',
            primaryRoute: '/start-a-project',
            onPrimary: () => shamiitSmartNavigate(context, '/start-a-project'),
            secondaryLabel: widget.mode == 'gaming'
                ? 'Explore Desktop Games'
                : '${page['secondary_cta_label'] ?? 'Explore Capabilities'}',
            secondaryRoute: widget.mode == 'gaming' ? '/desktop-games' : null,
            onSecondary: () => widget.mode == 'gaming'
                ? shamiitSmartNavigate(context, '/desktop-games')
                : _scrollToCatalogue('all'),
            heroImageAsset: 'assets/images/hero_solutions_3d.jpg',
            stripItems: widget.mode == 'software'
                ? const [
                    (Icons.code_rounded, '100% Source Code & IP', 'Complete repository & schema ownership.'),
                    (Icons.layers_rounded, 'Multi-Tenant SaaS', 'Role-based isolation & cloud APIs.'),
                    (Icons.api_rounded, 'Open REST Architectures', 'Razorpay, WhatsApp & ERP integrations.'),
                    (Icons.verified_user_outlined, 'MCA Registered LLP', 'LLPIN: ABZ-3395 • Direct Engineering Team'),
                  ]
                : (widget.mode == 'gaming'
                    ? const [
                        (Icons.sports_esports_rounded, 'Live on Google Play', 'Published Android titles & exam apps.'),
                        (Icons.desktop_windows_outlined, 'Windows PC Studio', 'Interactive desktop & PC builds.'),
                        (Icons.auto_awesome_rounded, 'AI Game Testing', 'Automated balancing & retention loops.'),
                        (Icons.keyboard_alt_outlined, 'Typing & Arcade Titles', 'Typing Guru, Keyboard Jump & Ninja.'),
                      ]
                    : const [
                        (Icons.layers_rounded, 'End-to-End Capabilities', 'From idea to scale, we have you covered.'),
                        (Icons.memory_rounded, 'Technology-Led Approach', 'Modern, reliable and future-ready engineering.'),
                        (Icons.track_changes_rounded, 'Industry-Focused', 'Built for real operational workflows.'),
                        (Icons.auto_graph_rounded, 'Scalable & Flexible', 'Architectures built to grow with you.'),
                      ]),
          ),

          if (widget.mode == 'software') _SoftwareStudioSpotlight(isWide: isWide),
          if (widget.mode == 'gaming') _GameStudioSpotlight(isWide: isWide),

          // Solution Portfolio 8 Pillars Grid (ONLY shown on main /solutions page to avoid repeating on subpages!)
          if (widget.mode == 'solutions')
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      runSpacing: 12,
                      spacing: 20,
                      children: [
                        Text(
                          'Our Solution Portfolio',
                          style: ShamiitPalette.serif(
                              fontSize: isWide ? 36 : 27, color: ShamiitPalette.ink),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Text(
                            'A complete suite of technology solutions to design, develop, integrate and scale your digital vision.',
                            style: ShamiitPalette.sans(
                                fontSize: 14, color: ShamiitPalette.inkMuted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 1120
                            ? 4
                            : (constraints.maxWidth >= 660 ? 2 : 1);
                        const gap = 16.0;
                        final cardW = (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: _fallbackPillars.map((p) {
                            final accent = _accentForHex(p.accent);
                            final artAsset = switch (p.title) {
                              'Software Engineering' => 'assets/images/sol_software_3d.jpg',
                              'AI & Automation' => 'assets/images/sol_ai_3d.jpg',
                              'Enterprise Platforms' => 'assets/images/sol_erp_3d.jpg',
                              'Web & Mobile Applications' => 'assets/images/sol_mobile_3d.jpg',
                              'Cloud & DevOps' => 'assets/images/sol_cloud_3d.jpg',
                              'UI/UX & Digital Growth' => 'assets/images/sol_uiux_3d.jpg',
                              'Gaming & Interactive' => 'assets/images/sol_gaming_3d.jpg',
                              _ => 'assets/images/sol_consulting_3d.jpg',
                            };
                            return SizedBox(
                              width: cardW,
                              child: ShamiitRouteLink(
                                route: p.route,
                                onTapOverride: () => _scrollToCatalogue(p.slug),
                                child: Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: _pastelForTheme(p.theme),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: accent.withValues(alpha: 0.16)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 42,
                                        height: 42,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(12),
                                          boxShadow: [
                                            BoxShadow(
                                              color: accent.withValues(alpha: 0.12),
                                              blurRadius: 12,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: Icon(_iconForName(p.icon),
                                            color: accent, size: 21),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Expanded(
                                            flex: 6,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  p.title,
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 15.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: ShamiitPalette.ink),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  p.desc,
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 12.5,
                                                      color: ShamiitPalette.inkMuted,
                                                      height: 1.45),
                                                ),
                                                const SizedBox(height: 12),
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        'Explore Solutions',
                                                        overflow: TextOverflow.ellipsis,
                                                        style: ShamiitPalette.sans(
                                                            fontSize: 12.5,
                                                            fontWeight: FontWeight.w700,
                                                            color: ShamiitPalette.violet),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    const Icon(Icons.arrow_forward_rounded,
                                                        size: 14, color: ShamiitPalette.violet),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(12),
                                            child: SizedBox(
                                              width: 82,
                                              height: 82,
                                              child: Image.asset(
                                                artAsset,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    const SizedBox.shrink(),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Dynamic DB Services Catalogue
          Container(
            key: _catalogueKey,
            width: double.infinity,
            color: ShamiitPalette.softBg,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'COMPLETE SERVICE CATALOGUE',
                                style: ShamiitPalette.sans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.4,
                                    color: ShamiitPalette.violet),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Specialized Capabilities (${filteredServices.length})',
                                style: ShamiitPalette.serif(
                                    fontSize: isWide ? 32 : 24,
                                    color: ShamiitPalette.ink),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: isWide ? 300 : double.infinity,
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: InputDecoration(
                              hintText: 'Search engineering services...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                    color: ShamiitPalette.borderLight),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                    color: ShamiitPalette.borderLight),
                              ),
                            ),
                          ),
                        ),
                        ...catNames.entries.map((entry) {
                          final active = _selectedCategory == entry.key;
                          return ChoiceChip(
                            label: Text(entry.value),
                            selected: active,
                            selectedColor: ShamiitPalette.violet,
                            backgroundColor: Colors.white,
                            labelStyle: ShamiitPalette.sans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: active ? Colors.white : ShamiitPalette.ink,
                            ),
                            onSelected: (_) =>
                                setState(() => _selectedCategory = entry.key),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (!data.loaded && dbServices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (filteredServices.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'No services match "$_query" in this category.',
                              style: ShamiitPalette.sans(
                                  fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => setState(() {
                                _selectedCategory = 'all';
                                _query = '';
                              }),
                              child: const Text('Show All Services'),
                            ),
                          ],
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1060
                              ? 3
                              : (constraints.maxWidth >= 640 ? 2 : 1);
                          const gap = 16.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: filteredServices.map((s) {
                              final color = _accentForHex('${s['icon_color'] ?? ''}');
                              final href = '${s['target_href'] ?? '/start-a-project'}';
                              return SizedBox(
                                width: cw,
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: ShamiitPalette.borderLight),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF0F172A)
                                            .withValues(alpha: 0.04),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: color.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Icon(
                                                _iconForName('${s['icon_name'] ?? ''}'),
                                                color: color,
                                                size: 19),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${s['category_title'] ?? 'Engineering'}',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: color),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        '${s['name'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: ShamiitPalette.ink),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${s['short_desc'] ?? ''}',
                                        style: ShamiitPalette.sans(
                                            fontSize: 13.2,
                                            color: ShamiitPalette.inkMuted,
                                            height: 1.55),
                                      ),
                                      const SizedBox(height: 16),
                                      Wrap(
                                        spacing: 10,
                                        children: [
                                          ShamiitRouteLink(
                                            route: '/start-a-project',
                                            onTapOverride: () =>
                                                context.go('/start-a-project'),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 6, vertical: 6),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                      Icons.rocket_launch_outlined,
                                                      size: 15,
                                                      color: ShamiitPalette.violet),
                                                  const SizedBox(width: 6),
                                                  Text('Start a Project',
                                                      style: ShamiitPalette.sans(
                                                          fontSize: 13,
                                                          fontWeight: FontWeight.w700,
                                                          color: ShamiitPalette.violet)),
                                                ],
                                              ),
                                            ),
                                          ),
                                          if (href != '/solutions' &&
                                              href != '/solutions/')
                                            ShamiitRouteLink(
                                              route: href.startsWith('/') ? href : '/$href',
                                              onTapOverride: () =>
                                                  _navigateSmart(context, href),
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 6),
                                                child: Text(
                                                  'Details ->',
                                                  style: ShamiitPalette.sans(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w700,
                                                      color: ShamiitPalette.ink),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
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

// ---------------------------------------------------------------------------
// 2. INDUSTRIES SCREEN (/industries)
// ---------------------------------------------------------------------------

class IndustriesScreen extends ConsumerStatefulWidget {
  const IndustriesScreen({super.key});

  @override
  ConsumerState<IndustriesScreen> createState() => _IndustriesScreenState();
}

class _IndustriesScreenState extends ConsumerState<IndustriesScreen> {
  final _gridKey = GlobalKey();
  String? _selectedKey;

  void _scrollToGrid([String? highlightKey]) {
    if (highlightKey != null) setState(() => _selectedKey = highlightKey);
    final ctx = _gridKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    }
  }

  void _openIndustryDetail(Map<String, dynamic> ind) {
    final related = (ind['related_links'] as List<dynamic>? ?? []);
    showDialog<void>(
      context: context,
      builder: (dlg) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(_iconForName('${ind['icon_name'] ?? ''}'),
                          color: ShamiitPalette.violet),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${ind['title'] ?? ''}',
                        style: ShamiitPalette.serif(
                            fontSize: 24, color: ShamiitPalette.ink),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dlg),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('${ind['short_desc'] ?? ''}',
                    style: ShamiitPalette.sans(
                        fontSize: 14, color: ShamiitPalette.inkMuted)),
                if ('${ind['challenges'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Industry Challenges',
                      style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 4),
                  Text('${ind['challenges']}',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5, color: ShamiitPalette.inkMuted)),
                ],
                if ('${ind['solutions_text'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('SHAMIIT Engineering Approach',
                      style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 4),
                  Text('${ind['solutions_text']}',
                      style: ShamiitPalette.sans(
                          fontSize: 13.5, color: ShamiitPalette.inkMuted)),
                ],
                if (related.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Relevant Solutions & Products',
                      style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: related.whereType<Map>().map((l) {
                      final label = '${l['label'] ?? 'Explore'}';
                      final href = '${l['href'] ?? '/products'}';
                      return OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(dlg);
                          _navigateSmart(context, href);
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 14),
                        label: Text(label),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(dlg),
                      child: const Text('Close'),
                    ),
                    const SizedBox(width: 8),
                    ShamiitGradientButton(
                      label: 'Discuss Requirements',
                      onPressed: () {
                        Navigator.pop(dlg);
                        context.go('/start-a-project');
                      },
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

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('industries');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    return ShamiitPublicScaffold(
      activeNav: 'industries',
      pageKey: 'industries',
      bannerTitle: 'Have an industry-specific ',
      bannerHighlight: 'requirement?',
      bannerSub:
          'Let’s engineer a tailored software, AI or ERP platform built around your sector.',
      bannerButtonLabel: 'Talk to Our Experts',
      bannerButtonRoute: '/contact',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Industries', '/industries')],
            title: '${page['hero_title'] ?? 'Industries'}',
            highlight: '${page['hero_highlight'] ?? 'We Serve'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'Industry-focused technology solutions and digital products that solve real business challenges and create long-term impact.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'Explore Industries'}',
            onPrimary: () => _scrollToGrid(),
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Discuss Your Needs'}',
            secondaryRoute: '/start-a-project',
            onSecondary: () => shamiitSmartNavigate(context, '/start-a-project'),
            heroImageAsset: 'assets/images/hero_industries_3d.jpg',
            stripItems: const [
              (Icons.track_changes_rounded, 'Domain Expertise', 'Deep understanding of real sector needs.'),
              (Icons.layers_rounded, 'Tailored Solutions', 'Built for day-to-day operations.'),
              (Icons.trending_up_rounded, 'Scalable & Future-Ready', 'Grow seamlessly with cloud architecture.'),
              (Icons.verified_user_rounded, 'Reliable & Secure', 'Enterprise performance and data isolation.'),
            ],
          ),
          Container(
            key: _gridKey,
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 16,
                      runSpacing: 10,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Our Focused ',
                                style: ShamiitPalette.serif(
                                    fontSize: isWide ? 36 : 26,
                                    color: ShamiitPalette.ink)),
                            GradientText('Industries',
                                gradient: ShamiitPalette.textDarkGradient,
                                style: ShamiitPalette.serif(
                                    fontSize: isWide ? 36 : 26,
                                    fontStyle: FontStyle.italic)),
                          ],
                        ),
                        Text(
                          'We deliver practical, scalable and innovative technology across diverse sectors.',
                          style: ShamiitPalette.sans(
                              fontSize: 14, color: ShamiitPalette.inkMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.industries.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1060
                              ? 3
                              : (constraints.maxWidth >= 640 ? 2 : 1);
                          const gap = 18.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: data.industries.map((ind) {
                              final key = '${ind['industry_key'] ?? ''}';
                              final kl = key.toLowerCase();
                              final indAsset = kl.contains('health')
                                  ? 'assets/images/ind_healthcare_3d.jpg'
                                  : kl.contains('agri')
                                      ? 'assets/images/ind_agri_3d.jpg'
                                      : kl.contains('retail')
                                          ? 'assets/images/ind_retail_3d.jpg'
                                          : kl.contains('fit')
                                              ? 'assets/images/ind_fitness_3d.jpg'
                                              : kl.contains('startup')
                                                  ? 'assets/images/ind_startups_3d.jpg'
                                                  : kl.contains('hr')
                                                      ? 'assets/images/ind_hr_3d.jpg'
                                                      : kl.contains('enterprise')
                                                          ? 'assets/images/ind_enterprise_3d.jpg'
                                                          : kl.contains('gam')
                                                              ? 'assets/images/ind_gaming_3d.jpg'
                                                              : 'assets/images/ind_education_3d.jpg';
                              final isSelected = _selectedKey == key;
                              return SizedBox(
                                width: cw,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => _openIndustryDetail(ind),
                                  child: Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: _pastelForTheme('${ind['theme_class'] ?? ''}'),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: isSelected
                                            ? ShamiitPalette.violet
                                            : ShamiitPalette.borderLight,
                                        width: isSelected ? 1.8 : 1,
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          flex: 6,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    width: 40,
                                                    height: 40,
                                                    decoration: BoxDecoration(
                                                      color: Colors.white,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              11),
                                                    ),
                                                    child: Icon(
                                                      _iconForName(
                                                          '${ind['icon_name'] ?? ''}'),
                                                      color:
                                                          ShamiitPalette.violet,
                                                      size: 20,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Expanded(
                                                    child: Text(
                                                      '${ind['title'] ?? ''}',
                                                      style: ShamiitPalette.sans(
                                                          fontSize: 15.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              ShamiitPalette.ink),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                '${ind['short_desc'] ?? ''}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 12.8,
                                                    color:
                                                        ShamiitPalette.inkMuted,
                                                    height: 1.5),
                                              ),
                                              const SizedBox(height: 14),
                                              Row(
                                                children: [
                                                  Text(
                                                    'Explore Solutions',
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 12.8,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: ShamiitPalette
                                                            .violet),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  const Icon(
                                                      Icons
                                                          .arrow_forward_rounded,
                                                      size: 14,
                                                      color: ShamiitPalette
                                                          .violet),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: SizedBox(
                                            width: 96,
                                            height: 82,
                                            child: Image.asset(
                                              indAsset,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const SizedBox.shrink(),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                    const SizedBox(height: 28),
                    // Solutions by Industry bar matching reference PNG
                    if (data.industries.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 16),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.softBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: ShamiitPalette.borderLight),
                        ),
                        child: Wrap(
                          spacing: 14,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Solutions by Industry',
                              style: ShamiitPalette.sans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: ShamiitPalette.violet),
                            ),
                            Container(
                                width: 1,
                                height: 22,
                                color: ShamiitPalette.borderLight),
                            ...data.industries.map((ind) {
                              final label = '${ind['title'] ?? ''}'.split(' ').first;
                              return InkWell(
                                borderRadius: BorderRadius.circular(99),
                                onTap: () => _openIndustryDetail(ind),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _iconForName('${ind['icon_name'] ?? ''}'),
                                        size: 15,
                                        color: ShamiitPalette.violet,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(label,
                                          style: ShamiitPalette.sans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: ShamiitPalette.ink)),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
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

// ---------------------------------------------------------------------------
// 3. PORTFOLIO SCREEN (/portfolio)
// ---------------------------------------------------------------------------

class PortfolioScreen extends ConsumerStatefulWidget {
  const PortfolioScreen({super.key});

  @override
  ConsumerState<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends ConsumerState<PortfolioScreen> {
  final _gridKey = GlobalKey();
  String _selectedCategory = 'all';

  static const _filters = [
    ('all', 'All Projects', Icons.apps_rounded),
    ('Products', 'Products', Icons.inventory_2_outlined),
    ('Web Apps', 'Web Apps', Icons.laptop_mac_rounded),
    ('Mobile Apps', 'Mobile Apps', Icons.smartphone_rounded),
    ('ERP / Enterprise', 'ERP / Enterprise', Icons.layers_outlined),
    ('AI & Automation', 'AI & Automation', Icons.memory_rounded),
    ('Games & Interactive', 'Games & Interactive', Icons.sports_esports_outlined),
  ];

  void _openCaseStudy(Map<String, dynamic> item) {
    final stack = (item['tech_stack'] as List<dynamic>? ?? [])
        .map((e) => '$e')
        .toList();
    final studyUrl = '${item['case_study_url'] ?? ''}';
    showDialog<void>(
      context: context,
      builder: (dlg) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: ShamiitPalette.violet.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${item['status'] ?? 'Live'}',
                        style: ShamiitPalette.sans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: ShamiitPalette.violet),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(dlg),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${item['title'] ?? ''}',
                  style: ShamiitPalette.serif(
                      fontSize: 26, color: ShamiitPalette.ink),
                ),
                const SizedBox(height: 10),
                Text(
                  '${item['short_desc'] ?? ''}',
                  style: ShamiitPalette.sans(
                      fontSize: 14.2, color: ShamiitPalette.inkMuted),
                ),
                if ('${item['outcome_text'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Engineering & Architecture Notes',
                      style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 4),
                  Text(
                    '${item['outcome_text']}',
                    style: ShamiitPalette.sans(
                        fontSize: 13.5, color: ShamiitPalette.inkMuted),
                  ),
                ],
                if (stack.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Platform Capabilities',
                      style: ShamiitPalette.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ShamiitPalette.ink)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: stack
                        .map((t) => Chip(
                              label: Text(t,
                                  style: ShamiitPalette.sans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              backgroundColor: ShamiitPalette.softBg,
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (studyUrl.isNotEmpty)
                      OutlinedButton(
                        onPressed: () {
                          Navigator.pop(dlg);
                          _navigateSmart(context, studyUrl);
                        },
                        child: const Text('Open Product Page'),
                      ),
                    const SizedBox(width: 10),
                    ShamiitGradientButton(
                      label: 'Build Similar Solution',
                      onPressed: () {
                        Navigator.pop(dlg);
                        context.go('/start-a-project');
                      },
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

  Widget _portfolioArt(String projectKey) {
    final k = projectKey.toLowerCase();
    if (k.contains('gym')) {
      return Image.asset('assets/images/product_meri_gym.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('coaching')) {
      return Image.asset('assets/images/product_apni_coaching.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('school') && !k.contains('erp')) {
      return Image.asset('assets/images/product_apna_school_3d.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('erp')) {
      return Image.asset('assets/images/product_edushamiit_erp_3d.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('kisan')) {
      return Image.asset('assets/images/product_kisan_mitra_3d.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'kisan'));
    }
    if (k.contains('career')) {
      return Image.asset('assets/images/product_offcampuscareer_3d.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'jobs'));
    }
    if (k.contains('clinic')) {
      return Image.asset('assets/images/ind_healthcare_3d.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('game')) {
      return Image.asset('assets/images/sol_gaming_3d.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    if (k.contains('parth')) {
      return Image.asset('assets/images/sol_ai_3d.jpg',
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ProductIllustrationArt(kind: 'erp'));
    }
    return const ProductIllustrationArt(kind: 'erp');
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(publicWebsiteProvider);
    final page = data.page('portfolio');
    final w = MediaQuery.sizeOf(context).width;
    final isWide = w >= 1020;

    final filtered = data.portfolio.where((p) {
      if (_selectedCategory == 'all') return true;
      final cat = '${p['category'] ?? ''}'.toLowerCase();
      final tags = (p['tags'] as List<dynamic>? ?? [])
          .map((e) => '$e'.toLowerCase())
          .toList();
      final q = _selectedCategory.toLowerCase();
      return cat.contains(q.split(' ').first) ||
          tags.any((t) => t.contains(q.split(' ').first));
    }).toList();

    return ShamiitPublicScaffold(
      activeNav: 'portfolio',
      pageKey: 'portfolio',
      bannerTitle: 'More Projects, ',
      bannerHighlight: 'More Impact',
      bannerSub:
          'Explore how we engineer products, custom software and enterprise platforms across industries.',
      bannerButtonLabel: 'Start a Project',
      bannerButtonRoute: '/start-a-project',
      child: Column(
        children: [
          ShamiitInnerHero(
            breadcrumbs: const [('Home', '/'), ('Portfolio', '/portfolio')],
            title: '${page['hero_title'] ?? 'Our'}',
            highlight: '${page['hero_highlight'] ?? 'Portfolio'}',
            subtitle:
                '${page['hero_subtitle'] ?? 'A showcase of our proprietary digital products, enterprise platforms and real-world technology builds.'}',
            primaryLabel: '${page['primary_cta_label'] ?? 'View All Projects'}',
            onPrimary: () {
              setState(() => _selectedCategory = 'all');
              final ctx = _gridKey.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 420));
              }
            },
            secondaryLabel: '${page['secondary_cta_label'] ?? 'Discuss Your Project'}',
            secondaryRoute: '/start-a-project',
            onSecondary: () => shamiitSmartNavigate(context, '/start-a-project'),
            heroImageAsset: 'assets/images/hero_portfolio_3d.jpg',
            stripItems: const [
              (Icons.layers_rounded, 'Real-World Solutions', 'Built for actual business needs.'),
              (Icons.code_rounded, 'Full-Stack Capabilities', 'Web, Mobile, AI, Enterprise & Cloud.'),
              (Icons.domain_rounded, 'Multiple Industries', 'Education, Healthcare, AgriTech & Fitness.'),
              (Icons.workspace_premium_outlined, 'Product + Custom Builds', 'Proprietary platforms & bespoke systems.'),
            ],
          ),
          Container(
            key: _gridKey,
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Explore Our Work',
                            style: ShamiitPalette.serif(
                                fontSize: isWide ? 34 : 26,
                                color: ShamiitPalette.ink)),
                        const SizedBox(width: 10),
                        ..._filters.map((f) {
                          final active = _selectedCategory == f.$1;
                          return ChoiceChip(
                            avatar: Icon(f.$3,
                                size: 15,
                                color: active
                                    ? Colors.white
                                    : ShamiitPalette.violet),
                            label: Text(f.$2),
                            selected: active,
                            selectedColor: ShamiitPalette.violet,
                            backgroundColor: ShamiitPalette.softBg,
                            labelStyle: ShamiitPalette.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: active ? Colors.white : ShamiitPalette.ink),
                            onSelected: (_) =>
                                setState(() => _selectedCategory = f.$1),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (!data.loaded && data.portfolio.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (filtered.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: ShamiitPalette.softBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'No published entries in $_selectedCategory yet.',
                              style: ShamiitPalette.sans(
                                  fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () =>
                                  setState(() => _selectedCategory = 'all'),
                              child: const Text('Show All Projects'),
                            ),
                          ],
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 1060
                              ? 3
                              : (constraints.maxWidth >= 640 ? 2 : 1);
                          const gap = 18.0;
                          final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: filtered.map((p) {
                              final status = '${p['status'] ?? 'Live'}';
                              final isLive = status.toLowerCase() == 'live';
                              final statusColor = isLive
                                  ? const Color(0xFF16A34A)
                                  : (status.toLowerCase().contains('dev')
                                      ? const Color(0xFFD97706)
                                      : ShamiitPalette.violet);
                              final tags = (p['tags'] as List<dynamic>? ?? [])
                                  .map((e) => '$e')
                                  .take(2)
                                  .toList();
                              return SizedBox(
                                width: cw,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => _openCaseStudy(p),
                                  child: Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: ShamiitPalette.softBg,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                          color: ShamiitPalette.borderLight),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${p['title'] ?? ''}',
                                                style: ShamiitPalette.sans(
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w800,
                                                    color: ShamiitPalette.ink),
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 9, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                                border: Border.all(
                                                    color: statusColor
                                                        .withValues(alpha: 0.3)),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      color: statusColor,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    status,
                                                    style: ShamiitPalette.sans(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: statusColor),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: tags
                                              .map((t) => Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white,
                                                      borderRadius:
                                                          BorderRadius.circular(99),
                                                      border: Border.all(
                                                          color: ShamiitPalette
                                                              .borderLight),
                                                    ),
                                                    child: Text(t,
                                                        style: ShamiitPalette.sans(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: ShamiitPalette
                                                                .violet)),
                                                  ))
                                              .toList(),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          '${p['short_desc'] ?? ''}',
                                          style: ShamiitPalette.sans(
                                              fontSize: 13.2,
                                              color: ShamiitPalette.inkMuted,
                                              height: 1.5),
                                        ),
                                        const SizedBox(height: 14),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: Container(
                                            height: 120,
                                            width: double.infinity,
                                            color: Colors.white,
                                            child: _portfolioArt(
                                                '${p['project_key'] ?? ''}'),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Row(
                                          children: [
                                            Text(
                                              'View Case Study',
                                              style: ShamiitPalette.sans(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: ShamiitPalette.violet),
                                            ),
                                            const SizedBox(width: 4),
                                            const Icon(Icons.arrow_forward_rounded,
                                                size: 14,
                                                color: ShamiitPalette.violet),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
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

class _SoftwareStudioSpotlight extends StatelessWidget {
  final bool isWide;
  const _SoftwareStudioSpotlight({required this.isWide});

  @override
  Widget build(BuildContext context) {
    final deliverables = [
      (Icons.language_rounded, 'Custom Websites & SSR Portals',
          'High-speed semantic web platforms engineered for SEO, Core Web Vitals, and enterprise conversions.'),
      (Icons.smartphone_rounded, 'Android & Cross-Platform Apps',
          'Cross-platform mobile engineering with offline sync, push telemetry, and Play Store readiness.'),
      (Icons.cloud_queue_rounded, 'Multi-Tenant SaaS Backbones',
          'Enterprise multi-tenant cloud architectures with role-based isolation and custom domain TLS routing.'),
      (Icons.hub_rounded, 'Custom CRMs, ERPs & APIs',
          'Connected operations suites linking Razorpay/UPI, WhatsApp webhooks, GST invoices, and role dashboards.'),
    ];
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('SOFTWARE & APPLICATION ENGINEERING STUDIO',
                  style: ShamiitPalette.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: ShamiitPalette.violet)),
              const SizedBox(height: 8),
              Text(
                'Architecting Websites, Mobile Apps, SaaS & Custom CRMs.',
                style: ShamiitPalette.serif(
                    fontSize: isWide ? 36 : 26, color: ShamiitPalette.ink),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  'SHAMIIT’s founder-led software engineering studio delivers end-to-end digital products with 100% source code & IP handover, transparent database schemas, and open REST APIs.',
                  style: ShamiitPalette.sans(
                      fontSize: 14.5,
                      color: ShamiitPalette.inkMuted,
                      height: 1.55),
                ),
              ),
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 980
                      ? 4
                      : (constraints.maxWidth >= 640 ? 2 : 1);
                  const gap = 16.0;
                  final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: deliverables
                        .map((d) => SizedBox(
                              width: cw,
                              child: Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: ShamiitPalette.softBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                      color: ShamiitPalette.borderLight),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(d.$1,
                                          color: ShamiitPalette.violet),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(d.$2,
                                        style: ShamiitPalette.sans(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: ShamiitPalette.ink)),
                                    const SizedBox(height: 6),
                                    Text(d.$3,
                                        style: ShamiitPalette.sans(
                                            fontSize: 13,
                                            color: ShamiitPalette.inkMuted,
                                            height: 1.5)),
                                  ],
                                ),
                              ),
                            ))
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameStudioSpotlight extends StatelessWidget {
  final bool isWide;
  const _GameStudioSpotlight({required this.isWide});

  @override
  Widget build(BuildContext context) {
    final titles = [
      (Icons.keyboard_alt_outlined, 'Typing Guru — Desktop Tutor',
          'Full Windows PC typing trainer featuring structured drills, live WPM & accuracy metrics, and zero-lag feedback.',
          '/desktop-games'),
      (Icons.sports_esports_rounded, 'Keyboard Jump & Keyboard Ninja',
          'Fast-paced reaction arcade desktop experiences built by SHAMIIT’s interactive studio.',
          '/desktop-games'),
      (Icons.android_rounded, 'Mobile & Google Play Games',
          'Hyper-casual, educational, and interactive Android game titles tuned for smooth 60 FPS mobile hardware.',
          '/start-a-project'),
      (Icons.auto_awesome_rounded, 'AI Testing & Retention Telemetry',
          'Automated difficulty tuning, procedural level generation, and engagement analytics integrated from day one.',
          '/parth-ai'),
    ];
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: 54),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('SHAMIIT GAME & INTERACTIVE STUDIO',
                  style: ShamiitPalette.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: ShamiitPalette.violet)),
              const SizedBox(height: 8),
              Text(
                'Games That Players Love — Built for Desktop & Mobile.',
                style: ShamiitPalette.serif(
                    fontSize: isWide ? 36 : 26, color: ShamiitPalette.ink),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  'From hyper-casual Android titles live on Google Play to responsive Windows PC desktop games, SHAMIIT builds high-replayability interactive experiences.',
                  style: ShamiitPalette.sans(
                      fontSize: 14.5,
                      color: ShamiitPalette.inkMuted,
                      height: 1.55),
                ),
              ),
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 980
                      ? 4
                      : (constraints.maxWidth >= 640 ? 2 : 1);
                  const gap = 16.0;
                  final cw = (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: titles
                        .map((t) => SizedBox(
                              width: cw,
                              child: ShamiitRouteLink(
                                route: t.$4,
                                onTapOverride: () => context.go(t.$4),
                                child: Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: ShamiitPalette.softBg,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: ShamiitPalette.borderLight),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 42,
                                        height: 42,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Icon(t.$1,
                                            color: ShamiitPalette.violet),
                                      ),
                                      const SizedBox(height: 14),
                                      Text(t.$2,
                                          style: ShamiitPalette.sans(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: ShamiitPalette.ink)),
                                      const SizedBox(height: 6),
                                      Text(t.$3,
                                          style: ShamiitPalette.sans(
                                              fontSize: 13,
                                              color: ShamiitPalette.inkMuted,
                                              height: 1.5)),
                                    ],
                                  ),
                                ),
                              ),
                            ))
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
